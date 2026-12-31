"""Names required while importing a module, without executing target code."""

import ast
import builtins

from .layout import place_after
from .protocol import BackendError
from .source import try_parse_module
from .symbols import bindings
from .typeimports import type_guards


def _type_parameters(node: ast.AST) -> set[str]:
    # The minimum Python version predates PEP 695.
    return {param.name for param in getattr(node, "type_params", ())}


class _Evaluation(ast.NodeVisitor):
    def __init__(self, tree: ast.Module):
        self.guards = set(type_guards(tree))
        self.deferred = any(
            isinstance(node, ast.ImportFrom)
            and node.module == "__future__"
            and not node.level
            and any(a.name == "annotations" for a in node.names)
            for node in tree.body
        )
        self.bound: set[str] = set(dir(builtins)) | {
            "__file__",
            "__name__",
            "__spec__",
            "__cached__",
            "__loader__",
            "__package__",
            "__builtins__",
            "__annotations__",
            "__doc__",
        }
        self.globals = self.bound
        self.missing: list[ast.Name] = []

    def visit_Name(self, node: ast.Name) -> None:
        if isinstance(node.ctx, ast.Load) and node.id not in self.bound and "*" not in self.bound:
            self.missing.append(node)
        elif isinstance(node.ctx, ast.Store):
            self.bound.add(node.id)
        elif isinstance(node.ctx, ast.Del):
            self.bound.discard(node.id)

    def visit_Import(self, node: ast.Import | ast.ImportFrom) -> None:
        for alias in node.names:
            self.bound.add(alias.asname or alias.name.split(".")[0])

    visit_ImportFrom = visit_Import

    def visit_If(self, node: ast.If) -> None:
        if node in self.guards:
            for statement in node.orelse:
                self.visit(statement)
        else:
            self.generic_visit(node)

    def visit_NamedExpr(self, node: ast.NamedExpr) -> None:
        self.visit(node.value)
        self.visit(node.target)

    def visit_AugAssign(self, node: ast.AugAssign) -> None:
        if isinstance(node.target, ast.Name) and node.target.id not in self.bound:
            self.missing.append(node.target)
        self.visit(node.value)
        self.visit(node.target)

    def visit_For(self, node: ast.For) -> None:
        self.visit(node.iter)
        self.visit(node.target)
        for statement in [*node.body, *node.orelse]:
            self.visit(statement)

    def visit_Call(self, node: ast.Call) -> None:
        self.generic_visit(node)
        if isinstance(node.func, ast.Name) and node.func.id == "exec":
            self.bound.add("*")

    def visit_ExceptHandler(self, node: ast.ExceptHandler) -> None:
        if node.name:
            self.bound.add(node.name)
        self.generic_visit(node)

    def visit_match_case(self, node: ast.match_case) -> None:
        for pattern in ast.walk(node.pattern):
            if isinstance(pattern, (ast.MatchAs, ast.MatchStar)) and pattern.name:
                self.bound.add(pattern.name)
            if isinstance(pattern, ast.MatchMapping) and pattern.rest:
                self.bound.add(pattern.rest)
        self.generic_visit(node)

    def visit_GeneratorExp(self, node: ast.GeneratorExp) -> None:
        self.visit(node.generators[0].iter)

    def visit_ListComp(self, node: ast.ListComp | ast.SetComp | ast.DictComp) -> None:
        outer = self.bound
        for index, clause in enumerate(node.generators):
            self.visit(clause.iter)
            if index == 0:
                self.bound = self.globals.copy()
            self.visit(clause.target)
            for condition in clause.ifs:
                self.visit(condition)
        if isinstance(node, ast.DictComp):
            self.visit(node.key)
            self.visit(node.value)
        else:
            self.visit(node.elt)
        self.bound = outer

    visit_DictComp = visit_ListComp
    visit_SetComp = visit_ListComp

    def visit_Assign(self, node: ast.Assign) -> None:
        self.visit(node.value)
        for target in node.targets:
            self.visit(target)

    def visit_AnnAssign(self, node: ast.AnnAssign) -> None:
        if node.value is not None:
            self.visit(node.value)
            self.visit(node.target)
        if not self.deferred:
            self.visit(node.annotation)

    def visit_TypeAlias(self, node: ast.AST) -> None:
        # The right-hand side is lazily evaluated.
        name: object = getattr(node, "name", None)
        if isinstance(name, ast.Name):
            self.bound.add(name.id)

    def visit_FunctionDef(self, node: ast.FunctionDef | ast.AsyncFunctionDef) -> None:
        for decorator in node.decorator_list:
            self.visit(decorator)
        outer = self.bound
        self.bound = outer | _type_parameters(node)
        self.visit(node.args)
        if not self.deferred and node.returns:
            self.visit(node.returns)
        self.bound = outer
        self.bound.add(node.name)

    visit_AsyncFunctionDef = visit_FunctionDef

    def visit_arg(self, node: ast.arg) -> None:
        if not self.deferred and node.annotation:
            self.visit(node.annotation)

    def visit_Lambda(self, node: ast.Lambda) -> None:
        self.visit(node.args)

    def visit_ClassDef(self, node: ast.ClassDef) -> None:
        for decorator in node.decorator_list:
            self.visit(decorator)
        outer = self.bound
        parameters = _type_parameters(node)
        self.bound = outer | parameters
        for expr in [*node.bases, *node.keywords]:
            self.visit(expr)
        self.bound = self.globals | parameters | {"__module__", "__qualname__"}
        for statement in node.body:
            self.visit(statement)
        self.bound = outer
        self.bound.add(node.name)


def _before_definition(
    tree: ast.Module, moved: ast.stmt, *, include_builtins: bool = True
) -> _Evaluation:
    evaluation = _Evaluation(tree)
    if not include_builtins:
        evaluation.bound.difference_update(vars(builtins))
    for node in tree.body:
        if node is moved:
            break
        evaluation.visit(node)
    evaluation.missing.clear()
    return evaluation


def builtin_dependencies(tree: ast.Module, moved: ast.stmt) -> frozenset[str]:
    """Find eager reads supplied by builtins rather than the module."""
    evaluation = _before_definition(tree, moved, include_builtins=False)
    evaluation.visit(moved)
    return frozenset(name.id for name in evaluation.missing if name.id in vars(builtins))


def place_after_dependencies(
    source: str, symbol: str, imported: frozenset[str], original: str
) -> str:
    tree = try_parse_module(source)
    if tree is None:
        return source
    scope = bindings(tree.body)
    matches = [b.statement for b in scope if b.name == symbol and not isinstance(b.node, ast.alias)]
    if len(matches) != 1 or matches[0] not in tree.body:
        return source
    moved = matches[0]
    evaluation = _before_definition(tree, moved)
    # Unknown star/exec bindings must not mask a known local dependency.
    evaluation.bound.discard("*")
    # Even a builtin or earlier binding cannot stand in for a name that
    # the original module imported from the completed destination module.
    evaluation.bound.difference_update(imported)
    evaluation.visit(moved)
    needed = {name.id for name in evaluation.missing}
    later = [
        b.statement
        for b in scope
        if b.name in needed and b.statement in tree.body and b.statement.lineno > moved.lineno
    ]
    return place_after(source, moved, later[-1], original) if later else source


def check_definition_order(tree: ast.Module, path: str) -> None:
    evaluation = _Evaluation(tree)
    evaluation.visit(tree)
    if evaluation.missing:
        use = evaluation.missing[0]
        raise BackendError(
            "UNSUPPORTED_TARGET",
            f"Name {use.id!r} is unavailable at definition time in {path}:{use.lineno}",
            {"path": path, "line": use.lineno, "name": use.id, "reason": "definition_order"},
        )

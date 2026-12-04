import ast
import io
import keyword
import tokenize
import unicodedata
from collections.abc import Iterable, Iterator
from dataclasses import dataclass
from pathlib import PurePosixPath
from typing import Literal

from .protocol import BackendError

_Function = ast.FunctionDef | ast.AsyncFunctionDef
_Declaration = _Function | ast.ClassDef


def character_column(line: str, utf8_column: int) -> int:
    return len(line.encode("utf-8")[:utf8_column].decode("utf-8"))


@dataclass(frozen=True)
class SymbolLocation:
    line: int
    utf8_column: int
    declaration: Literal["def", "class"] | None = None

    def offset(self, source: str) -> int:
        lines = source.split("\n")
        line = self.line
        column = character_column(lines[line - 1], self.utf8_column)
        if self.declaration is not None:
            tokens = tokenize.generate_tokens(io.StringIO(source).readline)
            for token in tokens:
                if token.start >= (line, column) and token.string == self.declaration:
                    name = next(token for token in tokens if token.type == tokenize.NAME)
                    line, column = name.start
                    break
            else:
                raise ValueError("Declaration has no name token")
        return sum(len(text) + 1 for text in lines[: line - 1]) + column


@dataclass(frozen=True)
class Binding:
    name: str
    node: _Declaration | ast.Name | ast.alias
    statement: ast.stmt

    def location(self) -> SymbolLocation:
        declaration: Literal["def", "class"] | None = None
        if isinstance(self.node, ast.ClassDef):
            declaration = "class"
        elif isinstance(self.node, (ast.FunctionDef, ast.AsyncFunctionDef)):
            declaration = "def"
        return SymbolLocation(self.node.lineno, self.node.col_offset, declaration)


def statements(nodes: Iterable[ast.AST]) -> Iterator[ast.stmt]:
    for node in nodes:
        if isinstance(node, ast.stmt):
            yield node
        if isinstance(node, (ast.FunctionDef, ast.AsyncFunctionDef, ast.ClassDef)):
            continue
        yield from statements(
            child
            for child in ast.iter_child_nodes(node)
            if isinstance(child, (ast.stmt, ast.ExceptHandler, ast.match_case))
        )


def _target_names(target: ast.expr) -> Iterator[ast.Name]:
    if isinstance(target, ast.Name):
        yield target
    elif isinstance(target, (ast.Tuple, ast.List)):
        for element in target.elts:
            yield from _target_names(element)
    elif isinstance(target, ast.Starred):
        yield from _target_names(target.value)


def _targets(statement: ast.stmt) -> Iterable[ast.expr]:
    if isinstance(statement, ast.Assign):
        return statement.targets
    if isinstance(statement, (ast.AnnAssign, ast.AugAssign, ast.For, ast.AsyncFor)):
        return (statement.target,)
    if isinstance(statement, (ast.With, ast.AsyncWith)):
        return (item.optional_vars for item in statement.items if item.optional_vars is not None)
    if type(statement).__name__ == "TypeAlias":
        # ast.TypeAlias is absent from the CLI's minimum Python version.
        alias: object = getattr(statement, "name", None)
        if isinstance(alias, ast.Name):
            return (alias,)
    return ()


def bindings(body: list[ast.stmt]) -> list[Binding]:
    bindings: list[Binding] = []
    for statement in statements(body):
        if isinstance(statement, (ast.FunctionDef, ast.AsyncFunctionDef, ast.ClassDef)):
            bindings.append(Binding(statement.name, statement, statement))
        elif isinstance(statement, (ast.Import, ast.ImportFrom)):
            bindings.extend(
                Binding(alias.asname or alias.name.split(".")[0], alias, statement)
                for alias in statement.names
                if alias.name != "*"
            )
        else:
            bindings.extend(
                Binding(name.id, name, statement)
                for target in _targets(statement)
                for name in _target_names(target)
            )
    return sorted(bindings, key=lambda item: (item.node.lineno, item.node.col_offset))


def _missing(symbol: str, scope: list[Binding]) -> BackendError:
    candidates = list(
        dict.fromkeys(binding.name for binding in scope if not isinstance(binding.node, ast.alias))
    )[:50]
    return BackendError(
        "SYMBOL_NOT_FOUND", "Symbol was not found", {"symbol": symbol, "candidates": candidates}
    )


def _class_scope(symbol: str, owner: str, scope: list[Binding]) -> list[Binding]:
    classes = [
        binding.node
        for binding in scope
        if binding.name == owner and isinstance(binding.node, ast.ClassDef)
    ]
    if len(classes) > 1:
        raise BackendError(
            "SYMBOL_AMBIGUOUS",
            "Multiple classes match the symbol",
            {
                "symbol": symbol,
                "candidates": [{"line": node.lineno} for node in classes],
            },
        )
    if not classes:
        raise _missing(symbol, scope)
    return bindings(classes[0].body)


def _property_decorator(decorator: ast.expr) -> bool:
    expression = decorator.func if isinstance(decorator, ast.Call) else decorator
    if isinstance(expression, ast.Name):
        return expression.id.endswith("property")
    if isinstance(expression, ast.Attribute):
        return expression.attr.endswith("property") or (
            isinstance(expression.value, ast.Name)
            and expression.attr in {"setter", "getter", "deleter"}
        )
    return False


def resolve_symbol(source: bytes, path: str, symbol: str, new_name: str) -> SymbolLocation:
    parts = symbol.split(".")
    if len(parts) not in (1, 2) or not all(part.isidentifier() for part in parts):
        raise BackendError(
            "INVALID_REQUEST", "Expected Name or ClassName.member", {"field": "symbol"}
        )
    identifiers = [unicodedata.normalize("NFKC", part) for part in parts]
    current = identifiers[-1]
    replacement = unicodedata.normalize("NFKC", new_name)
    if not new_name.isidentifier() or keyword.iskeyword(new_name) or replacement == current:
        raise BackendError("INVALID_REQUEST", "Invalid new name", {"field": "new_name"})
    try:
        module = ast.parse(source, filename=path)
    except SyntaxError as error:
        details: dict[str, object] = {"path": path}
        if error.lineno is not None:
            details["line"] = error.lineno
        raise BackendError("UNSUPPORTED_SYNTAX", error.msg, details) from error

    scope = bindings(module.body)
    if len(identifiers) == 2:
        scope = _class_scope(symbol, identifiers[0], scope)
    matches = [binding for binding in scope if binding.name == current]
    definitions = [binding for binding in matches if not isinstance(binding.node, ast.alias)]
    if not definitions:
        if matches:
            raise BackendError(
                "UNSUPPORTED_TARGET", "Rename the symbol where it is defined", {"reason": "import"}
            )
        raise _missing(symbol, scope)
    for binding in definitions:
        node = binding.node
        if isinstance(node, (ast.FunctionDef, ast.AsyncFunctionDef)) and any(
            _property_decorator(decorator) for decorator in node.decorator_list
        ):
            raise BackendError(
                "UNSUPPORTED_TARGET", "Property renames are unsupported", {"reason": "property"}
            )
    conflicts = [binding.node.lineno for binding in scope if binding.name == replacement]
    if conflicts:
        raise BackendError(
            "NAME_CONFLICT",
            "New name is already bound in the declaration scope",
            {
                "name": new_name,
                "line": conflicts[0],
                "lines": conflicts,
            },
        )
    return definitions[0].location()


def qualified_name(path: str, source_folders: tuple[str, ...], symbol: str) -> str:
    file = PurePosixPath(path)
    folders = (PurePosixPath(folder) for folder in source_folders)
    ancestor = max(
        (folder for folder in folders if file.is_relative_to(folder)),
        key=lambda folder: len(folder.parts),
        default=PurePosixPath("."),
    )
    module_path = file.relative_to(ancestor).with_suffix("")
    parts = module_path.parts[:-1] if module_path.name == "__init__" else module_path.parts
    return ".".join((*parts, symbol))

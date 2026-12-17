"""Keep type-only dependencies out of Rope's runtime import candidates."""

import ast
import io
from collections.abc import Iterator
from dataclasses import dataclass

from .layout import statement_start
from .movefile import from_module
from .protocol import BackendError
from .source import try_parse_module
from .symbols import bindings


def type_guards(tree: ast.Module) -> Iterator[ast.If]:
    names = {"TYPE_CHECKING"}
    modules = {"typing"}
    for node in tree.body:
        if isinstance(node, ast.ImportFrom) and not node.level and node.module == "typing":
            names.update(a.asname for a in node.names if a.name == "TYPE_CHECKING" and a.asname)
        if isinstance(node, ast.Import):
            modules.update(a.asname for a in node.names if a.name == "typing" and a.asname)
    for node in ast.walk(tree):
        if not isinstance(node, ast.If):
            continue
        test = node.test
        if (
            isinstance(test, ast.Name)
            and test.id in names
            or (
                isinstance(test, ast.Attribute)
                and isinstance(test.value, ast.Name)
                and test.value.id in modules
                and test.attr == "TYPE_CHECKING"
            )
        ):
            yield node


def _conflict(path: str, name: str) -> BackendError:
    return BackendError(
        "UNSUPPORTED_TARGET",
        f"Ambiguous type-only dependency: {name}",
        {"path": path, "reason": "type_import_conflict", "name": name},
    )


def _import_text(node: ast.stmt, alias: ast.alias, package: tuple[str, ...], path: str) -> str:
    prefix = ""
    if isinstance(node, ast.ImportFrom):
        parent = from_module(node, package)
        if not parent:
            raise _conflict(path, alias.name)
        prefix = f"from {parent} "
    name = alias.name if alias.asname == alias.name else ast.unparse(alias)
    return prefix + "import " + name


def _guarded_imports(
    tree: ast.Module, package: tuple[str, ...], names: set[str], path: str
) -> dict[str, str]:
    guarded = {
        statement for node in type_guards(tree) if node in tree.body for statement in node.body
    }
    result: dict[str, str] = {}
    other: set[str] = set()
    for binding in bindings(tree.body):
        name = binding.name
        if name not in names:
            continue
        node = binding.statement
        if node not in guarded or not isinstance(binding.node, ast.alias):
            other.add(name)
            continue
        text = _import_text(node, binding.node, package, path)
        if name in result and result[name] != text:
            raise _conflict(path, name)
        result[name] = text
    return {name: text for name, text in result.items() if name not in other}


@dataclass(frozen=True)
class TypeImports:
    imports: dict[str, str]
    needs_future: bool

    def add_to(self, source: str, package: tuple[str, ...], path: str, destination: str) -> str:
        if not self.imports:
            return source
        tree = try_parse_module(source)
        if tree is None:
            return source  # The final compile check reports the syntax error.
        existing = _guarded_imports(tree, package, set(self.imports), path)
        scope = bindings(tree.body)
        bound = {binding.name for binding in scope}
        for binding in scope:
            if binding.name not in self.imports or binding.statement not in tree.body:
                continue
            if isinstance(binding.node, ast.alias):
                existing[binding.name] = _import_text(
                    binding.statement, binding.node, package, path
                )
            elif not (
                isinstance(binding.statement, ast.AnnAssign) and binding.statement.value is None
            ):
                existing[binding.name] = f"from {destination} import {binding.name}"
        missing: list[str] = []
        for name, text in self.imports.items():
            if existing.get(name) == text:
                continue
            if name in bound:
                raise _conflict(path, name)
            missing.append(text)

        body = tree.body[int(ast.get_docstring(tree) is not None) :]
        lines = list(io.StringIO(source))
        after = statement_start(body[0], lines) if body else len(lines)
        future = False
        guard = None
        for node in body:
            if not isinstance(node, (ast.Import, ast.ImportFrom)):
                break
            assert node.end_lineno is not None
            after = node.end_lineno
            if isinstance(node, ast.ImportFrom) and not node.level:
                if node.module == "__future__":
                    future |= any(a.name == "annotations" for a in node.names)
                if node.module == "typing" and any(
                    a.name == "TYPE_CHECKING" and not a.asname for a in node.names
                ):
                    guard = "TYPE_CHECKING"
            if isinstance(node, ast.Import) and any(
                a.name == "typing" and not a.asname for a in node.names
            ):
                guard = "typing.TYPE_CHECKING"
        additions: list[str] = []
        if self.needs_future and not future:
            additions.append("from __future__ import annotations\n")
        if missing:
            if guard is None:
                if "TYPE_CHECKING" in bound:
                    raise _conflict(path, "TYPE_CHECKING")
                additions.append("from typing import TYPE_CHECKING\n")
                guard = "TYPE_CHECKING"
            additions.append(f"\nif {guard}:\n")
            additions.extend(f"    {text}\n" for text in missing)
            if after == len(lines) or lines[after].strip():
                additions.append("\n\n")
        lines[after:after] = additions
        return "".join(lines)


def type_imports(
    module: ast.Module, moved: ast.stmt, package: tuple[str, ...], path: str
) -> TypeImports:
    names = {n.id for n in ast.walk(moved) if isinstance(n, ast.Name)}
    annotations = [
        expr
        for node in ast.walk(moved)
        if isinstance(node, (ast.AnnAssign, ast.arg, ast.FunctionDef, ast.AsyncFunctionDef))
        if (expr := node.annotation if isinstance(node, (ast.AnnAssign, ast.arg)) else node.returns)
        is not None
    ]
    for expr in annotations:
        for part in ast.walk(expr):
            if isinstance(part, ast.Constant) and isinstance(part.value, str):
                parsed = try_parse_module(part.value)
                if parsed:
                    names.update(n.id for n in ast.walk(parsed) if isinstance(n, ast.Name))
    imports = _guarded_imports(module, package, names, path)
    needs_future = any(
        isinstance(n, ast.Name) and n.id in imports for expr in annotations for n in ast.walk(expr)
    )
    return TypeImports(imports, needs_future)

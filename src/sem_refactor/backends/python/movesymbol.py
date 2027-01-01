from __future__ import annotations

import ast
import errno
import io
import keyword
import stat
import tokenize
import unicodedata
from collections import Counter, defaultdict
from collections.abc import Iterable, Iterator
from dataclasses import dataclass
from functools import cache
from pathlib import Path, PurePosixPath
from typing import NoReturn

from .evaluation import builtin_dependencies, check_definition_order
from .movefile import containing_folder, file_package, from_module, has_initializer, package_chain
from .protocol import BackendError
from .source import decode_source, parse_module, try_parse_module
from .symbols import SymbolLocation, bindings, character_column, qualified_name, statements
from .typeimports import TypeImports, type_guards, type_imports
from .workspace import Warning, read_source, source_lstat


def _unsupported(path: str, reason: str, line: int | None = None) -> NoReturn:
    details: dict[str, object] = {"path": path, "reason": reason}
    if line is not None:
        details["line"] = line
    raise BackendError("UNSUPPORTED_TARGET", f"Cannot move symbol: {reason}", details)


def _invalid_path(path: str, reason: str, field: str) -> NoReturn:
    raise BackendError(
        "INVALID_REQUEST",
        f"Invalid move-symbol {field}: {reason}",
        {"field": field, "path": path, "reason": reason},
    )


def _identifier(value: str) -> bool:
    return value.isidentifier() and not keyword.iskeyword(value)


def _same_name(name: str, symbol: str) -> bool:
    return unicodedata.normalize("NFKC", name) == symbol


def _assignment_value(node: ast.stmt) -> ast.expr | None:
    if isinstance(node, ast.Assign):
        if any(isinstance(target, ast.Name) and target.id == "__all__" for target in node.targets):
            return node.value
    elif (
        (
            isinstance(node, ast.AnnAssign)
            or isinstance(node, ast.AugAssign)
            and isinstance(node.op, ast.Add)
        )
        and isinstance(node.target, ast.Name)
        and node.target.id == "__all__"
    ):
        return node.value
    return None


def _refuse_class_attribute(
    module: ast.Module, path: str, symbol: str, owner: str | None, name: str
) -> None:
    owners: dict[str, int] = {}
    for binding in bindings(module.body):
        if not isinstance(binding.node, ast.ClassDef) or (
            owner is not None and not _same_name(binding.name, owner)
        ):
            continue
        members = [item for item in bindings(binding.node.body) if _same_name(item.name, name)]
        if members:
            owners.setdefault(binding.name, members[0].node.lineno)
    if not owners:
        return
    classes = list(owners)
    raise BackendError(
        "UNSUPPORTED_TARGET",
        f"Cannot move symbol: {name} is an attribute of class {', '.join(classes)}; "
        "move-symbol moves only top-level symbols",
        {
            "path": path,
            "reason": "class_attribute_not_supported",
            "symbol": symbol,
            "classes": classes,
            "line": owners[classes[0]],
        },
    )


def _selected_statement(
    module: ast.Module, path: str, symbol: str
) -> tuple[ast.stmt, SymbolLocation]:
    scope = bindings(module.body)
    matches = [binding for binding in scope if _same_name(binding.name, symbol)]
    if not matches:
        _refuse_class_attribute(module, path, symbol, None, symbol)
        candidates = list(
            dict.fromkeys(
                binding.name for binding in scope if not isinstance(binding.node, ast.alias)
            )
        )[:50]
        raise BackendError(
            "SYMBOL_NOT_FOUND",
            "Symbol was not found",
            {"symbol": symbol, "candidates": candidates},
        )
    if len(matches) > 1:
        raise BackendError(
            "SYMBOL_AMBIGUOUS",
            "Multiple bindings match the symbol",
            {"symbol": symbol, "candidates": [{"line": item.node.lineno} for item in matches]},
        )

    binding = matches[0]
    node = binding.node
    if isinstance(node, ast.alias):
        _unsupported(path, "import", node.lineno)
    statement = binding.statement
    if statement not in module.body:
        _unsupported(path, "not_top_level", node.lineno)
    if not (
        isinstance(statement, (ast.ClassDef, ast.FunctionDef, ast.AsyncFunctionDef))
        or type(statement).__name__ == "TypeAlias"
        and isinstance(getattr(statement, "name", None), ast.Name)
        or isinstance(statement, ast.Assign)
        and len(statement.targets) == 1
        and isinstance(statement.targets[0], ast.Name)
        or isinstance(statement, ast.AnnAssign)
        and isinstance(statement.target, ast.Name)
        and statement.value is not None
    ):
        _unsupported(path, "unsupported_assignment", node.lineno)
    start = statement.lineno
    if isinstance(statement, (ast.ClassDef, ast.FunctionDef, ast.AsyncFunctionDef)):
        start = min((start, *(item.lineno for item in statement.decorator_list)))
    end = statement.end_lineno or statement.lineno
    for other in module.body:
        if (
            other is not statement
            and other.lineno <= end
            and (other.end_lineno or other.lineno) >= start
        ):
            _unsupported(path, "shared_line", other.lineno)
    for item in ast.walk(module):
        if isinstance(item, ast.Global) and any(_same_name(name, symbol) for name in item.names):
            _unsupported(path, "global_statement", item.lineno)
    for item in module.body:
        value = _assignment_value(item)
        if isinstance(value, (ast.List, ast.Tuple)) and any(
            isinstance(element, ast.Constant)
            and isinstance(element.value, str)
            and _same_name(element.value, symbol)
            for element in value.elts
        ):
            _unsupported(path, "listed_in_all", item.lineno)
    return statement, binding.location()


def _source_alias(alias: ast.alias, symbol: str) -> bool:
    return _same_name(alias.name, symbol) and (
        alias.asname is None or _same_name(alias.asname, symbol)
    )


@dataclass(frozen=True)
class SymbolMove:
    source: str
    destination: str
    symbol: str
    source_folders: tuple[str, ...]
    source_folder: PurePosixPath
    destination_folder: PurePosixPath
    destination_exists: bool
    location: SymbolLocation
    types: TypeImports
    destination_dependencies: frozenset[str]
    implicit_builtins: frozenset[str]

    @property
    def source_module(self) -> str:
        return qualified_name(self.source, self.source_folders, self.symbol).rpartition(".")[0]

    @property
    def destination_module(self) -> str:
        return qualified_name(self.destination, self.source_folders, self.symbol).rpartition(".")[0]

    def rewrite_imports(self, originals: dict[str, bytes]) -> dict[str, str]:
        updated: dict[str, str] = {}
        source_module = self.source_module
        destination_module = self.destination_module
        for path, content in sorted(originals.items()):
            if path == self.source:
                continue
            module = try_parse_module(content)
            if module is None:
                continue
            package = file_package(path, self.source_folders)
            destination = path == self.destination
            nodes = module.body if destination else ast.walk(module)
            rewrites: list[tuple[ast.ImportFrom, list[_Statement]]] = []
            for node in nodes:
                if (
                    not isinstance(node, ast.ImportFrom)
                    or from_module(node, package) != source_module
                ):
                    continue
                moved = [
                    alias
                    for alias in node.names
                    if (
                        _source_alias(alias, self.symbol)
                        if destination
                        else _same_name(alias.name, self.symbol)
                    )
                ]
                if not moved:
                    continue
                remaining = [alias for alias in node.names if alias not in moved]
                original_module = "." * node.level + (node.module or "")
                statements: list[_Statement] = [(original_module, remaining)] if remaining else []
                if not destination:
                    new_module = _relative_or_absolute(node.level, package, destination_module)
                    statements.append((new_module, moved))
                rewrites.append((node, statements))
            if rewrites:
                updated[path] = _apply_import_rewrites(
                    path, content, rewrites, destination=destination
                )
        return updated

    def merge_imports(self, original: str | None, source: str) -> str:
        """Consolidate only runtime imports newly introduced by this move."""
        if not original or "TYPE_CHECKING" not in original:
            return source
        tree = try_parse_module(source)
        before = try_parse_module(original)
        if tree is None or before is None:
            return source
        package = file_package(self.destination, self.source_folders)

        def key(node: ast.Import | ast.ImportFrom, alias: ast.alias) -> tuple[str | None, str, str]:
            parent = from_module(node, package) if isinstance(node, ast.ImportFrom) else None
            return parent, alias.name, alias.asname or alias.name.split(".")[0]

        def runtime(module: ast.Module) -> set[tuple[str | None, str, str]]:
            return {
                key(node, alias)
                for node in module.body
                if isinstance(node, (ast.Import, ast.ImportFrom))
                for alias in node.names
            }

        added = runtime(tree) - runtime(before)
        rewrites: list[tuple[ast.Import | ast.ImportFrom, list[_Statement]]] = []
        for guard in type_guards(tree):
            if guard not in tree.body:
                continue
            for node in guard.body:
                if not isinstance(node, (ast.Import, ast.ImportFrom)):
                    continue
                keep = [a for a in node.names if key(node, a) not in added]
                if len(keep) == len(node.names):
                    continue
                if not keep:
                    replacement = "pass"
                elif isinstance(node, ast.ImportFrom):
                    replacement = _import_text("." * node.level + (node.module or ""), keep)
                else:
                    replacement = "import " + ", ".join(ast.unparse(a) for a in keep)
                rewrites.append((node, [replacement]))
        return _apply_import_rewrites(self.destination, source, rewrites, destination=True)

    def check_result(
        self, originals: dict[str, bytes], before_rope: dict[str, bytes], final: dict[str, bytes]
    ) -> tuple[Warning, ...]:
        before = _parsed_modules(originals, self.source_folders)
        after = _parsed_modules(final, self.source_folders, originals=originals)
        for path, module in after.items():
            if path in before and final[path] != originals[path]:
                _check_shared_future_lines(path, before[path].tree, module.tree)
        imports, attributes = _reference_index(after)
        key = (self.source_module, self.symbol)
        cycle = self._cycle_line(after)
        removed, warnings = self._removed_imports(
            _parsed_modules(before_rope, self.source_folders), before, after, imports, attributes
        )
        issues = (
            ("import_not_rewritten", imports.get(key, [])),
            (
                "reference_not_rewritten",
                [(path, line) for path, line in attributes.get(key, []) if path != self.source],
            ),
            ("move_incomplete", self._incomplete(after)),
            (
                "circular_import",
                (
                    [(self.destination, cycle)]
                    if cycle is not None and self._cycle_line(before) is None
                    else []
                ),
            ),
            ("destination_name_collision", self._new_collisions(before, after)),
            ("import_removed_in_use", removed),
        )
        count = sum(len(sites) for _, sites in issues)
        for reason, sites in issues:
            if sites:
                path, line = min(sites)
                raise BackendError(
                    "UNSUPPORTED_TARGET",
                    f"Unsafe symbol move: {reason} (total: {count})",
                    {"reason": reason, "path": path, "line": line, "count": count - 1},
                )
        changed = {p for p in final if p.endswith(".py") and final[p] != originals.get(p)}
        local = {qualified_name(p, self.source_folders, "").split(".")[0] for p in final}
        _check_added_imports(before, after, changed, local)
        for path in sorted(changed):
            check_definition_order(after[path].tree, path)
        return warnings

    def _incomplete(self, after: dict[str, _ParsedModule]) -> list[_Site]:
        sites: list[_Site] = []
        source = after.get(self.source)
        if source is not None:
            lines = _definition_lines(source, self.symbol)
            if lines:
                sites.append((self.source, lines[0]))
        destination = after.get(self.destination)
        if destination is not None:
            lines = _definition_lines(destination, self.symbol)
            if len(lines) != 1:
                sites.append((self.destination, lines[1] if lines else 1))
        return sites

    def _new_collisions(
        self, before: dict[str, _ParsedModule], after: dict[str, _ParsedModule]
    ) -> list[_Site]:
        destination = after.get(self.destination)
        if destination is None:
            return []
        original = before.get(self.destination)
        original_counts = (
            Counter(binding.name for binding in bindings(original.tree.body))
            if original is not None
            else Counter[str]()
        )
        seen: Counter[str] = Counter()
        sites: list[_Site] = []
        at_risk = self.implicit_builtins & original_counts.keys()
        for binding in bindings(destination.tree.body):
            if (
                at_risk
                and binding.name == self.symbol
                and at_risk - builtin_dependencies(destination.tree, binding.statement)
            ):
                sites.append((self.destination, binding.node.lineno))
            seen[binding.name] += 1
            if seen[binding.name] == 2 and original_counts[binding.name] <= 1:
                sites.append((self.destination, binding.node.lineno))
        return sites

    def _removed_imports(
        self,
        before_rope: dict[str, _ParsedModule],
        before: dict[str, _ParsedModule],
        after: dict[str, _ParsedModule],
        imports: _ReferenceIndex,
        attributes: _ReferenceIndex,
    ) -> tuple[list[_Site], tuple[Warning, ...]]:
        source = before.get(self.source)
        carried_names = (
            _used_by_definition(source, self.symbol) if source is not None else set[str]()
        )
        source_module = self.source_module
        moved_symbol_modules = {source_module, self.destination_module}
        sites: list[_Site] = []
        warnings: list[Warning] = []
        for path, module in sorted(before_rope.items()):
            final = after.get(path)
            if final is None:
                continue
            bound_after = {binding.name for binding in bindings(final.tree.body)}
            removed: dict[str, bool] = {}
            for imported in _import_aliases(module, statements(module.tree.body)):
                name = imported.local_name
                if name in bound_after:
                    continue
                expected = (
                    imported.module == source_module
                    or imported.parent in moved_symbol_modules
                    and imported.alias.name == self.symbol
                    or path == self.source
                    and name in carried_names
                )
                removed[name] = removed.get(name, True) and expected
            for name in sorted(removed):
                key = (module.name, name)
                uses = [
                    site
                    for reference in (imports, attributes)
                    for site in reference.get(key, [])
                    if site[0] != path
                ]
                sites.extend(uses)
                if not uses and not removed[name]:
                    warnings.append(
                        {
                            "code": "IMPORT_REMOVED",
                            "message": f"Rope removed the unused import of {name} from {path}",
                            "path": path,
                        }
                    )
        return sites, tuple(warnings)

    def _cycle_line(self, modules: dict[str, _ParsedModule]) -> int | None:
        source = modules.get(self.source)
        destination = modules.get(self.destination)
        if source is None or destination is None:
            return None
        if _runtime_import_line(source, destination.name) is None:
            return None
        return _runtime_import_line(destination, source.name)

    def check_listing(self, shadow: Path, originals: dict[str, bytes]) -> None:
        for path, exists in ((self.source, True), (self.destination, self.destination_exists)):
            if exists and path not in originals:
                _unsupported(path, "not_in_listing")
        for path, folder, reason in (
            (self.source, self.source_folder, "source_not_in_package"),
            (self.destination, self.destination_folder, "destination_not_in_package"),
        ):
            missing = [
                directory
                for directory in package_chain(PurePosixPath(path).parent, folder)
                if not has_initializer(shadow, directory)
            ]
            if missing and path == self.source:
                raise BackendError(
                    "UNSUPPORTED_TARGET",
                    f"Cannot move symbol: {reason}",
                    {
                        "path": missing[0].as_posix(),
                        "reason": reason,
                        # The nearest one is where pytest's prepend mode imports the module from.
                        "import_root": missing[-1].as_posix(),
                    },
                )
            if missing:
                _unsupported(missing[0].as_posix(), reason)
            if has_initializer(shadow, folder):
                _unsupported(folder.as_posix(), "source_folder_is_package")

    def check_star_imports(self, originals: dict[str, bytes]) -> None:
        for path, content in originals.items():
            if path in (self.source, self.destination):
                continue
            module = try_parse_module(content)
            if module is None:
                continue
            package = file_package(path, self.source_folders)
            for node in ast.walk(module):
                if (
                    isinstance(node, ast.ImportFrom)
                    and from_module(node, package) == self.source_module
                    and any(alias.name == "*" for alias in node.names)
                ):
                    _unsupported(path, "star_import", node.lineno)


@dataclass(frozen=True)
class _ParsedModule:
    name: str
    package: tuple[str, ...]
    tree: ast.Module


def _parsed_modules(
    files: dict[str, bytes],
    source_folders: tuple[str, ...],
    *,
    originals: dict[str, bytes] | None = None,
) -> dict[str, _ParsedModule]:
    modules: dict[str, _ParsedModule] = {}
    for path, content in files.items():
        if originals is not None and originals.get(path) != content:
            module = parse_module(content, path, check_compile=True)
        else:
            module = try_parse_module(content)
        if module is None:
            continue
        modules[path] = _ParsedModule(
            qualified_name(path, source_folders, "").removesuffix("."),
            file_package(path, source_folders),
            module,
        )
    return modules


_Site = tuple[str, int]
_ReferenceIndex = dict[tuple[str, str], list[_Site]]


@dataclass(frozen=True)
class _ImportedAlias:
    alias: ast.alias
    parent: str | None
    statement: ast.Import | ast.ImportFrom

    @property
    def module(self) -> str | None:
        if self.parent is not None:
            return f"{self.parent}.{self.alias.name}"
        return self.alias.name if isinstance(self.statement, ast.Import) else None

    @property
    def local_name(self) -> str:
        return self.alias.asname or self.alias.name.split(".")[0]

    @property
    def qualifier(self) -> str:
        return self.alias.asname or self.alias.name


def _import_aliases(module: _ParsedModule, nodes: Iterable[ast.AST]) -> Iterator[_ImportedAlias]:
    for node in nodes:
        if isinstance(node, (ast.Import, ast.ImportFrom)):
            parent = from_module(node, module.package) if isinstance(node, ast.ImportFrom) else None
            for alias in node.names:
                if alias.name != "*":
                    yield _ImportedAlias(alias, parent, node)


def _reference_index(
    modules: dict[str, _ParsedModule],
) -> tuple[_ReferenceIndex, _ReferenceIndex]:
    imports: _ReferenceIndex = defaultdict(list)
    attributes: _ReferenceIndex = defaultdict(list)
    for path, module in modules.items():
        qualifiers: dict[str, set[str]] = defaultdict(set)
        imported_names: set[tuple[str, str, ast.Import | ast.ImportFrom]] = set()
        for imported in _import_aliases(module, ast.walk(module.tree)):
            if imported.module is not None:
                qualifiers[imported.qualifier].add(imported.module)
            if imported.parent is not None:
                imported_names.add((imported.parent, imported.alias.name, imported.statement))
        for parent, name, statement in imported_names:
            imports[parent, name].append((path, statement.lineno))
        if qualifiers:
            for node in ast.walk(module.tree):
                if isinstance(node, ast.Attribute) and (name := _dotted(node.value)) is not None:
                    for parent in qualifiers.get(name, ()):
                        attributes[parent, node.attr].append((path, node.lineno))
    return imports, attributes


def _check_shared_future_lines(path: str, before: ast.Module, after: ast.Module) -> None:
    # Rope replaces whole lines when consolidating future imports. A dropped
    # neighbouring statement still leaves syntactically valid Python.
    shared = {
        ast.dump(other): node.lineno
        for node in before.body
        if isinstance(node, ast.ImportFrom) and not node.level and node.module == "__future__"
        for other in before.body
        if other is not node
        and other.lineno <= (node.end_lineno or node.lineno)
        and (other.end_lineno or other.lineno) >= node.lineno
    }
    if shared:
        lost = Counter(map(ast.dump, before.body)) - Counter(map(ast.dump, after.body))
        for statement, line in shared.items():
            if statement in lost:
                _unsupported(path, "import_not_rewritable", line)


def _definition_lines(module: _ParsedModule, symbol: str) -> list[int]:
    return [
        binding.node.lineno
        for binding in bindings(module.tree.body)
        if _same_name(binding.name, symbol) and not isinstance(binding.node, ast.alias)
    ]


def _used_by_definition(module: _ParsedModule, symbol: str) -> set[str]:
    return {
        node.id
        for binding in bindings(module.tree.body)
        if _same_name(binding.name, symbol) and not isinstance(binding.node, ast.alias)
        for node in ast.walk(binding.statement)
        if isinstance(node, ast.Name)
    }


def _dotted(node: ast.expr) -> str | None:
    parts: list[str] = []
    while isinstance(node, ast.Attribute):
        parts.append(node.attr)
        node = node.value
    if not isinstance(node, ast.Name):
        return None
    return ".".join((node.id, *reversed(parts)))


def _destination_dependencies(
    source: _ParsedModule, selected: ast.stmt, destination: str
) -> frozenset[str]:
    """Names Rope can turn into local references when removing self-imports."""
    reads = {
        n.id for n in ast.walk(selected) if isinstance(n, ast.Name) and isinstance(n.ctx, ast.Load)
    }
    names: set[str] = set()
    qualifiers: set[str] = set()
    for imported in _import_aliases(source, source.tree.body):
        if imported.parent == destination and imported.local_name in reads:
            names.add(imported.alias.name)
        if imported.module == destination:
            qualifiers.add(imported.qualifier)
    for node in ast.walk(selected):
        if isinstance(node, ast.Attribute) and _dotted(node.value) in qualifiers:
            names.add(node.attr)
    return frozenset(names)


def _type_only_nodes(module: _ParsedModule) -> set[ast.AST]:
    return {
        child
        for node in type_guards(module.tree)
        for statement in node.body
        for child in ast.walk(statement)
    }


def _runtime_imports(
    module: _ParsedModule, *, nested: bool = False
) -> Iterator[ast.Import | ast.ImportFrom]:
    guarded = _type_only_nodes(module)
    nodes = ast.walk(module.tree) if nested else statements(module.tree.body)
    for node in nodes:
        if isinstance(node, (ast.Import, ast.ImportFrom)) and node not in guarded:
            yield node


def _runtime_names(module: _ParsedModule) -> Iterator[tuple[str, str, str, int]]:
    for imported in _import_aliases(module, _runtime_imports(module, nested=True)):
        if imported.parent is not None:
            yield (
                imported.parent,
                imported.alias.name,
                imported.local_name,
                imported.statement.lineno,
            )


def _check_added_imports(
    before: dict[str, _ParsedModule],
    after: dict[str, _ParsedModule],
    changed: set[str],
    local: set[str],
) -> None:
    modules = {m.name: m for path, m in after.items() if path.endswith(".py")}
    packages = {m.name for path, m in after.items() if path.endswith("/__init__.py")}

    @cache
    def exports(parent: str) -> dict[str, list[tuple[str, str] | None]]:
        target = modules[parent]
        guarded = _type_only_nodes(target)
        result: dict[str, list[tuple[str, str] | None]] = defaultdict(list)
        for binding in bindings(target.tree.body):
            node = binding.statement
            if node in guarded or isinstance(node, ast.AnnAssign) and node.value is None:
                continue
            if isinstance(node, ast.ImportFrom) and isinstance(binding.node, ast.alias):
                origin = from_module(node, target.package)
                if origin:
                    result[binding.name].append((origin, binding.node.name))
            else:
                result[binding.name].append(None)
        return result

    def exported(parent: str, name: str, seen: set[tuple[str, str]]) -> bool:
        if parent not in modules:
            # Do not import external packages. A local stub alone is not a runtime module.
            return parent.partition(".")[0] not in local
        if parent in packages and f"{parent}.{name}" in modules:
            return True
        if (parent, name) in seen:
            return False
        return any(
            origin is None or exported(*origin, seen | {(parent, name)})
            for origin in exports(parent).get(name, ())
        )

    for path in sorted(changed):
        previous = before.get(path)
        old: Counter[tuple[str, str, str]] = (
            Counter((p, n, a) for p, n, a, _ in _runtime_names(previous)) if previous else Counter()
        )
        for parent, name, alias, line in _runtime_names(after[path]):
            key = (parent, name, alias)
            if old[key]:
                old[key] -= 1
            elif not exported(parent, name, set()):
                raise BackendError(
                    "UNSUPPORTED_TARGET",
                    f"Cannot resolve added runtime import: from {parent} import {name}",
                    {
                        "reason": "unresolved_import",
                        "path": path,
                        "line": line,
                        "module": parent,
                        "name": name,
                    },
                )


def _runtime_import_line(module: _ParsedModule, name: str) -> int | None:
    for node in _runtime_imports(module):
        if isinstance(node, ast.Import):
            if any(alias.name == name for alias in node.names):
                return node.lineno
        else:
            parent = from_module(node, module.package)
            if (
                parent == name
                or parent is not None
                and any(f"{parent}.{alias.name}" == name for alias in node.names)
            ):
                return node.lineno
    return None


def _relative_or_absolute(level: int, package: tuple[str, ...], destination: str) -> str:
    if level:
        base = ".".join(package[: len(package) - level + 1]) + "."
        if destination.startswith(base):
            return "." * level + destination[len(base) :]
    return destination


# A rewritten statement: literal text, or a module and the aliases it imports.
_Statement = str | tuple[str, list[ast.alias]]


def _alias_text(alias: ast.alias) -> str:
    return f"{alias.name} as {alias.asname}" if alias.asname else alias.name


def _import_text(module: str, names: list[ast.alias]) -> str:
    return f"from {module} import {', '.join(_alias_text(alias) for alias in names)}"


def _import_comments(
    path: str, node: ast.Import | ast.ImportFrom, lines: list[str], segment: str, column: int
) -> tuple[str | None, dict[int, str]]:
    """Attribute each comment inside an import to its opening line or to one imported name.

    A comment belongs to a name when that name is the only one on the comment's line and ends
    before it; it is the opening comment when it follows the opening parenthesis and precedes
    every name. Any other comment has no owner that a split could keep, so the import is
    refused.
    """
    spans: list[tuple[int, int, int]] = []
    for index, alias in enumerate(node.names):
        assert alias.end_lineno is not None and alias.end_col_offset is not None
        start = character_column(lines[alias.lineno - 1], alias.col_offset)
        end = character_column(lines[alias.end_lineno - 1], alias.end_col_offset)
        spans.append((index, alias.lineno, start))
        spans.append((index, alias.end_lineno, end))
    opening: str | None = None
    comments: dict[int, str] = {}
    for token in tokenize.generate_tokens(io.StringIO(segment).readline):
        if token.type != tokenize.COMMENT:
            continue
        row = node.lineno + token.start[0] - 1
        col = token.start[1] + (column if token.start[0] == 1 else 0)
        owners = {index for index, line, _ in spans if line == row}
        if not owners and (row, col) < spans[0][1:] and lines[row - 1][:col].rstrip().endswith("("):
            opening = token.string
            continue
        if len(owners) != 1:
            _unsupported(path, "import_not_rewritable", node.lineno)
        (owner,) = owners
        alias = node.names[owner]
        if (
            alias.end_lineno != row
            or any(line == row and position > col for _, line, position in spans)
            or owner in comments
        ):
            _unsupported(path, "import_not_rewritable", node.lineno)
        comments[owner] = token.string
    return opening, comments


def _render_import(
    statement: _Statement,
    node: ast.Import | ast.ImportFrom,
    opening: str | None,
    comments: dict[int, str],
    indent: str,
    trailing: str | None,
) -> str:
    """Render one statement of a rewrite.

    The opening and trailing comments apply to the whole original statement, so every
    statement of a split carries them; a name's own comment stays with that name.
    """
    if isinstance(statement, str):
        return statement
    module, names = statement
    positions = {id(alias): index for index, alias in enumerate(node.names)}
    owned = [comments.get(positions[id(alias)]) for alias in names]
    tail = f"  {trailing}" if trailing else ""
    if not any(owned) and not opening:
        # A comment ends its line, so it is never put before code that may follow the import.
        return _import_text(module, names) + tail
    head = f"from {module} import ({f'  {opening}' if opening else ''}"
    body = [
        f"{indent}    {_alias_text(alias)},{f'  {comment}' if comment else ''}"
        for alias, comment in zip(names, owned, strict=True)
    ]
    return "\n".join([head, *body, f"{indent}){tail}"])


def _apply_import_rewrites(
    path: str,
    content: bytes | str,
    rewrites: Iterable[tuple[ast.Import | ast.ImportFrom, list[_Statement]]],
    *,
    destination: bool,
) -> str:
    text = decode_source(content) if isinstance(content, bytes) else content
    lines = text.split("\n")
    offsets = [0]
    for line in lines:
        offsets.append(offsets[-1] + len(line) + 1)
    original = text
    for node, replacements in sorted(
        rewrites, key=lambda item: (item[0].lineno, item[0].col_offset), reverse=True
    ):
        assert node.end_lineno is not None and node.end_col_offset is not None
        first = node.lineno - 1
        last = node.end_lineno - 1
        first_column = character_column(lines[first], node.col_offset)
        last_column = character_column(lines[last], node.end_col_offset)
        start = offsets[first] + first_column
        end = offsets[last] + last_column
        prefix = lines[first][:first_column]
        suffix = lines[last][last_column:].lstrip()
        if (destination or len(replacements) == 2) and (
            prefix.strip() or suffix and not suffix.startswith("#")
        ):
            _unsupported(path, "import_not_rewritable", node.lineno)
        if all(isinstance(statement, str) for statement in replacements):
            tokens = tokenize.generate_tokens(io.StringIO(original[start:end]).readline)
            if any(token.type == tokenize.COMMENT for token in tokens):
                _unsupported(path, "import_not_rewritable", node.lineno)
            opening, comments = None, {}
        else:
            opening, comments = _import_comments(
                path, node, lines, original[start:end], first_column
            )
        trailing = None
        if len(replacements) > 1 and suffix:
            # The comment after the statement belongs to all of it; render it on each part.
            trailing = suffix.rstrip()
            end = offsets[last] + len(lines[last])
        if not replacements:
            start = offsets[first]
            end = min(offsets[last + 1], len(original))
        indent = lines[first][: len(lines[first]) - len(lines[first].lstrip())]
        rendered = [
            _render_import(statement, node, opening, comments, indent, trailing)
            for statement in replacements
        ]
        replacement = ("\n" + prefix).join(rendered)
        text = text[:start] + replacement + text[end:]
    return text


def _check_source(root: Path, source: str) -> None:
    try:
        mode = source_lstat(root, source).st_mode
    except FileNotFoundError:
        _invalid_path(source, "source_not_found", "from")
    except ValueError:
        _unsupported(source, "not_a_module")
    except OSError as error:
        if error.errno not in {errno.ENOTDIR, errno.ELOOP}:
            raise
        _unsupported(source, "not_a_module")
    if not stat.S_ISREG(mode) or not source.endswith(".py"):
        _unsupported(source, "not_a_module")
    if PurePosixPath(source).name == "__init__.py":
        _unsupported(source, "init_module")


def _destination_exists(root: Path, destination: str) -> bool:
    try:
        mode = source_lstat(root, destination).st_mode
    except ValueError:
        _invalid_path(destination, "not_a_module_path", "to")
    except OSError as error:
        if error.errno not in {errno.ENOENT, errno.ENOTDIR, errno.ELOOP}:
            raise
        parent = PurePosixPath(destination).parent.as_posix()
        if parent == ".":
            return False
        try:
            if stat.S_ISDIR(source_lstat(root, parent).st_mode):
                return False
        except OSError as parent_error:
            if parent_error.errno not in {errno.ENOENT, errno.ENOTDIR, errno.ELOOP}:
                raise
        _unsupported(destination, "destination_parent_missing")
    if not stat.S_ISREG(mode):
        _unsupported(destination, "not_a_module")
    return True


def _read_module(root: Path, path: str) -> ast.Module:
    content = read_source(root, path)
    if content is None:
        raise BackendError("BACKEND_RACE", "Target changed during planning", {"path": path})
    return parse_module(content, path)


def _invalid_symbol() -> NoReturn:
    raise BackendError("INVALID_REQUEST", "Expected a Python identifier", {"field": "symbol"})


def validate_move_symbol(
    root: Path,
    source: str,
    symbol: str,
    destination: str,
    source_folders: tuple[str, ...],
) -> SymbolMove:
    parts = symbol.split(".")
    if not all(_identifier(part) for part in parts) or len(parts) > 2:
        _invalid_symbol()
    normalized = unicodedata.normalize("NFKC", symbol)
    _check_source(root, source)
    if destination == source:
        _invalid_path(destination, "same_path", "to")
    path = PurePosixPath(destination)
    if not destination.endswith(".py"):
        _invalid_path(destination, "not_a_module_path", "to")
    if path.name == "__init__.py":
        _unsupported(destination, "init_module")
    source_folder = containing_folder(PurePosixPath(source), source_folders)
    destination_folder = containing_folder(path, source_folders)
    if not all(
        _identifier(part) for part in path.relative_to(destination_folder).with_suffix("").parts
    ):
        _invalid_path(destination, "not_a_module_path", "to")
    exists = _destination_exists(root, destination)
    original = _read_module(root, source)
    if len(parts) == 2:
        owner, name = normalized.split(".")
        _refuse_class_attribute(original, source, symbol, owner, name)
        _invalid_symbol()
    selected, location = _selected_statement(original, source, normalized)
    package = file_package(source, source_folders)
    destination_module = qualified_name(destination, source_folders, "").removesuffix(".")
    source_module = _ParsedModule(
        qualified_name(source, source_folders, "").removesuffix("."), package, original
    )
    move = SymbolMove(
        source,
        destination,
        normalized,
        source_folders,
        source_folder,
        destination_folder,
        exists,
        location,
        type_imports(original, selected, package, source),
        _destination_dependencies(source_module, selected, destination_module),
        builtin_dependencies(original, selected),
    )
    if exists:
        module = _read_module(root, destination)
        package = file_package(destination, source_folders)
        allowed = {
            alias
            for node in module.body
            if isinstance(node, ast.ImportFrom) and from_module(node, package) == move.source_module
            for alias in node.names
            if _source_alias(alias, normalized)
        }
        for binding in bindings(module.body):
            if _same_name(binding.name, normalized) and binding.node not in allowed:
                raise BackendError(
                    "DESTINATION_EXISTS",
                    "Destination already binds the moved symbol",
                    {"path": destination, "symbol": symbol, "line": binding.node.lineno},
                )
    return move

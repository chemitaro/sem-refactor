import ast
import errno
import keyword
import stat
import unicodedata
from dataclasses import dataclass
from pathlib import Path, PurePosixPath
from typing import NoReturn

from .movefile import containing_folder, file_package, from_module, has_initializer, package_chain
from .protocol import BackendError
from .symbols import SymbolLocation, bindings, qualified_name
from .workspace import read_source, source_lstat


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


def _parse(content: bytes, path: str) -> ast.Module:
    try:
        return ast.parse(content, filename=path)
    except SyntaxError as error:
        details: dict[str, object] = {"path": path}
        if error.lineno is not None:
            details["line"] = error.lineno
        raise BackendError("UNSUPPORTED_SYNTAX", error.msg, details) from error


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


def _selected_statement(
    module: ast.Module, path: str, symbol: str
) -> tuple[ast.stmt, SymbolLocation]:
    scope = bindings(module.body)
    matches = [binding for binding in scope if _same_name(binding.name, symbol)]
    if not matches:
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

    @property
    def source_module(self) -> str:
        return qualified_name(self.source, self.source_folders, self.symbol).rpartition(".")[0]

    def check_listing(self, shadow: Path, originals: dict[str, bytes]) -> None:
        for path, exists in ((self.source, True), (self.destination, self.destination_exists)):
            if exists and path not in originals:
                _unsupported(path, "not_in_listing")
        for path, folder, reason in (
            (self.source, self.source_folder, "source_not_in_package"),
            (self.destination, self.destination_folder, "destination_not_in_package"),
        ):
            for directory in package_chain(PurePosixPath(path).parent, folder):
                if not has_initializer(shadow, directory):
                    _unsupported(directory.as_posix(), reason)
            if has_initializer(shadow, folder):
                _unsupported(folder.as_posix(), "source_folder_is_package")

    def check_star_imports(self, originals: dict[str, bytes]) -> None:
        for path, content in originals.items():
            if path in (self.source, self.destination):
                continue
            try:
                module = ast.parse(content)
            except SyntaxError:
                continue
            package = file_package(path, self.source_folders)
            for node in ast.walk(module):
                if (
                    isinstance(node, ast.ImportFrom)
                    and from_module(node, package) == self.source_module
                    and any(alias.name == "*" for alias in node.names)
                ):
                    _unsupported(path, "star_import", node.lineno)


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
    return _parse(content, path)


def validate_move_symbol(
    root: Path,
    source: str,
    symbol: str,
    destination: str,
    source_folders: tuple[str, ...],
) -> SymbolMove:
    if not _identifier(symbol):
        raise BackendError("INVALID_REQUEST", "Expected a Python identifier", {"field": "symbol"})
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
    _, location = _selected_statement(_read_module(root, source), source, normalized)
    move = SymbolMove(
        source,
        destination,
        normalized,
        source_folders,
        source_folder,
        destination_folder,
        exists,
        location,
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

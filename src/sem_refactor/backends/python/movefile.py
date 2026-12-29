import ast
import errno
import keyword
import os
import stat
import unicodedata
from collections.abc import Iterable
from dataclasses import dataclass
from pathlib import Path, PurePosixPath
from typing import NoReturn, cast

from .protocol import BackendError
from .source import try_parse_module
from .workspace import source_lstat

_DESTINATION_NOT_IN_PACKAGE_MESSAGE = (
    "Destination directory has no __init__.py or is the top level of a source folder"
)


@dataclass(frozen=True)
class MoveTarget:
    source: PurePosixPath
    source_folder: PurePosixPath
    destination_folder: PurePosixPath
    is_package: bool
    new_directories: tuple[PurePosixPath, ...]
    steps: tuple[PurePosixPath, ...]

    def module_parts(self, path: PurePosixPath, folder: PurePosixPath) -> tuple[str, ...]:
        parts = path.relative_to(folder).parts
        return parts if self.is_package else (*parts[:-1], path.stem)

    def module_names(self) -> tuple[str, str]:
        return (
            ".".join(self.module_parts(self.source, self.source_folder)),
            ".".join(self.module_parts(self.steps[-1], self.destination_folder)),
        )

    def leftover_patterns(self) -> list[str]:
        parts = self.module_parts(self.source, self.source_folder)
        dotted = ".".join(parts)
        return [dotted] if len(parts) == 1 else [dotted, "/".join(parts)]

    def check_listing(self, shadow: Path) -> None:
        listed_file = self.source / "__init__.py" if self.is_package else self.source
        if not (shadow / listed_file).is_file():
            _unsupported(
                self.source.as_posix(), "not_in_listing", "Source is excluded from the shadow"
            )
        if self.source.parent == self.steps[-1].parent:
            return

        parent = self.steps[-1].parent
        if parent == self.destination_folder:
            _unsupported(
                parent.as_posix(), "destination_not_in_package", _DESTINATION_NOT_IN_PACKAGE_MESSAGE
            )
        for directory in package_chain(parent, self.destination_folder):
            if directory not in self.new_directories and not has_initializer(shadow, directory):
                _unsupported(
                    directory.as_posix(),
                    "destination_not_in_package",
                    _DESTINATION_NOT_IN_PACKAGE_MESSAGE,
                )
        for directory in package_chain(self.source.parent, self.source_folder):
            if not has_initializer(shadow, directory):
                _unsupported(
                    directory.as_posix(),
                    "source_not_in_package",
                    "Source parent directory has no __init__.py",
                )

        folders = [self.destination_folder]
        if self.source.parent != self.source_folder:
            folders.append(self.source_folder)
        for folder in folders:
            if has_initializer(shadow, folder):
                _unsupported(
                    folder.as_posix(),
                    "source_folder_is_package",
                    "Source folder must not itself be a package for this move",
                )


def package_chain(parent: PurePosixPath, folder: PurePosixPath) -> tuple[PurePosixPath, ...]:
    relative = parent.relative_to(folder)
    return tuple(
        folder.joinpath(*relative.parts[:depth]) for depth in range(1, len(relative.parts) + 1)
    )


def has_initializer(shadow: Path, directory: PurePosixPath) -> bool:
    return (shadow / directory / "__init__.py").is_file()


def _unsupported(path: str, reason: str, message: str) -> NoReturn:
    raise BackendError("UNSUPPORTED_TARGET", message, {"path": path, "reason": reason})


def _source_is_package(root: Path, source: str, source_folders: tuple[str, ...]) -> bool:
    try:
        info = root.lstat() if source == "." else source_lstat(root, source)
    except FileNotFoundError as error:
        raise BackendError(
            "INVALID_REQUEST",
            "Move source does not exist",
            {"path": source, "reason": "source_not_found"},
        ) from error
    except ValueError:
        _unsupported(source, "not_a_module", "Expected a Python module or package")
    except OSError as error:
        if error.errno not in {errno.ENOTDIR, errno.ELOOP}:
            raise
        _unsupported(source, "not_a_module", "Expected a Python module or package")

    path = PurePosixPath(source)
    if stat.S_ISREG(info.st_mode):
        if path.name == "__init__.py":
            _unsupported(source, "init_module", "Move the package instead of its __init__.py")
        if path.suffix == ".py":
            return False
    elif stat.S_ISDIR(info.st_mode):
        if source in source_folders:
            _unsupported(source, "source_folder", "Cannot move a Python source folder")
        if source != ".":
            try:
                initializer = source_lstat(root, (path / "__init__.py").as_posix())
            except FileNotFoundError:
                pass
            else:
                if stat.S_ISREG(initializer.st_mode):
                    return True
        _unsupported(
            source, "namespace_package", "Source directory has no __init__.py (namespace package)"
        )
    _unsupported(source, "not_a_module", "Expected a Python module or package")


def containing_folder(path: PurePosixPath, folders: tuple[str, ...]) -> PurePosixPath:
    for folder in sorted(map(PurePosixPath, folders), key=lambda item: -len(item.parts)):
        if path != folder and path.is_relative_to(folder):
            return folder
    _unsupported(path.as_posix(), "outside_source_folders", "Path is outside Python source folders")


def _is_case_insensitive(root: Path) -> bool:
    for path in (root, *root.parents):
        alternate = path.name.swapcase()
        if alternate != path.name:
            try:
                return os.path.samestat(path.lstat(), path.with_name(alternate).lstat())
            except FileNotFoundError:
                return False
    return True


def _fold(path: PurePosixPath) -> str:
    return unicodedata.normalize("NFC", path.as_posix()).casefold()


def destination_exists(root: Path, destination: PurePosixPath, source: PurePosixPath) -> bool:
    # Match the core's filesystem rules without importing the core into the backend.
    try:
        target = (root / destination).lstat()
    except NotADirectoryError:
        return True
    except FileNotFoundError:
        for parent in destination.parents[:-1]:
            path = root / parent
            try:
                info = path.lstat()
            except FileNotFoundError:
                continue
            except NotADirectoryError:
                return True
            if stat.S_ISLNK(info.st_mode):
                try:
                    info = path.stat()
                except OSError as error:
                    if error.errno in {errno.ENOENT, errno.ENOTDIR, errno.ELOOP}:
                        return True
                    raise
            return not stat.S_ISDIR(info.st_mode)
        return False
    if source != destination and _fold(source) == _fold(destination) and _is_case_insensitive(root):
        try:
            return not os.path.samestat(target, (root / source).lstat())
        except (FileNotFoundError, NotADirectoryError):
            pass
    return True


def _missing_directories(root: Path, parent: PurePosixPath) -> tuple[PurePosixPath, ...]:
    missing: list[PurePosixPath] = []
    while parent != PurePosixPath("."):
        try:
            (root / parent).lstat()
        except FileNotFoundError:
            missing.append(parent)
            parent = parent.parent
        else:
            break
    return tuple(reversed(missing))


def _steps(
    root: Path, source: PurePosixPath, destination: PurePosixPath
) -> tuple[PurePosixPath, ...]:
    if source.parent == destination.parent or source.name == destination.name:
        return (destination,)
    move_first = destination.with_name(source.name)
    if not destination_exists(root, move_first, source):
        return move_first, destination
    rename_first = source.with_name(destination.name)
    if not destination_exists(root, rename_first, source):
        return rename_first, destination
    raise BackendError(
        "DESTINATION_EXISTS",
        "Both intermediate move paths already exist",
        {"path": move_first.as_posix(), "reason": "intermediate_exists"},
    )


def validate_move(
    root: Path, source: str, destination: str, source_folders: tuple[str, ...]
) -> MoveTarget:
    is_package = _source_is_package(root, source, source_folders)
    old = PurePosixPath(source)
    new = PurePosixPath(destination)
    if new == old:
        raise BackendError(
            "INVALID_REQUEST", "Source and destination match", {"reason": "same_path"}
        )
    if is_package and new.is_relative_to(old):
        raise BackendError(
            "INVALID_REQUEST",
            "Cannot move a package into itself",
            {"reason": "destination_inside_source"},
        )
    old_folder = containing_folder(old, source_folders)
    new_folder = containing_folder(new, source_folders)
    if new.name == "__init__.py":
        _unsupported(destination, "init_module", "Cannot move to __init__.py")
    parts = new.relative_to(new_folder).parts
    if not is_package:
        parts = (*parts[:-1], new.stem) if new.suffix == ".py" else ()
    if (
        not parts
        or new.as_posix() != destination
        or any(not part.isidentifier() or keyword.iskeyword(part) for part in parts)
    ):
        raise BackendError(
            "INVALID_REQUEST",
            "Expected a Python module path",
            {"field": "to", "reason": "not_a_module_path"},
        )
    if destination_exists(root, new, old):
        raise BackendError(
            "DESTINATION_EXISTS", "Move destination already exists", {"path": destination}
        )
    return MoveTarget(
        old,
        old_folder,
        new_folder,
        is_package,
        _missing_directories(root, new.parent),
        _steps(root, old, new),
    )


@dataclass(frozen=True)
class ImportChange:
    original_path: str
    original: bytes
    path: str
    content: bytes


_ImportSite = tuple[tuple[str, str, str, int], ...]


def _imports(content: bytes) -> dict[_ImportSite, ast.Import | ast.ImportFrom] | None:
    tree = try_parse_module(content)
    if tree is None:
        return None
    imports: dict[_ImportSite, ast.Import | ast.ImportFrom] = {}

    # Reformatting an earlier import can change line numbers. Follow the statement
    # through its enclosing suites, distinguishing e.g. the two arms of an if.
    pending: list[tuple[ast.AST, _ImportSite]] = [(tree, ())]
    while pending:
        parent, site = pending.pop()
        scope = (
            parent.name
            if isinstance(parent, (ast.FunctionDef, ast.AsyncFunctionDef, ast.ClassDef))
            else ""
        )
        for field, children in ast.iter_fields(parent):
            if not isinstance(children, list):
                continue
            for index, child in enumerate(cast(list[object], children)):
                if not isinstance(child, (ast.stmt, ast.ExceptHandler, ast.match_case)):
                    continue
                path = (*site, (type(parent).__name__, scope, field, index))
                if isinstance(child, (ast.Import, ast.ImportFrom)):
                    imports[path] = child
                else:
                    pending.append((child, path))
    return imports


def file_package(path: str, folders: tuple[str, ...]) -> tuple[str, ...]:
    file = PurePosixPath(path)
    folder = max(
        (folder for folder in map(PurePosixPath, folders) if file.is_relative_to(folder)),
        key=lambda item: len(item.parts),
        default=None,
    )
    # The parent directory is the package both for a module and for __init__.
    return () if folder is None else file.parent.relative_to(folder).parts


def from_module(node: ast.ImportFrom, package: tuple[str, ...]) -> str | None:
    if node.level == 0:
        return node.module
    if node.level > len(package):
        return None
    parts = package[: len(package) - node.level + 1]
    return ".".join((*parts, node.module)) if node.module else ".".join(parts)


def _within_module(name: str, module: str) -> bool:
    return name == module or name.startswith(module + ".")


def _same_import(
    original: ast.ImportFrom, expected: str | None, updated: ast.ImportFrom, actual: str | None
) -> bool:
    if expected != actual:
        return False
    if expected is None:
        # Preserve only the same already-unresolvable import.
        return ast.dump(original) == ast.dump(updated)

    def bindings(node: ast.ImportFrom) -> list[tuple[str, str]]:
        return [(alias.name, alias.asname or alias.name) for alias in node.names]

    return bindings(original) == bindings(updated)


def _import_issues(
    change: ImportChange, source_folders: tuple[str, ...], old: str, new: str
) -> Iterable[tuple[int, str]]:
    original = _imports(change.original)
    final = _imports(change.content)
    if original is None or final is None:
        return

    original_package = file_package(change.original_path, source_folders)
    final_package = file_package(change.path, source_folders)
    package_changed = original_package != final_package
    expected: set[str] = set()
    already_unresolved: set[tuple[int, str | None]] = set()
    relative: dict[_ImportSite, tuple[ast.ImportFrom, str | None]] = {}
    for site, node in original.items():
        if isinstance(node, ast.ImportFrom):
            module = from_module(node, original_package)
            if module is None:
                already_unresolved.add((node.level, node.module))
            else:
                if _within_module(module, old):
                    module = new + module[len(old) :]
                expected.add(module)
            if package_changed and node.level:
                relative[site] = node, module

    for site, node in final.items():
        previous = relative.pop(site, None)
        if isinstance(node, ast.Import):
            if previous is not None:
                yield node.lineno, "relative_import_not_rewritten"
                continue
            names = [alias.name for alias in node.names]
        else:
            module = from_module(node, final_package)
            # Another statement may already import the wrong destination, even
            # with the same alias. Check the original site after an absolute rewrite too.
            if previous is not None:
                preserved = _same_import(*previous, node, module)
            elif node.level:
                preserved = not package_changed and (
                    module in expected or (node.level, node.module) in already_unresolved
                )
            else:
                preserved = True
            if not preserved:
                yield node.lineno, "relative_import_not_rewritten"
                continue
            names = (
                []
                if module is None
                else [module, *(f"{module}.{alias.name}" for alias in node.names)]
            )
        if any(_within_module(name, old) and not _within_module(name, new) for name in names):
            yield node.lineno, "import_not_rewritten"
    for missing, _ in relative.values():
        yield missing.lineno, "relative_import_not_rewritten"


def check_imports(
    changes: Iterable[ImportChange], source_folders: tuple[str, ...], old: str, new: str
) -> None:
    first: tuple[str, int, str] | None = None
    count = 0
    for change in changes:
        for line, reason in _import_issues(change, source_folders, old, new):
            if first is None or (change.path, line) < first[:2]:
                first = change.path, line, reason
            count += 1
    if first is not None:
        path, line, reason = first
        raise BackendError(
            "UNSUPPORTED_TARGET",
            "Move leaves an import pointing at the wrong module",
            {"path": path, "line": line, "reason": reason, "count": count - 1},
        )

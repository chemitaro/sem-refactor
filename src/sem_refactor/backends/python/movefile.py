import errno
import keyword
import os
import stat
import unicodedata
from dataclasses import dataclass
from pathlib import Path, PurePosixPath
from typing import NoReturn

from .protocol import BackendError
from .workspace import source_lstat


@dataclass(frozen=True)
class MoveTarget:
    source: PurePosixPath
    source_folder: PurePosixPath
    destination_folder: PurePosixPath
    is_package: bool
    new_directories: tuple[PurePosixPath, ...]
    steps: tuple[PurePosixPath, ...]

    def leftover_patterns(self) -> list[str]:
        parts = self.source.relative_to(self.source_folder).parts
        if not self.is_package:
            parts = (*parts[:-1], self.source.stem)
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
            _unsupported(parent.as_posix(), "destination_not_in_package", "Expected a package")
        for directory in _package_chain(parent, self.destination_folder):
            if directory not in self.new_directories and not _has_initializer(shadow, directory):
                _unsupported(
                    directory.as_posix(), "destination_not_in_package", "Expected a package"
                )
        for directory in _package_chain(self.source.parent, self.source_folder):
            if not _has_initializer(shadow, directory):
                _unsupported(directory.as_posix(), "source_not_in_package", "Expected a package")

        folders = [self.destination_folder]
        if self.source.parent != self.source_folder:
            folders.append(self.source_folder)
        for folder in folders:
            if _has_initializer(shadow, folder):
                _unsupported(
                    folder.as_posix(),
                    "source_folder_is_package",
                    "Source folder must not itself be a package for this move",
                )


def _package_chain(parent: PurePosixPath, folder: PurePosixPath) -> tuple[PurePosixPath, ...]:
    relative = parent.relative_to(folder)
    return tuple(
        folder.joinpath(*relative.parts[:depth]) for depth in range(1, len(relative.parts) + 1)
    )


def _has_initializer(shadow: Path, directory: PurePosixPath) -> bool:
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
        _unsupported(source, "namespace_package", "Expected a package with a regular __init__.py")
    _unsupported(source, "not_a_module", "Expected a Python module or package")


def _containing_folder(path: PurePosixPath, folders: tuple[str, ...]) -> PurePosixPath:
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
            "Destination is inside the source package",
            {"reason": "destination_inside_source"},
        )
    old_folder = _containing_folder(old, source_folders)
    new_folder = _containing_folder(new, source_folders)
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

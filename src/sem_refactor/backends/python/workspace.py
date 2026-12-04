import errno
import hashlib
import os
import shutil
import stat
import subprocess
import tempfile
from codecs import BOM_UTF8
from collections.abc import Callable, Generator, Iterable, Iterator
from contextlib import contextmanager
from dataclasses import dataclass
from pathlib import Path
from typing import Literal, NotRequired, TypedDict

from .environment import Environment
from .protocol import BackendError

_EXCLUDED_DIRECTORIES = frozenset(
    {".git", ".venv", "venv", "node_modules", "__pycache__", ".tox", ".nox", "build", "dist"}
)
_VANISHED_OR_SYMLINK = {errno.ENOENT, errno.ENOTDIR, errno.ELOOP}
_DIRECTORY_FLAGS = os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW


@dataclass(frozen=True)
class ResourceEvent:
    kind: Literal["move", "create", "remove"]
    path: str
    destination: str | None = None


class Warning(TypedDict):
    code: str
    message: str
    path: NotRequired[str]
    line: NotRequired[int]


@dataclass(frozen=True)
class OperationResult:
    events: tuple[ResourceEvent, ...] = ()
    warnings: tuple[Warning, ...] = ()


class PlanChanges(TypedDict):
    edits: list[dict[str, str]]
    moves: list[dict[str, str]]
    creates: list[dict[str, str]]
    deletes: list[dict[str, str]]
    base_hashes: dict[str, str]


@dataclass(frozen=True)
class WorkspaceResult:
    changes: PlanChanges
    warnings: tuple[Warning, ...]


def _path_parts(path: str) -> list[str]:
    parts = path.split("/")
    if (
        "\x00" in path
        or "\\" in path
        or any(part.lower() in {"", ".", "..", ".git"} for part in parts)
    ):
        raise ValueError(f"Invalid relative path: {path!r}")
    path.encode("utf-8")
    return parts


@contextmanager
def _parent(root: Path, path: str) -> Generator[tuple[int, str]]:
    # Open relative to the preceding directory so a symlink cannot redirect a read.
    *parents, name = _path_parts(path)
    directory = os.open(root, _DIRECTORY_FLAGS)
    try:
        for part in parents:
            child = os.open(part, _DIRECTORY_FLAGS, dir_fd=directory)
            os.close(directory)
            directory = child
        yield directory, name
    finally:
        os.close(directory)


def source_lstat(root: Path, path: str) -> os.stat_result:
    with _parent(root, path) as (directory, name):
        return os.lstat(name, dir_fd=directory)


def read_source(root: Path, path: str, *, reject_symlink: bool = False) -> bytes | None:
    try:
        with _parent(root, path) as (directory, name):
            mode = os.lstat(name, dir_fd=directory).st_mode
            if reject_symlink and stat.S_ISLNK(mode):
                raise BackendError(
                    "UNSUPPORTED_TARGET",
                    "Package contains a listed symbolic link",
                    {"path": path, "reason": "symlink_in_package"},
                )
            if not stat.S_ISREG(mode):
                return None
            flags = os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK
            with os.fdopen(os.open(name, flags, dir_fd=directory), "rb") as file:
                if stat.S_ISREG(os.fstat(file.fileno()).st_mode):
                    return file.read()
    except OSError as error:
        if error.errno not in _VANISHED_OR_SYMLINK:
            raise
    return None


def _git_paths(root: Path) -> Iterator[str]:
    try:
        result = subprocess.run(
            [
                "git",
                "-C",
                str(root),
                "ls-files",
                "-z",
                "--cached",
                "--others",
                "--exclude-standard",
                "--",
                ".",
            ],
            stdin=subprocess.DEVNULL,
            capture_output=True,
            timeout=15,
            check=True,
            env={key: value for key, value in os.environ.items() if not key.startswith("GIT_")},
        )
    except (OSError, subprocess.SubprocessError) as error:
        raise BackendError(
            "UNSUPPORTED_ENGINE",
            "Git could not list target files",
            {"reason": "git_listing_unavailable"},
        ) from error
    for path in result.stdout.split(b"\0"):
        if path:
            yield os.fsdecode(path)


def _walk_paths(root: Path, include_tree: str | None) -> Iterator[str]:
    for directory, children, files in os.walk(root, followlinks=False):
        children[:] = [name for name in children if name not in _EXCLUDED_DIRECTORIES]
        folder = Path(directory)
        if include_tree is not None and folder.is_relative_to(root / include_tree):
            for name in children:
                child = folder / name
                if child.is_symlink():
                    yield child.relative_to(root).as_posix()
        for name in files:
            yield (folder / name).relative_to(root).as_posix()


def _source_paths(root: Path, include_tree: str | None) -> Iterator[str]:
    def has_git_marker(directory: Path) -> bool:
        marker = directory / ".git"
        return marker.is_dir() or marker.is_file()

    with_git = any(has_git_marker(parent) for parent in (root, *root.parents))
    paths = _git_paths(root) if with_git else _walk_paths(root, include_tree)
    for path in sorted(set(paths)):
        in_package = include_tree is not None and path.startswith(include_tree + "/")
        if not in_package and Path(path).suffix not in {".py", ".pyi"}:
            continue
        try:
            _path_parts(path)
        except ValueError:
            continue
        yield path


def _hash(data: bytes) -> str:
    return "sha256:" + hashlib.sha256(data).hexdigest()


def _copy_sources(
    root: Path, shadow: Path, include_tree: str | None
) -> tuple[dict[str, str], set[str]]:
    hashes: dict[str, str] = {}
    bom_paths: set[str] = set()
    for path in _source_paths(root, include_tree):
        in_package = include_tree is not None and path.startswith(include_tree + "/")
        data = read_source(root, path, reject_symlink=in_package)
        if data is None:
            continue
        destination = shadow / path
        hashes[path] = _hash(data)
        if destination.suffix in {".py", ".pyi"} and data.startswith(BOM_UTF8):
            bom_paths.add(path)
            data = data[len(BOM_UTF8) :]
        destination.parent.mkdir(parents=True, exist_ok=True)
        destination.write_bytes(data)
    return hashes, bom_paths


def final_paths(
    originals: Iterable[str], events: tuple[ResourceEvent, ...]
) -> dict[str, str | None]:
    current: dict[str, str | None] = {path: path for path in originals}
    for event in events:
        _path_parts(event.path)
        if event.kind == "create":
            if event.path in current:
                raise ValueError(f"Created file already exists in shadow: {event.path}")
            current[event.path] = None
        elif event.kind == "remove":
            del current[event.path]
        else:
            destination = event.destination
            if destination is None:
                raise ValueError("Move event has no destination")
            _path_parts(destination)
            original = current.pop(event.path)
            if destination in current:
                raise ValueError(f"Move destination already exists in shadow: {destination}")
            current[destination] = original
    return current


def _decode(path: str, data: bytes) -> str:
    try:
        return data.decode("utf-8")
    except UnicodeDecodeError as error:
        raise BackendError(
            "UNSUPPORTED_TARGET", "Plan content must be UTF-8", {"path": path}
        ) from error


def _changes(
    shadow: Path, originals: dict[str, str], bom_paths: set[str], events: tuple[ResourceEvent, ...]
) -> PlanChanges:
    current = final_paths(originals, events)
    surviving: dict[str, str] = {
        original: path for path, original in current.items() if original is not None
    }
    edits: list[dict[str, str]] = []
    moves: list[dict[str, str]] = []
    deletes: list[dict[str, str]] = []
    base_hashes: dict[str, str] = {}
    for original, digest in originals.items():
        path = surviving.get(original)
        if path is None:
            deletes.append({"path": original})
            base_hashes[original] = digest
            continue
        data = (shadow / path).read_bytes()
        if original in bom_paths:
            data = BOM_UTF8 + data
        if path != original:
            moves.append({"from": original, "to": path})
            base_hashes[original] = digest
        if _hash(data) != digest:
            edits.append({"path": original, "new_content": _decode(original, data)})
            base_hashes[original] = digest
    creates = [
        {"path": path, "content": _decode(path, (shadow / path).read_bytes())}
        for path in sorted(current)
        if current[path] is None
    ]
    return PlanChanges(
        edits=edits, moves=moves, creates=creates, deletes=deletes, base_hashes=base_hashes
    )


def _check_race(root: Path, paths: dict[str, str], started_at_ns: int) -> None:
    changed: list[str] = []
    for path in paths:
        try:
            info = source_lstat(root, path)
        except OSError as error:
            if error.errno not in _VANISHED_OR_SYMLINK:
                raise
            changed.append(path)
        else:
            if (
                not stat.S_ISREG(info.st_mode)
                or max(info.st_mtime_ns, info.st_ctime_ns) >= started_at_ns
            ):
                changed.append(path)
    if changed:
        raise BackendError(
            "BACKEND_RACE", "Source files changed during planning", {"paths": changed}
        )


def _ignored_files_warning(
    root: Path, include_tree: str, copied: dict[str, str]
) -> tuple[Warning, ...]:
    count = 0
    examples: list[str] = []
    try:
        with _parent(root, include_tree) as (parent, name):
            for directory, children, files, fd in os.fwalk(
                name, dir_fd=parent, follow_symlinks=False
            ):
                children.sort()
                relative = Path(include_tree).parent / directory
                for entry in sorted(children + files):
                    path = (relative / entry).as_posix()
                    if path in copied:
                        continue
                    try:
                        mode = os.lstat(entry, dir_fd=fd).st_mode
                    except FileNotFoundError:
                        continue
                    if stat.S_ISREG(mode) or stat.S_ISLNK(mode):
                        count += 1
                        if len(examples) < 5:
                            examples.append(
                                path.encode("utf-8", "backslashreplace").decode("utf-8")
                            )
    except OSError as error:
        if error.errno not in _VANISHED_OR_SYMLINK:
            raise
    if not count:
        return ()
    return (
        {
            "code": "IGNORED_FILES_NOT_MOVED",
            "message": (
                f"{count} file(s) under {include_tree} are not moved (e.g. {', '.join(examples)})"
            ),
            "path": include_tree,
        },
    )


def build_plan(
    root: Path,
    cwd: Path,
    started_at_ns: int,
    environment: Environment,
    operation: Callable[[Path, Environment], OperationResult],
    *,
    include_tree: str | None = None,
) -> WorkspaceResult:
    shadow = Path(tempfile.mkdtemp(prefix="shadow-", dir=cwd))
    try:
        originals, bom_paths = _copy_sources(root, shadow, include_tree)
        result = operation(shadow, environment)
        changes = _changes(shadow, originals, bom_paths, result.events)
        warnings = result.warnings
        if include_tree is not None:
            warnings += _ignored_files_warning(root, include_tree, originals)
        _check_race(root, changes["base_hashes"], started_at_ns)
        return WorkspaceResult(changes, warnings)
    finally:
        shutil.rmtree(shadow)

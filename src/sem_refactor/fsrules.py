import errno
import hashlib
import os
import stat
import unicodedata
from pathlib import Path

# A filesystem can reject the open before its non-regular mode can be inspected.
NON_FILE_OPEN_ERRORS = frozenset(
    {errno.ENOENT, errno.ENOTDIR, errno.EISDIR, errno.ENXIO, errno.EOPNOTSUPP}
)


def is_case_insensitive(directory: Path) -> bool:
    for path in (directory, *directory.parents):
        replacement = path.name.swapcase()
        if replacement != path.name:
            try:
                return os.path.samestat(path.lstat(), path.with_name(replacement).lstat())
            except FileNotFoundError:
                return False
    return True


def fold_name(name: str, *, case_insensitive: bool) -> str:
    return unicodedata.normalize("NFC", name).casefold() if case_insensitive else name


def resolved_parent(root: Path, rel: str) -> Path:
    return Path(os.path.realpath((root / rel).parent))


def relative_within(path: Path, root: Path) -> Path | None:
    if path.is_relative_to(root):
        return path.relative_to(root)
    if len(path.parts) < len(root.parts):
        return None

    # POSIX realpath resolves symlinks but can preserve a case alias on macOS.
    prefix = Path(*path.parts[: len(root.parts)])
    try:
        if prefix.samefile(root):
            return path.relative_to(prefix)
    except OSError:
        pass
    return None


def canonical_key(root_real: Path, rel: str, *, case_insensitive: bool | None = None) -> str:
    parent = resolved_parent(root_real, rel)
    if case_insensitive is None:
        case_insensitive = is_case_insensitive(root_real)
    relative = relative_within(parent / Path(rel).name, root_real)
    if relative is None:
        raise ValueError(f"Path {rel!r} does not resolve inside root")
    return fold_name(relative.as_posix(), case_insensitive=case_insensitive)


def destination_exists(root: Path, rel: str, *, move_source: str | None = None) -> bool:
    destination = root / rel
    try:
        target_stat = destination.lstat()
    except NotADirectoryError:
        return True
    except FileNotFoundError:
        for parent in destination.relative_to(root).parents:
            if parent == Path("."):
                break
            path = root / parent
            try:
                parent_stat = path.lstat()
            except FileNotFoundError:
                continue
            except NotADirectoryError:
                return True
            if stat.S_ISLNK(parent_stat.st_mode):
                try:
                    parent_stat = path.stat()
                except OSError as exc:
                    if exc.errno in {errno.ENOENT, errno.ENOTDIR, errno.ELOOP}:
                        return True
                    raise
            return not stat.S_ISDIR(parent_stat.st_mode)
        return False

    if (
        move_source is not None
        and rel != move_source
        and is_case_insensitive(root)
        and fold_name(rel, case_insensitive=True) == fold_name(move_source, case_insensitive=True)
    ):
        try:
            return not os.path.samestat(target_stat, (root / move_source).lstat())
        except (FileNotFoundError, NotADirectoryError):
            pass
    return True


def sha256_of_file(root: Path, rel: str) -> str | None:
    try:
        fd = os.open(root / rel, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
    except OSError as exc:
        if exc.errno == errno.ELOOP or exc.errno in NON_FILE_OPEN_ERRORS:
            return None
        raise
    try:
        if not stat.S_ISREG(os.fstat(fd).st_mode):
            return None
        with os.fdopen(fd, "rb", closefd=False) as stream:
            return "sha256:" + hashlib.file_digest(stream, "sha256").hexdigest()
    finally:
        os.close(fd)

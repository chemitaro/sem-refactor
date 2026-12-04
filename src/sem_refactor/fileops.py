import errno
import hashlib
import os
import signal
import stat
from collections.abc import Callable, Generator
from contextlib import contextmanager
from dataclasses import dataclass
from pathlib import Path
from types import FrameType

from .boundary import checked_parent, outside, symlink_source
from .errors import SemRefactorError
from .fsrules import NON_FILE_OPEN_ERRORS

DIRECTORY_FLAGS = os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW


@dataclass(frozen=True)
class PreContent:
    data: bytes
    mode: int


@dataclass
class InterruptGate:
    pending: bool = False

    def checkpoint(self) -> None:
        if self.pending:
            self.pending = False
            raise KeyboardInterrupt


@contextmanager
def interrupt_gate() -> Generator[InterruptGate, None, None]:
    gate = InterruptGate()
    previous_handler = signal.getsignal(signal.SIGINT)
    if previous_handler is None or previous_handler == signal.SIG_IGN:
        yield gate
        return

    def remember(_signum: int, _frame: FrameType | None) -> None:
        gate.pending = True

    try:
        signal.signal(signal.SIGINT, remember)
    except ValueError:
        # A worker thread cannot install handlers.
        yield gate
        return

    try:
        yield gate
    finally:
        signal.signal(signal.SIGINT, previous_handler)
        gate.pending = False


@contextmanager
def defer_interrupt() -> Generator[None, None, None]:
    # Deliver Ctrl-C only after a successful mutation has been recorded.
    previous = signal.pthread_sigmask(signal.SIG_BLOCK, {signal.SIGINT})
    try:
        yield
    finally:
        signal.pthread_sigmask(signal.SIG_SETMASK, previous)


def hash_bytes(content: bytes) -> str:
    return "sha256:" + hashlib.sha256(content).hexdigest()


class FileOps:
    def __init__(self, root: Path, git_tops: tuple[Path, ...], root_fd: int) -> None:
        self.root = root
        self.git_tops = git_tops
        self.root_fd = root_fd

    @contextmanager
    def open_parent(
        self,
        rel: str,
        *,
        on_create: Callable[[str, int], None] | None = None,
        reading: bool = False,
    ) -> Generator[tuple[int, str], None, None]:
        parent = checked_parent(self.root, self.git_tops, rel)
        directory_fd = os.dup(self.root_fd)
        prefix = Path()
        try:
            for name in parent.parts:
                prefix /= name
                try:
                    child_fd = os.open(name, DIRECTORY_FLAGS, dir_fd=directory_fd)
                except FileNotFoundError:
                    if on_create is None:
                        raise
                    with defer_interrupt():
                        self.recheck_parent(directory_fd, prefix.as_posix())
                        try:
                            self.mkdir(directory_fd, name, 0o777)
                        except FileExistsError:
                            pass
                        else:
                            on_create(prefix.as_posix(), directory_fd)
                    try:
                        child_fd = os.open(name, DIRECTORY_FLAGS, dir_fd=directory_fd)
                    except OSError as exc:
                        if exc.errno in (errno.ELOOP, errno.ENOTDIR):
                            raise outside(rel, "changed_during_apply") from exc
                        raise
                except OSError as exc:
                    if exc.errno in (errno.ELOOP, errno.ENOTDIR):
                        if reading and not stat.S_ISLNK(self.lstat(directory_fd, name).st_mode):
                            raise NotADirectoryError(name) from exc
                        raise outside(rel, "changed_during_apply") from exc
                    raise
                os.close(directory_fd)
                directory_fd = child_fd
            yield directory_fd, Path(rel).name
        finally:
            os.close(directory_fd)

    def recheck_parent(self, parent_fd: int, rel: str) -> None:
        try:
            current_root = self.root.stat(follow_symlinks=False)
            if os.path.samestat(current_root, os.fstat(self.root_fd)):
                with self.open_parent(rel) as (current_parent_fd, _):
                    if os.path.samestat(os.fstat(parent_fd), os.fstat(current_parent_fd)):
                        return
        except (OSError, SemRefactorError) as exc:
            raise outside(rel, "changed_during_apply") from exc
        raise outside(rel, "changed_during_apply")

    def is_open_file(self, parent_fd: int, leaf: str, fd: int) -> bool:
        try:
            current = self.lstat(parent_fd, leaf)
        except FileNotFoundError:
            return False
        return stat.S_ISREG(current.st_mode) and os.path.samestat(current, os.fstat(fd))

    def discard_owned_file(self, parent_fd: int, leaf: str, fd: int) -> None:
        # A previously opened directory may have moved. Clean only our own scratch inode.
        if self.is_open_file(parent_fd, leaf, fd):
            self.unlink(parent_fd, leaf)

    def open_exclusive(self, parent_fd: int, leaf: str, mode: int) -> int:
        flags = os.O_CREAT | os.O_EXCL | os.O_WRONLY | os.O_NOFOLLOW
        return os.open(leaf, flags, mode, dir_fd=parent_fd)

    def write_all(self, fd: int, content: bytes) -> None:
        remaining = memoryview(content)
        while remaining:
            written = os.write(fd, remaining)
            if written == 0:
                raise OSError(errno.EIO, "write did not make progress")
            remaining = remaining[written:]

    def fsync(self, fd: int) -> None:
        os.fsync(fd)

    def fchmod(self, fd: int, mode: int) -> None:
        os.fchmod(fd, mode)

    def replace(self, parent_fd: int, source: str, target: str) -> None:
        os.replace(source, target, src_dir_fd=parent_fd, dst_dir_fd=parent_fd)

    def rename(self, parent_fd: int, source: str, target: str) -> None:
        os.rename(source, target, src_dir_fd=parent_fd, dst_dir_fd=parent_fd)

    def unlink(self, parent_fd: int, leaf: str) -> None:
        os.unlink(leaf, dir_fd=parent_fd)

    def mkdir(self, parent_fd: int, leaf: str, mode: int) -> None:
        os.mkdir(leaf, mode, dir_fd=parent_fd)

    def rmdir(self, parent_fd: int, leaf: str) -> None:
        os.rmdir(leaf, dir_fd=parent_fd)

    def lstat(self, parent_fd: int, leaf: str) -> os.stat_result:
        return os.stat(leaf, dir_fd=parent_fd, follow_symlinks=False)

    def read_file(
        self, parent_fd: int, leaf: str, rel: str, *, max_bytes: int = -1
    ) -> tuple[bytes, int] | None:
        try:
            fd = os.open(leaf, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK, dir_fd=parent_fd)
        except OSError as exc:
            if exc.errno == errno.ELOOP:
                raise symlink_source(rel) from exc
            if exc.errno in NON_FILE_OPEN_ERRORS:
                return None
            raise
        try:
            mode = os.fstat(fd).st_mode
            if not stat.S_ISREG(mode):
                return None
            with os.fdopen(fd, "rb", closefd=False) as stream:
                return stream.read(max_bytes), stat.S_IMODE(mode)
        finally:
            os.close(fd)

    def hash_file(self, parent_fd: int, leaf: str, rel: str) -> str | None:
        file = self.read_file(parent_fd, leaf, rel)
        return None if file is None else hash_bytes(file[0])

    def read_pre_path(self, rel: str) -> PreContent | None:
        try:
            with self.open_parent(rel, reading=True) as (parent_fd, leaf):
                file = self.read_file(parent_fd, leaf, rel)
        except (FileNotFoundError, NotADirectoryError):
            return None
        return None if file is None else PreContent(*file)

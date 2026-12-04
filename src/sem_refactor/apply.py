import errno
import fcntl
import json
import os
import secrets
import stat
from collections.abc import Generator
from contextlib import ExitStack, contextmanager, suppress
from dataclasses import dataclass
from datetime import UTC, datetime
from pathlib import Path, PurePosixPath
from typing import Literal, TypedDict

from . import state
from .boundary import git_worktree_tops, outside, resolve_root
from .changeplan import ChangePlan, Move, path_conflict
from .errors import SemRefactorError
from .fileops import (
    DIRECTORY_FLAGS,
    FileOps,
    InterruptGate,
    defer_interrupt,
    hash_bytes,
    interrupt_gate,
)
from .fsrules import canonical_key, fold_name, is_case_insensitive


class ApplyResult(TypedDict):
    plan_id: str
    status: Literal["applied"]
    edited: list[str]
    moved: list[dict[str, str]]
    created: list[str]
    deleted: list[str]
    directories_created: list[str]
    directories_removed: list[str]


@dataclass(frozen=True)
class BackupFile:
    path: Path
    mode: int
    hash: str
    size: int


@dataclass(frozen=True)
class Backup:
    directory: Path
    files: dict[str, BackupFile]


@dataclass
class JournalEntry:
    kind: Literal[
        "temp_file",
        "created_file",
        "replaced",
        "unlinked",
        "renamed",
        "removed_tmp",
        "created_dir",
        "removed_dir",
    ]
    path: str
    parent_identity: tuple[int, int]
    written_hash: str | None = None
    identity: os.stat_result | None = None
    related: str | None = None
    mode: int | None = None

    @property
    def backup_source(self) -> str | None:
        if self.kind in ("replaced", "unlinked"):
            return self.path
        if self.kind == "removed_tmp":
            return self.related
        return None


def _identity(info: os.stat_result) -> tuple[int, int]:
    return info.st_dev, info.st_ino


class RollbackRefused(Exception):
    """A rollback would overwrite a change made outside the transaction."""


def _stale(path: str) -> SemRefactorError:
    return SemRefactorError(
        "PLAN_STALE", "Source file contents differ from the plan", details={"paths": [path]}
    )


def _rollback_backup_error(
    details: dict[str, object], corrupt: list[str], unrestored: list[dict[str, str]]
) -> SemRefactorError:
    return SemRefactorError(
        "BACKUP_CORRUPT",
        "Rollback stopped because a backup could not be verified",
        details={**details, "corrupt": corrupt, "unrestored": unrestored},
    )


def _backup(ops: FileOps, loaded: state.LoadedPlan, gate: InterruptGate) -> Backup:
    parent = loaded.path.parent / "backup"
    attempt: Path | None = None
    attempt_identity: tuple[int, int] | None = None
    try:
        state.make_state_directory(parent, ops.root, ops.git_tops)
        timestamp = datetime.now(UTC).strftime("%Y%m%dT%H%M%SZ")
        while True:
            candidate = parent / (timestamp + "-" + secrets.token_hex(4))
            try:
                with defer_interrupt():
                    state.make_state_directory(candidate, ops.root, ops.git_tops, exist_ok=False)
                    attempt = candidate
                    attempt_identity = state.state_directory_identity(attempt)
            except FileExistsError:
                continue
            break

        files_dir = attempt / "files"
        state.make_state_directory(files_dir, ops.root, ops.git_tops)
        files: dict[str, BackupFile] = {}
        for index, path in enumerate(loaded.plan.pre_paths):
            gate.checkpoint()
            expected_hash = loaded.plan.base_hashes[path]
            try:
                with ops.open_parent(path) as (parent_fd, leaf):
                    file = ops.read_file(parent_fd, leaf, path)
            except FileNotFoundError as exc:
                raise _stale(path) from exc
            if file is None or hash_bytes(file[0]) != expected_hash:
                raise _stale(path)
            content, mode = file
            destination = files_dir / str(index)
            _write_backup(ops, destination, content)
            files[path] = BackupFile(destination, mode, expected_hash, len(content))

        manifest = {
            "files": [
                {
                    "path": path,
                    "mode": file.mode,
                    "sha256": file.hash,
                    "size": file.size,
                    "file": file.path.relative_to(attempt).as_posix(),
                }
                for path, file in files.items()
            ]
        }
        gate.checkpoint()
        _write_backup(ops, attempt / "manifest.json", json.dumps(manifest).encode("utf-8"))
        gate.checkpoint()
        return Backup(attempt, files)
    except BaseException:
        if attempt is not None and attempt_identity is not None:
            state.remove_owned_state_directory(attempt, attempt_identity, ops.root, ops.git_tops)
        with defer_interrupt(), suppress(OSError, SemRefactorError):
            state.check_state_dir(parent, ops.root, ops.git_tops)
            parent.rmdir()
        raise


def _write_backup(ops: FileOps, path: Path, content: bytes) -> None:
    state.check_state_dir(path, ops.root, ops.git_tops)
    try:
        flags = os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW
        fd = os.open(path, flags, 0o600)
        try:
            remaining = memoryview(content)
            while remaining:
                written = os.write(fd, remaining)
                if written == 0:
                    raise OSError(errno.EIO, "write did not make progress")
                remaining = remaining[written:]
        finally:
            os.close(fd)
    except OSError as exc:
        raise state.state_unwritable(path, exc) from exc


def _read_backup(
    path: Path, expected_hash: str, expected_size: int, root: Path, git_tops: tuple[Path, ...]
) -> bytes:
    try:
        state.check_state_dir(path, root, git_tops)
        fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
        try:
            if not stat.S_ISREG(os.fstat(fd).st_mode):
                reason = "not_regular"
            else:
                buffered = bytearray()
                limit = expected_size + 1
                while len(buffered) < limit:
                    chunk = os.read(fd, min(64 * 1024, limit - len(buffered)))
                    if not chunk:
                        break
                    buffered.extend(chunk)
                if len(buffered) != expected_size:
                    reason = "size_mismatch"
                else:
                    content = bytes(buffered)
                    if hash_bytes(content) == expected_hash:
                        return content
                    reason = "hash_mismatch"
        finally:
            os.close(fd)
    except (OSError, SemRefactorError):
        reason = "unreadable"
    raise SemRefactorError(
        "BACKUP_CORRUPT",
        "Cannot read or verify the backup",
        details={"backup": str(path), "reason": reason},
    )


def _request_directory(
    root: Path, plan: ChangePlan, request_paths: tuple[str, str] | None
) -> str | None:
    if request_paths is None:
        return None
    _, destination = request_paths
    insensitive = is_case_insensitive(root)
    directory_key = PurePosixPath(canonical_key(root, destination, case_insensitive=insensitive))
    destinations = [move.destination for move in plan.moves] + [
        create.path for create in plan.creates
    ]
    for path in destinations:
        key = PurePosixPath(canonical_key(root, path, case_insensitive=insensitive))
        if directory_key in key.parents:
            return destination
    return None


class Transaction:
    def __init__(
        self,
        ops: FileOps,
        plan: ChangePlan,
        backup: Backup,
        plan_id: str,
        request_directory: str | None,
    ) -> None:
        self.ops = ops
        self.plan = plan
        self.backup = backup
        self.request_directory = request_directory
        self.request_directory_identity: os.stat_result | None = None
        self.journal: list[JournalEntry] = []
        self.result: ApplyResult = {
            "plan_id": plan_id,
            "status": "applied",
            "edited": [],
            "moved": [],
            "created": [],
            "deleted": [],
            "directories_created": [],
            "directories_removed": [],
        }

    def run(self, gate: InterruptGate) -> ApplyResult:
        gate.checkpoint()
        edits = {edit.path: edit.new_content.encode("utf-8") for edit in self.plan.edits}
        moved = {move.source for move in self.plan.moves}
        for path in sorted(edits.keys() - moved):
            gate.checkpoint()
            self.edit(path, edits[path])
            self.result["edited"].append(path)
        self.reserve_request_directory()
        for move in sorted(self.plan.moves, key=lambda item: item.source):
            gate.checkpoint()
            self.move(move, edits.get(move.source))
            self.result["moved"].append({"from": move.source, "to": move.destination})
        for create in sorted(self.plan.creates, key=lambda item: item.path):
            gate.checkpoint()
            self.verify_request_directory()
            with self.ops.open_parent(create.path, on_create=self.record_directory) as (fd, leaf):
                self.create_file(fd, leaf, create.path, create.content.encode("utf-8"), None)
            self.result["created"].append(create.path)
        for path in sorted(self.plan.deletes):
            gate.checkpoint()
            self.delete(path)
            self.result["deleted"].append(path)
        gate.checkpoint()
        self.remove_empty_directories(moved | set(self.plan.deletes))
        self.verify_request_directory()
        return self.result

    def reserve_request_directory(self) -> None:
        path = self.request_directory
        if path is None:
            return
        with (
            self.ops.open_parent(path, on_create=self.record_directory) as (parent_fd, leaf),
            defer_interrupt(),
        ):
            self.ops.recheck_parent(parent_fd, path)
            try:
                self.ops.mkdir(parent_fd, leaf, 0o777)
            except FileExistsError as exc:
                raise path_conflict(path, "request_destination_exists") from exc
            self.record_directory(path, parent_fd)
            self.request_directory_identity = self.journal[-1].identity

    def verify_request_directory(self) -> None:
        path = self.request_directory
        if path is None:
            return
        try:
            with self.ops.open_parent(path) as (parent_fd, leaf):
                current = self.ops.lstat(parent_fd, leaf)
        except FileNotFoundError as exc:
            raise path_conflict(path, "request_destination_exists") from exc
        expected = self.request_directory_identity
        if (
            expected is None
            or not stat.S_ISDIR(current.st_mode)
            or not os.path.samestat(current, expected)
        ):
            raise path_conflict(path, "request_destination_exists")

    def record_directory(self, path: str, parent_fd: int) -> None:
        entry = JournalEntry("created_dir", path, _identity(os.fstat(parent_fd)))
        self.journal.append(entry)
        entry.identity = self.ops.lstat(parent_fd, Path(path).name)
        self.result["directories_created"].append(path)

    def verify(self, fd: int, leaf: str, path: str) -> None:
        if self.ops.hash_file(fd, leaf, path) != self.plan.base_hashes[path]:
            raise _stale(path)

    def read_backup(self, path: str) -> bytes:
        backup = self.backup.files[path]
        try:
            return _read_backup(
                backup.path, backup.hash, backup.size, self.ops.root, self.ops.git_tops
            )
        except SemRefactorError as exc:
            if exc.code == "BACKUP_CORRUPT":
                exc.details["path"] = path
            raise

    def create_file(
        self, parent_fd: int, leaf: str, path: str, content: bytes, mode: int | None
    ) -> None:
        fd: int | None = None
        try:
            with defer_interrupt():
                self.verify_request_directory()
                self.ops.recheck_parent(parent_fd, path)
                try:
                    fd = self.ops.open_exclusive(parent_fd, leaf, 0o666 if mode is None else 0o600)
                except FileExistsError as exc:
                    raise path_conflict(path, "destination_exists") from exc
                entry = JournalEntry(
                    "created_file", path, _identity(os.fstat(parent_fd)), identity=os.fstat(fd)
                )
                self.journal.append(entry)
            self.finish_file(fd, content, mode)
            entry.written_hash = hash_bytes(content)
        finally:
            if fd is not None:
                os.close(fd)

    def finish_file(self, fd: int, content: bytes, mode: int | None) -> None:
        self.ops.write_all(fd, content)
        self.ops.fsync(fd)
        if mode is not None:
            self.ops.fchmod(fd, mode)

    def reserve_temporary(self, parent_fd: int, leaf: str, path: str) -> tuple[int, str]:
        while True:
            temporary = f".{leaf}.sem-refactor-{secrets.token_hex(8)}.tmp"
            self.ops.recheck_parent(parent_fd, path)
            try:
                return self.ops.open_exclusive(parent_fd, temporary, 0o600), temporary
            except FileExistsError:
                continue

    @contextmanager
    def temporary_file(
        self, parent_fd: int, leaf: str, path: str
    ) -> Generator[tuple[int, str], None, None]:
        fd: int | None = None
        try:
            with defer_interrupt():
                fd, temporary = self.reserve_temporary(parent_fd, leaf, path)
                relative = Path(path).with_name(temporary).as_posix()
                entry = JournalEntry(
                    "temp_file", relative, _identity(os.fstat(parent_fd)), identity=os.fstat(fd)
                )
                self.journal.append(entry)
            try:
                yield fd, temporary
            except (Exception, KeyboardInterrupt):
                if entry in self.journal:
                    try:
                        self.ops.recheck_parent(parent_fd, path)
                    except SemRefactorError:
                        self.ops.discard_owned_file(parent_fd, temporary, fd)
                        self.journal.remove(entry)
                raise
        finally:
            if fd is not None:
                os.close(fd)

    @contextmanager
    def source_parent(self, path: str) -> Generator[tuple[int, str], None, None]:
        with ExitStack() as stack:
            try:
                opened = stack.enter_context(self.ops.open_parent(path))
            except FileNotFoundError as exc:
                raise _stale(path) from exc
            yield opened

    def verify_temporary(
        self, parent_fd: int, leaf: str, fd: int, path: str, *, journaled: bool = True
    ) -> None:
        if not self.ops.is_open_file(parent_fd, leaf, fd):
            # The original inode is still held open, but this name is no longer ours.
            if journaled:
                self.journal.pop()
            raise outside(path, "changed_during_apply")

    def write_verified_temporary(
        self,
        parent_fd: int,
        temporary: str,
        fd: int,
        path: str,
        content: bytes,
        mode: int | None,
        *,
        written_hash: str,
        journaled: bool = True,
    ) -> os.stat_result:
        self.ops.write_all(fd, content)
        self.ops.fsync(fd)
        snapshot = os.fstat(fd)
        self.verify_temporary(parent_fd, temporary, fd, path, journaled=journaled)
        relative = Path(path).with_name(temporary).as_posix()
        try:
            file = self.ops.read_file(parent_fd, temporary, relative)
            if file is None or hash_bytes(file[0]) != written_hash:
                raise outside(path, "changed_during_apply")
        finally:
            self.verify_temporary_unchanged(
                parent_fd, temporary, fd, path, snapshot, journaled=journaled
            )
        if mode is not None:
            self.ops.fchmod(fd, mode)
        return snapshot

    def verify_temporary_unchanged(
        self,
        parent_fd: int,
        temporary: str,
        fd: int,
        path: str,
        snapshot: os.stat_result,
        *,
        journaled: bool = True,
    ) -> None:
        self.verify_temporary(parent_fd, temporary, fd, path, journaled=journaled)
        try:
            current = self.ops.lstat(parent_fd, temporary)
        except FileNotFoundError:
            current = None
        if current is None or not os.path.samestat(current, snapshot):
            if journaled:
                self.journal.pop()
            raise outside(path, "changed_during_apply")
        if (current.st_size, current.st_mtime_ns) != (snapshot.st_size, snapshot.st_mtime_ns):
            raise outside(path, "changed_during_apply")

    def edit(self, path: str, content: bytes) -> None:
        with (
            self.source_parent(path) as (parent_fd, leaf),
            self.temporary_file(parent_fd, leaf, path) as (fd, temporary),
        ):
            written_hash = hash_bytes(content)
            identity = self.write_verified_temporary(
                parent_fd,
                temporary,
                fd,
                path,
                content,
                self.backup.files[path].mode,
                written_hash=written_hash,
            )
            self.verify(parent_fd, leaf, path)
            with defer_interrupt():
                self.ops.recheck_parent(parent_fd, path)
                self.verify_temporary_unchanged(parent_fd, temporary, fd, path, identity)
                self.ops.replace(parent_fd, temporary, leaf)
                self.journal.pop()
                self.journal.append(
                    JournalEntry(
                        "replaced",
                        path,
                        _identity(os.fstat(parent_fd)),
                        written_hash=written_hash,
                        identity=identity,
                    )
                )

    def move(self, move: Move, content: bytes | None) -> None:
        if content is None:
            content = self.read_backup(move.source)
        mode = self.backup.files[move.source].mode
        if is_case_insensitive(self.ops.root) and fold_name(
            move.source, case_insensitive=True
        ) == fold_name(move.destination, case_insensitive=True):
            self.move_case_only(move, content, mode)
            return
        self.verify_request_directory()
        with (
            self.ops.open_parent(move.destination, on_create=self.record_directory) as (
                target,
                leaf,
            ),
            self.source_parent(move.source) as (source, source_leaf),
        ):
            self.verify(source, source_leaf, move.source)
            self.create_file(target, leaf, move.destination, content, mode)
        self.delete(move.source)

    def move_case_only(self, move: Move, content: bytes, mode: int) -> None:
        with self.source_parent(move.source) as (parent_fd, source):
            with self.temporary_file(parent_fd, source, move.source) as (fd, temporary):
                temporary_path = Path(move.source).with_name(temporary).as_posix()
                self.verify(parent_fd, source, move.source)
                with defer_interrupt():
                    self.ops.recheck_parent(parent_fd, move.source)
                    self.verify_temporary(parent_fd, temporary, fd, move.source)
                    self.ops.rename(parent_fd, source, temporary)
                    self.journal.pop()
                    self.journal.append(
                        JournalEntry(
                            "renamed",
                            move.source,
                            _identity(os.fstat(parent_fd)),
                            related=temporary_path,
                        )
                    )
            self.create_file(
                parent_fd, Path(move.destination).name, move.destination, content, mode
            )
            if (
                self.ops.hash_file(parent_fd, temporary, temporary_path)
                != self.plan.base_hashes[move.source]
            ):
                raise _stale(move.source)
            with defer_interrupt():
                self.ops.recheck_parent(parent_fd, temporary_path)
                self.ops.unlink(parent_fd, temporary)
                self.journal.append(
                    JournalEntry(
                        "removed_tmp",
                        temporary_path,
                        _identity(os.fstat(parent_fd)),
                        related=move.source,
                    )
                )

    def delete(self, path: str) -> None:
        with self.source_parent(path) as (parent_fd, leaf):
            self.verify(parent_fd, leaf, path)
            with defer_interrupt():
                self.ops.recheck_parent(parent_fd, path)
                self.ops.unlink(parent_fd, leaf)
                self.journal.append(JournalEntry("unlinked", path, _identity(os.fstat(parent_fd))))

    def remove_empty_directories(self, paths: set[str]) -> None:
        parents = {parent for path in paths for parent in Path(path).parents if parent != Path(".")}
        for parent in sorted(parents, key=lambda item: (-len(item.parts), item.as_posix())):
            path = parent.as_posix()
            try:
                with self.ops.open_parent(path) as (parent_fd, leaf):
                    identity = self.ops.lstat(parent_fd, leaf)
                    if not stat.S_ISDIR(identity.st_mode):
                        continue
                    with defer_interrupt():
                        self.ops.recheck_parent(parent_fd, path)
                        self.ops.rmdir(parent_fd, leaf)
                        self.journal.append(
                            JournalEntry(
                                "removed_dir",
                                path,
                                _identity(os.fstat(parent_fd)),
                                identity=identity,
                                mode=stat.S_IMODE(identity.st_mode),
                            )
                        )
            except OSError as exc:
                if exc.errno in (errno.ENOENT, errno.ENOTEMPTY, errno.EEXIST):
                    continue
                raise
            self.result["directories_removed"].append(path)

    def restore_exclusive(self, parent_fd: int, leaf: str, path: str, source: str) -> None:
        content = self.read_backup(source)
        self.ops.recheck_parent(parent_fd, path)
        fd = self.ops.open_exclusive(parent_fd, leaf, 0o600)
        try:
            self.finish_file(fd, content, self.backup.files[source].mode)
        except (Exception, KeyboardInterrupt):
            self.ops.discard_owned_file(parent_fd, leaf, fd)
            raise
        finally:
            os.close(fd)

    def require_written_hash(self, parent_fd: int, leaf: str, path: str, expected: str) -> None:
        try:
            current = self.ops.hash_file(parent_fd, leaf, path)
        except SemRefactorError as exc:
            if exc.code == "PATH_IS_SYMLINK":
                raise RollbackRefused("modified_after_write") from exc
            raise
        if current != expected:
            raise RollbackRefused("modified_after_write")

    def require_identity(self, parent_fd: int, leaf: str, original: os.stat_result) -> None:
        try:
            current = self.ops.lstat(parent_fd, leaf)
        except FileNotFoundError as exc:
            raise RollbackRefused("modified_after_write") from exc
        if not os.path.samestat(current, original):
            raise RollbackRefused("modified_after_write")

    def require_written_file(self, parent_fd: int, leaf: str, entry: JournalEntry) -> None:
        assert entry.identity is not None
        self.require_identity(parent_fd, leaf, entry.identity)
        if entry.written_hash is not None:
            self.require_written_hash(parent_fd, leaf, entry.path, entry.written_hash)
            self.require_identity(parent_fd, leaf, entry.identity)

    def restore_replaced(self, parent_fd: int, leaf: str, entry: JournalEntry) -> None:
        self.require_written_file(parent_fd, leaf, entry)
        backup = self.backup.files[entry.path]
        content = self.read_backup(entry.path)
        fd, temporary = self.reserve_temporary(parent_fd, leaf, entry.path)
        try:
            snapshot = self.write_verified_temporary(
                parent_fd,
                temporary,
                fd,
                entry.path,
                content,
                backup.mode,
                written_hash=backup.hash,
                journaled=False,
            )
            self.require_written_file(parent_fd, leaf, entry)
            self.ops.recheck_parent(parent_fd, entry.path)
            self.verify_temporary_unchanged(
                parent_fd, temporary, fd, entry.path, snapshot, journaled=False
            )
            self.ops.replace(parent_fd, temporary, leaf)
        except (Exception, KeyboardInterrupt):
            self.ops.discard_owned_file(parent_fd, temporary, fd)
            raise
        finally:
            os.close(fd)

    def undo_entry(
        self, entry: JournalEntry, recreated_directories: dict[tuple[int, int], tuple[int, int]]
    ) -> None:
        with self.ops.open_parent(entry.path) as (parent_fd, leaf):
            expected = recreated_directories.get(entry.parent_identity, entry.parent_identity)
            if _identity(os.fstat(parent_fd)) != expected:
                raise RollbackRefused("parent_changed")
            match entry.kind:
                case "temp_file":
                    assert entry.identity is not None
                    self.ops.recheck_parent(parent_fd, entry.path)
                    with suppress(FileNotFoundError):
                        current = self.ops.lstat(parent_fd, leaf)
                        if not os.path.samestat(current, entry.identity):
                            raise RollbackRefused("modified_after_write")
                        self.ops.unlink(parent_fd, leaf)
                case "created_file":
                    self.require_written_file(parent_fd, leaf, entry)
                    self.ops.recheck_parent(parent_fd, entry.path)
                    self.ops.unlink(parent_fd, leaf)
                case "replaced":
                    self.restore_replaced(parent_fd, leaf, entry)
                case "unlinked":
                    self.restore_exclusive(parent_fd, leaf, entry.path, entry.path)
                case "renamed":
                    assert entry.related is not None
                    try:
                        self.ops.lstat(parent_fd, leaf)
                    except FileNotFoundError:
                        pass
                    else:
                        raise RollbackRefused("destination_exists")
                    temporary = Path(entry.related).name
                    self.require_written_hash(
                        parent_fd, temporary, entry.related, self.plan.base_hashes[entry.path]
                    )
                    self.ops.recheck_parent(parent_fd, entry.path)
                    self.ops.rename(parent_fd, temporary, leaf)
                case "removed_tmp":
                    assert entry.related is not None
                    self.restore_exclusive(parent_fd, leaf, entry.path, entry.related)
                case "created_dir":
                    if entry.identity is not None:
                        self.require_identity(parent_fd, leaf, entry.identity)
                    self.ops.recheck_parent(parent_fd, entry.path)
                    self.ops.rmdir(parent_fd, leaf)
                case "removed_dir":
                    assert entry.mode is not None
                    assert entry.identity is not None
                    self.ops.recheck_parent(parent_fd, entry.path)
                    self.ops.mkdir(parent_fd, leaf, entry.mode)
                    fd = os.open(leaf, DIRECTORY_FLAGS, dir_fd=parent_fd)
                    try:
                        recreated_directories[_identity(entry.identity)] = _identity(os.fstat(fd))
                        self.ops.fchmod(fd, entry.mode)
                    finally:
                        os.close(fd)

    def rollback(self, exc: BaseException) -> SemRefactorError:
        details: dict[str, object] = {
            "cause": {
                "code": exc.code if isinstance(exc, SemRefactorError) else type(exc).__name__,
                "message": str(exc),
            },
            "backup_dir": str(self.backup.directory),
        }
        sources = dict.fromkeys(
            source for entry in self.journal if (source := entry.backup_source) is not None
        )
        corrupt: dict[str, None] = {}
        for source in sources:
            try:
                self.read_backup(source)
            except (SemRefactorError, OSError):
                corrupt[source] = None
        if corrupt:
            unrestored = [
                {
                    "path": entry.path,
                    "reason": "backup_corrupt"
                    if entry.backup_source in corrupt
                    else "rollback_stopped",
                }
                for entry in reversed(self.journal)
            ]
            return _rollback_backup_error(details, list(corrupt), unrestored)

        unrestored: list[dict[str, str]] = []
        recreated_directories: dict[tuple[int, int], tuple[int, int]] = {}
        entries = reversed(self.journal)
        for entry in entries:
            try:
                self.undo_entry(entry, recreated_directories)
            except (Exception, KeyboardInterrupt) as failure:
                if isinstance(failure, SemRefactorError) and failure.code == "BACKUP_CORRUPT":
                    source = entry.backup_source
                    assert source is not None
                    unrestored.append({"path": entry.path, "reason": "backup_corrupt"})
                    unrestored.extend(
                        {"path": pending.path, "reason": "rollback_stopped"} for pending in entries
                    )
                    return _rollback_backup_error(details, [source], unrestored)
                if isinstance(failure, RollbackRefused):
                    reason = str(failure)
                elif isinstance(failure, SemRefactorError):
                    reason = str(failure.details.get("reason", failure.code))
                else:
                    reason = type(failure).__name__
                unrestored.append({"path": entry.path, "reason": reason})

        if unrestored:
            details["unrestored"] = unrestored
            return SemRefactorError(
                "APPLY_FAILED_PARTIAL", "Some paths could not be restored", details=details
            )
        if isinstance(exc, SemRefactorError) and exc.code in {
            "PLAN_STALE",
            "PLAN_CONFLICT",
            "PATH_OUTSIDE_ROOT",
            "PATH_IS_SYMLINK",
        }:
            return exc
        return SemRefactorError(
            "APPLY_FAILED_ROLLED_BACK", "Apply failed and changes were restored", details=details
        )


def apply_plan(
    root: str | os.PathLike[str],
    plan_id: str,
    *,
    file_ops: type[FileOps] = FileOps,
) -> ApplyResult:
    root_real = resolve_root(root)
    git_tops = git_worktree_tops(root_real)
    state_dir = state.resolve_state_dir()
    state.make_state_directory(state_dir, root_real, git_tops)
    root_fd = os.open(root_real, DIRECTORY_FLAGS)
    try:
        try:
            fcntl.flock(root_fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except OSError as exc:
            raise SemRefactorError(
                "APPLY_LOCKED",
                "Cannot acquire the apply lock",
                details={"root": str(root_real), "errno": exc.errno},
            ) from exc
        loaded = state.load_plan(state_dir, plan_id, root=root_real, git_tops=git_tops)
        if loaded.status == "applied":
            raise SemRefactorError("PLAN_ALREADY_APPLIED", "Plan has already been applied")
        if loaded.root != root_real:
            raise SemRefactorError(
                "INVALID_ARGUMENT",
                "The plan belongs to a different root",
                details={"plan_root": str(loaded.root), "root": str(root_real)},
            )
        state.validate_plan(
            root_real,
            git_tops,
            loaded.plan,
            loaded.request_paths,
            stale_code="PLAN_STALE",
            root_fd=root_fd,
        )
        ops = file_ops(root_real, git_tops, root_fd)
        with interrupt_gate() as gate:
            backup = _backup(ops, loaded, gate)
            request_directory = _request_directory(root_real, loaded.plan, loaded.request_paths)
            transaction = Transaction(ops, loaded.plan, backup, plan_id, request_directory)
            applied = False
            try:
                result = transaction.run(gate)
                gate.checkpoint()
                with defer_interrupt():
                    state.mark_applied(loaded, root=root_real, git_tops=git_tops)
                    applied = True
            except (Exception, KeyboardInterrupt) as exc:
                if applied:
                    return transaction.result
                error = transaction.rollback(exc)
                if error is exc:
                    raise
                raise error from exc
            return result
    finally:
        os.close(root_fd)

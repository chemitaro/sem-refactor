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
from pathlib import Path
from typing import Literal, TypedDict

from . import state
from .boundary import git_worktree_tops, resolve_root
from .changeplan import ChangePlan, Move, path_conflict
from .errors import SemRefactorError
from .fileops import DIRECTORY_FLAGS, FileOps, defer_interrupt, hash_bytes
from .fsrules import fold_name, is_case_insensitive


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
    written_hash: str | None = None
    related: str | None = None
    mode: int | None = None


class RollbackRefused(Exception):
    """A rollback would overwrite a change made outside the transaction."""


def _stale(path: str) -> SemRefactorError:
    return SemRefactorError(
        "PLAN_STALE", "Source file contents differ from the plan", details={"paths": [path]}
    )


def _backup(ops: FileOps, loaded: state.LoadedPlan) -> Backup:
    parent = loaded.path.parent / "backup"
    state.make_state_directory(parent, ops.root, ops.git_tops)
    timestamp = datetime.now(UTC).strftime("%Y%m%dT%H%M%SZ")
    while True:
        attempt = parent / (timestamp + "-" + secrets.token_hex(4))
        try:
            state.make_state_directory(attempt, ops.root, ops.git_tops, exist_ok=False)
        except FileExistsError:
            continue
        break

    files_dir = attempt / "files"
    state.make_state_directory(files_dir, ops.root, ops.git_tops)
    files: dict[str, BackupFile] = {}
    for path in loaded.plan.pre_paths:
        try:
            with ops.open_parent(path) as (parent_fd, leaf):
                file = ops.read_file(parent_fd, leaf, path)
        except FileNotFoundError as exc:
            raise _stale(path) from exc
        if file is None or hash_bytes(file[0]) != loaded.plan.base_hashes[path]:
            raise _stale(path)
        content, mode = file
        destination = files_dir / path
        state.make_state_directory(destination.parent, ops.root, ops.git_tops)
        _write_backup(ops, destination, content)
        files[path] = BackupFile(destination, mode)

    manifest = {"files": [{"path": path, "mode": file.mode} for path, file in files.items()]}
    _write_backup(ops, attempt / "manifest.json", json.dumps(manifest).encode("utf-8"))
    return Backup(attempt, files)


def _write_backup(ops: FileOps, path: Path, content: bytes) -> None:
    state.check_state_dir(path, ops.root, ops.git_tops)
    try:
        with path.open("xb") as stream:
            stream.write(content)
    except OSError as exc:
        raise state.state_unwritable(path, exc) from exc


class Transaction:
    def __init__(self, ops: FileOps, plan: ChangePlan, backup: Backup, plan_id: str) -> None:
        self.ops = ops
        self.plan = plan
        self.backup = backup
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

    def run(self) -> ApplyResult:
        edits = {edit.path: edit.new_content.encode("utf-8") for edit in self.plan.edits}
        moved = {move.source for move in self.plan.moves}
        for path in sorted(edits.keys() - moved):
            self.edit(path, edits[path])
            self.result["edited"].append(path)
        for move in sorted(self.plan.moves, key=lambda item: item.source):
            self.move(move, edits.get(move.source))
            self.result["moved"].append({"from": move.source, "to": move.destination})
        for create in sorted(self.plan.creates, key=lambda item: item.path):
            with self.ops.open_parent(create.path, on_create=self.record_directory) as (fd, leaf):
                self.create_file(fd, leaf, create.path, create.content.encode("utf-8"), None)
            self.result["created"].append(create.path)
        for path in sorted(self.plan.deletes):
            self.delete(path)
            self.result["deleted"].append(path)
        self.remove_empty_directories(moved | set(self.plan.deletes))
        return self.result

    def record_directory(self, path: str) -> None:
        self.journal.append(JournalEntry("created_dir", path))
        self.result["directories_created"].append(path)

    def verify(self, fd: int, leaf: str, path: str) -> None:
        if self.ops.hash_file(fd, leaf, path) != self.plan.base_hashes[path]:
            raise _stale(path)

    def read_backup(self, path: str) -> bytes:
        backup = self.backup.files[path].path
        state.check_state_dir(backup, self.ops.root, self.ops.git_tops)
        return backup.read_bytes()

    def create_file(
        self, parent_fd: int, leaf: str, path: str, content: bytes, mode: int | None
    ) -> None:
        fd: int | None = None
        try:
            with defer_interrupt():
                try:
                    fd = self.ops.open_exclusive(parent_fd, leaf, 0o666 if mode is None else 0o600)
                except FileExistsError as exc:
                    raise path_conflict(path, "destination_exists") from exc
                entry = JournalEntry("created_file", path)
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

    def reserve_temporary(self, parent_fd: int, leaf: str) -> tuple[int, str]:
        while True:
            temporary = f".{leaf}.sem-refactor-{secrets.token_hex(8)}.tmp"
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
                fd, temporary = self.reserve_temporary(parent_fd, leaf)
                relative = Path(path).with_name(temporary).as_posix()
                self.journal.append(JournalEntry("temp_file", relative))
            yield fd, temporary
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

    def edit(self, path: str, content: bytes) -> None:
        with self.source_parent(path) as (parent_fd, leaf):
            with self.temporary_file(parent_fd, leaf, path) as (fd, temporary):
                self.finish_file(fd, content, self.backup.files[path].mode)
            written_hash = hash_bytes(content)
            self.verify(parent_fd, leaf, path)
            with defer_interrupt():
                self.ops.replace(parent_fd, temporary, leaf)
                self.journal.pop()
                self.journal.append(JournalEntry("replaced", path, written_hash=written_hash))

    def move(self, move: Move, content: bytes | None) -> None:
        if content is None:
            content = self.read_backup(move.source)
        mode = self.backup.files[move.source].mode
        if is_case_insensitive(self.ops.root) and fold_name(
            move.source, case_insensitive=True
        ) == fold_name(move.destination, case_insensitive=True):
            self.move_case_only(move, content, mode)
            return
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
            with self.temporary_file(parent_fd, source, move.source) as (_, temporary):
                temporary_path = Path(move.source).with_name(temporary).as_posix()
            self.verify(parent_fd, source, move.source)
            with defer_interrupt():
                self.ops.rename(parent_fd, source, temporary)
                self.journal.pop()
                self.journal.append(JournalEntry("renamed", move.source, related=temporary_path))
            self.create_file(
                parent_fd, Path(move.destination).name, move.destination, content, mode
            )
            if (
                self.ops.hash_file(parent_fd, temporary, temporary_path)
                != self.plan.base_hashes[move.source]
            ):
                raise _stale(move.source)
            with defer_interrupt():
                self.ops.unlink(parent_fd, temporary)
                self.journal.append(
                    JournalEntry("removed_tmp", temporary_path, related=move.source)
                )

    def delete(self, path: str) -> None:
        with self.source_parent(path) as (parent_fd, leaf):
            self.verify(parent_fd, leaf, path)
            with defer_interrupt():
                self.ops.unlink(parent_fd, leaf)
                self.journal.append(JournalEntry("unlinked", path))

    def remove_empty_directories(self, paths: set[str]) -> None:
        parents = {parent for path in paths for parent in Path(path).parents if parent != Path(".")}
        for parent in sorted(parents, key=lambda item: (-len(item.parts), item.as_posix())):
            path = parent.as_posix()
            try:
                with self.ops.open_parent(path) as (parent_fd, leaf):
                    mode = self.ops.lstat(parent_fd, leaf).st_mode
                    if not stat.S_ISDIR(mode):
                        continue
                    with defer_interrupt():
                        self.ops.rmdir(parent_fd, leaf)
                        self.journal.append(
                            JournalEntry("removed_dir", path, mode=stat.S_IMODE(mode))
                        )
            except OSError as exc:
                if exc.errno in (errno.ENOENT, errno.ENOTEMPTY, errno.EEXIST):
                    continue
                raise
            self.result["directories_removed"].append(path)

    def restore_exclusive(self, parent_fd: int, leaf: str, source: str) -> None:
        content = self.read_backup(source)
        fd = self.ops.open_exclusive(parent_fd, leaf, 0o600)
        try:
            self.finish_file(fd, content, self.backup.files[source].mode)
        except (Exception, KeyboardInterrupt):
            with suppress(FileNotFoundError):
                self.ops.unlink(parent_fd, leaf)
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

    def restore_replaced(self, parent_fd: int, leaf: str, path: str, written_hash: str) -> None:
        self.require_written_hash(parent_fd, leaf, path, written_hash)
        content = self.read_backup(path)
        fd, temporary = self.reserve_temporary(parent_fd, leaf)
        try:
            self.finish_file(fd, content, self.backup.files[path].mode)
            self.require_written_hash(parent_fd, leaf, path, written_hash)
            self.ops.replace(parent_fd, temporary, leaf)
        except (Exception, KeyboardInterrupt):
            with suppress(FileNotFoundError):
                self.ops.unlink(parent_fd, temporary)
            raise
        finally:
            os.close(fd)

    def undo_entry(self, entry: JournalEntry) -> None:
        with self.ops.open_parent(entry.path) as (parent_fd, leaf):
            match entry.kind:
                case "temp_file":
                    with suppress(FileNotFoundError):
                        self.ops.unlink(parent_fd, leaf)
                case "created_file":
                    if entry.written_hash is not None:
                        self.require_written_hash(parent_fd, leaf, entry.path, entry.written_hash)
                    self.ops.unlink(parent_fd, leaf)
                case "replaced":
                    assert entry.written_hash is not None
                    self.restore_replaced(parent_fd, leaf, entry.path, entry.written_hash)
                case "unlinked":
                    self.restore_exclusive(parent_fd, leaf, entry.path)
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
                    self.ops.rename(parent_fd, temporary, leaf)
                case "removed_tmp":
                    assert entry.related is not None
                    self.restore_exclusive(parent_fd, leaf, entry.related)
                case "created_dir":
                    self.ops.rmdir(parent_fd, leaf)
                case "removed_dir":
                    assert entry.mode is not None
                    self.ops.mkdir(parent_fd, leaf, entry.mode)
                    fd = os.open(leaf, DIRECTORY_FLAGS, dir_fd=parent_fd)
                    try:
                        self.ops.fchmod(fd, entry.mode)
                    finally:
                        os.close(fd)

    def rollback(self, exc: BaseException) -> SemRefactorError:
        unrestored: list[dict[str, str]] = []
        for entry in reversed(self.journal):
            try:
                self.undo_entry(entry)
            except (Exception, KeyboardInterrupt) as failure:
                if isinstance(failure, RollbackRefused):
                    reason = str(failure)
                elif isinstance(failure, SemRefactorError):
                    reason = str(failure.details.get("reason", failure.code))
                else:
                    reason = type(failure).__name__
                unrestored.append({"path": entry.path, "reason": reason})

        details: dict[str, object] = {
            "cause": {
                "code": exc.code if isinstance(exc, SemRefactorError) else type(exc).__name__,
                "message": str(exc),
            },
            "backup_dir": str(self.backup.directory),
        }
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
            root_real, git_tops, loaded.plan, loaded.request_paths, stale_code="PLAN_STALE"
        )
        ops = file_ops(root_real, git_tops, root_fd)
        backup = _backup(ops, loaded)
        transaction = Transaction(ops, loaded.plan, backup, plan_id)
        applied = False
        try:
            result = transaction.run()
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

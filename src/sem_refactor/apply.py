import errno
import json
import os
import secrets
import stat
from dataclasses import dataclass
from datetime import UTC, datetime
from pathlib import Path
from typing import Literal, TypedDict

from . import state
from .boundary import git_worktree_tops, resolve_root
from .changeplan import ChangePlan, Move, path_conflict
from .errors import SemRefactorError
from .fileops import DIRECTORY_FLAGS, FileOps, hash_bytes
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
        try:
            fd = self.ops.open_exclusive(parent_fd, leaf, 0o666 if mode is None else 0o600)
        except FileExistsError as exc:
            raise path_conflict(path, "destination_exists") from exc
        entry = JournalEntry("created_file", path)
        self.journal.append(entry)
        self.finish_file(fd, content, mode)
        entry.written_hash = hash_bytes(content)

    def finish_file(self, fd: int, content: bytes, mode: int | None) -> None:
        try:
            self.ops.write_all(fd, content)
            self.ops.fsync(fd)
            if mode is not None:
                self.ops.fchmod(fd, mode)
        finally:
            os.close(fd)

    def temporary_file(self, parent_fd: int, leaf: str, path: str) -> tuple[int, str]:
        while True:
            temporary = f".{leaf}.sem-refactor-{secrets.token_hex(8)}.tmp"
            try:
                fd = self.ops.open_exclusive(parent_fd, temporary, 0o600)
            except FileExistsError:
                continue
            self.journal.append(
                JournalEntry("temp_file", Path(path).with_name(temporary).as_posix())
            )
            return fd, temporary

    def edit(self, path: str, content: bytes) -> None:
        with self.ops.open_parent(path) as (parent_fd, leaf):
            fd, temporary = self.temporary_file(parent_fd, leaf, path)
            self.finish_file(fd, content, self.backup.files[path].mode)
            self.verify(parent_fd, leaf, path)
            self.ops.replace(parent_fd, temporary, leaf)
            self.journal.append(JournalEntry("replaced", path, written_hash=hash_bytes(content)))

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
            self.ops.open_parent(move.source) as (source, source_leaf),
        ):
            self.verify(source, source_leaf, move.source)
            self.create_file(target, leaf, move.destination, content, mode)
        self.delete(move.source)

    def move_case_only(self, move: Move, content: bytes, mode: int) -> None:
        with self.ops.open_parent(move.source) as (parent_fd, source):
            temporary_fd, temporary = self.temporary_file(parent_fd, source, move.source)
            os.close(temporary_fd)
            temporary_path = Path(move.source).with_name(temporary).as_posix()
            self.verify(parent_fd, source, move.source)
            self.ops.rename(parent_fd, source, temporary)
            self.journal.append(JournalEntry("renamed", move.source, related=temporary_path))
            self.create_file(
                parent_fd, Path(move.destination).name, move.destination, content, mode
            )
            if (
                self.ops.hash_file(parent_fd, temporary, temporary_path)
                != self.plan.base_hashes[move.source]
            ):
                raise _stale(move.source)
            self.ops.unlink(parent_fd, temporary)
            self.journal.append(JournalEntry("removed_tmp", temporary_path, related=move.source))

    def delete(self, path: str) -> None:
        with self.ops.open_parent(path) as (parent_fd, leaf):
            self.verify(parent_fd, leaf, path)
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
                    self.ops.rmdir(parent_fd, leaf)
            except OSError as exc:
                if exc.errno in (errno.ENOENT, errno.ENOTEMPTY, errno.EEXIST):
                    continue
                raise
            self.journal.append(JournalEntry("removed_dir", path, mode=stat.S_IMODE(mode)))
            self.result["directories_removed"].append(path)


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
        result = Transaction(ops, loaded.plan, backup, plan_id).run()
        state.mark_applied(loaded, root=root_real, git_tops=git_tops)
        return result
    finally:
        os.close(root_fd)

import errno
import fcntl
import hashlib
import json
import os
import signal
import socket
import stat
import subprocess
import sys
import tempfile
from collections.abc import Callable
from pathlib import Path
from typing import cast

import pytest

from sem_refactor import apply, cli, fileops, state
from sem_refactor.errors import SemRefactorError
from sem_refactor.fileops import FileOps
from sem_refactor.state import SavedPlan, save_plan


def save(root: Path, **changes: object) -> SavedPlan:
    return save_plan(
        root=root,
        language="python",
        operation="rename-symbol",
        request={"operation": "rename-symbol", "args": {}},
        plan={
            "edits": [],
            "moves": [],
            "creates": [],
            "deletes": [],
            "base_hashes": {},
            "warnings": [],
            "conflicts": [],
            **changes,
        },
    )


def base_hashes(root: Path, *paths: str) -> dict[str, str]:
    return {
        path: "sha256:" + hashlib.sha256((root / path).read_bytes()).hexdigest() for path in paths
    }


def write(root: Path, path: str, data: bytes) -> Path:
    file = root / path
    file.parent.mkdir(parents=True, exist_ok=True)
    file.write_bytes(data)
    return file


def invoke(root: Path, plan_id: str) -> tuple[int, dict[str, object]]:
    result = subprocess.run(
        ["sem-refactor", "apply", "--root", str(root), "--plan", plan_id, "--json"],
        capture_output=True,
        text=True,
        umask=0o077,
    )
    assert result.stderr == ""
    assert len(result.stdout.splitlines()) == 1
    data = cast(dict[str, object], json.loads(result.stdout))
    assert set(data) == {"schema", "command", "ok", "result", "error"}
    assert data["schema"] == "sem-refactor.cli/v1"
    assert data["command"] == "apply"
    return result.returncode, data


def error_code(envelope: dict[str, object]) -> str:
    assert envelope["ok"] is False
    assert envelope["result"] is None
    return cast(str, cast(dict[str, object], envelope["error"])["code"])


def test_applies_complete_plan_through_cli(tmp_path: Path) -> None:
    root = tmp_path / "root"
    root.mkdir()

    def git(*args: str) -> bytes:
        return subprocess.run(
            ["git", "-C", str(root), *args], capture_output=True, check=True
        ).stdout

    git("init")
    write(root, "edit.py", b"old\r\n").chmod(0o751)
    write(root, "vacated/deep/plain.py", "元\r\n".encode()).chmod(0o751)
    write(root, "kept/change.py", b"move and edit")
    write(root, "kept/other.py", b"keep")
    write(root, "trash/remove.py", b"delete")
    git("add", "--", ".")
    index = git("ls-files", "--stage")

    saved = save(
        root,
        edits=[
            {"path": "kept/change.py", "new_content": "移\r\n"},
            {"path": "edit.py", "new_content": "新\r\n"},
        ],
        moves=[
            {"from": "vacated/deep/plain.py", "to": "new/plain.py"},
            {"from": "kept/change.py", "to": "new/edited.py"},
        ],
        creates=[{"path": "fresh/sub/init.py", "content": "作\r\n"}],
        deletes=[{"path": "trash/remove.py"}],
        base_hashes=base_hashes(
            root, "edit.py", "vacated/deep/plain.py", "kept/change.py", "trash/remove.py"
        ),
    )
    status, data = invoke(root, saved.plan_id)
    assert status == 0
    assert data["ok"] is True
    assert data["error"] is None
    assert data["result"] == {
        "plan_id": saved.plan_id,
        "status": "applied",
        "edited": ["edit.py"],
        "moved": [
            {"from": "kept/change.py", "to": "new/edited.py"},
            {"from": "vacated/deep/plain.py", "to": "new/plain.py"},
        ],
        "created": ["fresh/sub/init.py"],
        "deleted": ["trash/remove.py"],
        "directories_created": ["new", "fresh", "fresh/sub"],
        "directories_removed": ["vacated/deep", "trash", "vacated"],
    }
    files = {
        p.relative_to(root).as_posix(): p.read_bytes()
        for p in root.rglob("*")
        if ".git" not in p.relative_to(root).parts and p.is_file()
    }
    assert files == {
        "edit.py": "新\r\n".encode(),
        "new/plain.py": "元\r\n".encode(),
        "new/edited.py": "移\r\n".encode(),
        "kept/other.py": b"keep",
        "fresh/sub/init.py": "作\r\n".encode(),
    }
    assert sorted(p.name for p in root.iterdir()) == [".git", "edit.py", "fresh", "kept", "new"]
    assert stat.S_IMODE((root / "edit.py").stat().st_mode) == 0o751
    assert stat.S_IMODE((root / "new/plain.py").stat().st_mode) == 0o751
    assert git("ls-files", "--stage") == index
    assert json.loads(saved.path.read_text(encoding="utf-8"))["status"] == "applied"


@pytest.mark.parametrize("with_edit", [False, True])
def test_case_only_rename(tmp_path: Path, with_edit: bool) -> None:
    root = tmp_path / "root"
    root.mkdir()
    write(root, "old.py", b"original\r\n").chmod(0o751)
    if not (root / "OLD.py").is_file():
        pytest.skip("Filesystem distinguishes case")
    expected = "更新\r\n".encode() if with_edit else b"original\r\n"
    saved = save(
        root,
        edits=[{"path": "old.py", "new_content": "更新\r\n"}] if with_edit else [],
        moves=[{"from": "old.py", "to": "Old.py"}],
        base_hashes=base_hashes(root, "old.py"),
    )
    status, data = invoke(root, saved.plan_id)
    assert status == 0
    assert data["ok"] is True
    assert [path.name for path in root.iterdir()] == ["Old.py"]
    assert (root / "Old.py").read_bytes() == expected
    assert stat.S_IMODE((root / "Old.py").stat().st_mode) == 0o751


def test_apply_rejects_applied_missing_invalid_and_wrong_root(tmp_path: Path) -> None:
    root = tmp_path / "root"
    root.mkdir()
    other = tmp_path / "other"
    other.mkdir()
    saved = save(root, creates=[{"path": "new.py", "content": ""}])
    assert invoke(root, saved.plan_id)[0] == 0
    fresh = save(root)
    cases = [
        (root, saved.plan_id, 3, "PLAN_ALREADY_APPLIED"),
        (root, "20261204T000000Z-01234567", 2, "PLAN_NOT_FOUND"),
        (root, "../not-a-plan", 2, "INVALID_ARGUMENT"),
        (other, fresh.plan_id, 2, "INVALID_ARGUMENT"),
    ]
    for supplied_root, plan_id, status, code in cases:
        actual_status, envelope = invoke(supplied_root, plan_id)
        assert actual_status == status
        assert error_code(envelope) == code
    assert list(other.iterdir()) == []
    assert [(p.name, p.read_bytes()) for p in root.iterdir()] == [("new.py", b"")]


def invoke_main(
    root: Path, plan_id: str, capsys: pytest.CaptureFixture[str]
) -> tuple[int, dict[str, object]]:
    status = cli.main(["apply", "--root", str(root), "--plan", plan_id])
    stdout, stderr = capsys.readouterr()
    assert stderr == ""
    assert len(stdout.splitlines()) == 1
    return status, cast(dict[str, object], json.loads(stdout))


def tree(root: Path) -> dict[str, bytes | str | None]:
    result: dict[str, bytes | str | None] = {}
    for path in root.rglob("*"):
        relative = path.relative_to(root).as_posix()
        if path.is_symlink():
            result[relative] = str(path.readlink())
        elif path.is_file():
            result[relative] = path.read_bytes()
        elif path.is_dir():
            result[relative] = None
    return result


@pytest.mark.parametrize("exception", [OSError("simulated write error"), KeyboardInterrupt()])
def test_write_failure_rolls_back_prior_edit_and_partial_create(
    tmp_path: Path,
    capsys: pytest.CaptureFixture[str],
    monkeypatch: pytest.MonkeyPatch,
    exception: BaseException,
) -> None:
    root = tmp_path / "root"
    root.mkdir()
    write(root, "edit.py", b"old").chmod(0o751)
    original = tree(root)
    saved = save(
        root,
        edits=[{"path": "edit.py", "new_content": "new"}],
        creates=[{"path": "dir/new.py", "content": "new"}],
        base_hashes=base_hashes(root, "edit.py"),
    )
    write_all = FileOps.write_all
    calls = 0

    def fail_second_write(self: FileOps, fd: int, data: bytes) -> None:
        nonlocal calls
        calls += 1
        if calls == 2:
            write_all(self, fd, data[:1])
            raise exception
        write_all(self, fd, data)

    monkeypatch.setattr(FileOps, "write_all", fail_second_write)
    status, envelope = invoke_main(root, saved.plan_id, capsys)
    assert status == 5
    assert error_code(envelope) == "APPLY_FAILED_ROLLED_BACK"
    assert tree(root) == original
    assert stat.S_IMODE((root / "edit.py").stat().st_mode) == 0o751
    assert json.loads(saved.path.read_text(encoding="utf-8"))["status"] == "ready"


def test_root_lock_is_shared_across_state_directories(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    root = tmp_path / "root"
    root.mkdir()
    default_state = os.environ["SEM_REFACTOR_STATE_DIR"]
    first = save(root, creates=[{"path": "first.py", "content": "1"}])
    alternate_state = str(tmp_path / "other-state")
    monkeypatch.setenv("SEM_REFACTOR_STATE_DIR", alternate_state)
    second = save(root, creates=[{"path": "second.py", "content": "2"}])

    fd = os.open(root, os.O_RDONLY | os.O_DIRECTORY)
    try:
        fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
        for directory, saved in [(default_state, first), (alternate_state, second)]:
            monkeypatch.setenv("SEM_REFACTOR_STATE_DIR", directory)
            status, envelope = invoke(root, saved.plan_id)
            assert status == 3
            assert error_code(envelope) == "APPLY_LOCKED"
            assert tree(root) == {}
            assert json.loads(saved.path.read_text(encoding="utf-8"))["status"] == "ready"
    finally:
        os.close(fd)
    assert invoke(root, second.plan_id)[0] == 0
    assert tree(root) == {"second.py": b"2"}


def details(envelope: dict[str, object]) -> dict[str, object]:
    error = cast(dict[str, object], envelope["error"])
    return cast(dict[str, object], error["details"])


def backup_records(directory: Path) -> list[dict[str, object]]:
    return cast(
        list[dict[str, object]], json.loads((directory / "manifest.json").read_bytes())["files"]
    )


def backup_file(directory: Path, path: str) -> Path:
    return directory / next(
        cast(str, entry["file"]) for entry in backup_records(directory) if entry["path"] == path
    )


def test_rollback_backup_manifest_maps_original_paths_to_numbered_files(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, capsys: pytest.CaptureFixture[str]
) -> None:
    root = tmp_path / "root"
    root.mkdir()
    write(root, "z.py", b"original z").chmod(0o640)
    write(root, "nested/a.py", b"original a").chmod(0o751)
    hashes = base_hashes(root, "z.py", "nested/a.py")
    saved = save(
        root,
        edits=[
            {"path": "z.py", "new_content": "new z"},
            {"path": "nested/a.py", "new_content": "new a"},
        ],
        base_hashes=hashes,
    )

    def fail_mark(*_args: object, **_kwargs: object) -> None:
        raise OSError("failed to record status")

    monkeypatch.setattr(state, "mark_applied", fail_mark)
    status, envelope = invoke_main(root, saved.plan_id, capsys)

    assert status == 5, envelope
    assert error_code(envelope) == "APPLY_FAILED_ROLLED_BACK"
    directory = Path(cast(str, details(envelope)["backup_dir"]))
    assert backup_records(directory) == [
        {"path": "z.py", "mode": 0o640, "sha256": hashes["z.py"], "size": 10, "file": "files/0"},
        {
            "path": "nested/a.py",
            "mode": 0o751,
            "sha256": hashes["nested/a.py"],
            "size": 10,
            "file": "files/1",
        },
    ]
    assert {path.name: path.read_bytes() for path in (directory / "files").iterdir()} == {
        "0": b"original z",
        "1": b"original a",
    }


def test_apply_removes_backup_attempt_when_identity_capture_fails(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, capsys: pytest.CaptureFixture[str]
) -> None:
    root = tmp_path / "root"
    write(root, "edit.py", b"original")
    saved = save(
        root,
        edits=[{"path": "edit.py", "new_content": "updated"}],
        base_hashes=base_hashes(root, "edit.py"),
    )
    parent = saved.path.parent / "backup"
    identity = state.state_directory_identity

    def fail_new_attempt(path: Path) -> tuple[int, int]:
        if path.parent == parent:
            assert path.is_dir()
            raise state.state_unwritable(path, OSError("cannot record backup directory identity"))
        return identity(path)

    monkeypatch.setattr(state, "state_directory_identity", fail_new_attempt)
    status, envelope = invoke_main(root, saved.plan_id, capsys)

    assert status == 4, envelope
    assert error_code(envelope) == "STATE_DIR_UNWRITABLE"
    assert not list(parent.glob("*"))
    assert tree(root) == {"edit.py": b"original"}
    assert json.loads(saved.path.read_bytes())["status"] == "ready"


@pytest.mark.parametrize("damage", ["rewrite", "remove", "symlink"])
def test_corrupt_backup_stops_rollback_before_any_target_write(
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
    capsys: pytest.CaptureFixture[str],
    damage: str,
) -> None:
    root = tmp_path / "root"
    root.mkdir()
    write(root, "edit.py", b"old edit")
    write(root, "move.py", b"move unchanged")
    write(root, "delete.py", b"old delete")
    saved = save(
        root,
        edits=[{"path": "edit.py", "new_content": "new edit"}],
        moves=[{"from": "move.py", "to": "moved.py"}],
        deletes=[{"path": "delete.py"}],
        base_hashes=base_hashes(root, "edit.py", "move.py", "delete.py"),
    )
    after = {"edit.py": b"new edit", "moved.py": b"move unchanged"}
    other_copy = tmp_path / "same-content.py"
    other_copy.write_bytes(b"old edit")

    def damage_backup_and_fail(*_args: object, **_kwargs: object) -> None:
        assert tree(root) == after
        (directory,) = (saved.path.parent / "backup").iterdir()
        path = backup_file(directory, "edit.py")
        if damage == "rewrite":
            path.write_bytes(b"different bytes")
        else:
            path.unlink()
            if damage == "symlink":
                # Only O_NOFOLLOW can reject the link because it has the expected bytes.
                path.symlink_to(other_copy)
        raise OSError("failed to record status")

    monkeypatch.setattr(state, "mark_applied", damage_backup_and_fail)
    status, envelope = invoke_main(root, saved.plan_id, capsys)

    assert status == 6, envelope
    assert error_code(envelope) == "BACKUP_CORRUPT"
    report = details(envelope)
    (directory,) = (saved.path.parent / "backup").iterdir()
    assert report == {
        "cause": {"code": "OSError", "message": "failed to record status"},
        "backup_dir": str(directory),
        "corrupt": ["edit.py"],
        "unrestored": [
            {"path": "delete.py", "reason": "rollback_stopped"},
            {"path": "move.py", "reason": "rollback_stopped"},
            {"path": "moved.py", "reason": "rollback_stopped"},
            {"path": "edit.py", "reason": "backup_corrupt"},
        ],
    }
    assert tree(root) == after
    assert other_copy.read_bytes() == b"old edit"
    assert json.loads(saved.path.read_bytes())["status"] == "ready"


def test_move_rejects_corrupt_backup_before_writing(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, capsys: pytest.CaptureFixture[str]
) -> None:
    root = tmp_path / "root"
    root.mkdir()
    write(root, "move.py", b"original")
    saved = save(
        root,
        moves=[{"from": "move.py", "to": "moved.py"}],
        base_hashes=base_hashes(root, "move.py"),
    )
    write_backup = apply._write_backup  # pyright: ignore[reportPrivateUsage]

    def damage_backup(ops: FileOps, path: Path, content: bytes) -> None:
        write_backup(ops, path, content)
        if path.parent.name == "files":
            path.write_bytes(b"different bytes")

    monkeypatch.setattr(apply, "_write_backup", damage_backup)
    status, envelope = invoke_main(root, saved.plan_id, capsys)

    assert status == 5, envelope
    assert error_code(envelope) == "APPLY_FAILED_ROLLED_BACK"
    cause = cast(dict[str, object], details(envelope)["cause"])
    assert cause["code"] == "BACKUP_CORRUPT"
    assert tree(root) == {"move.py": b"original"}
    assert json.loads(saved.path.read_bytes())["status"] == "ready"


@pytest.mark.parametrize("oversized", [True, False], ids=["oversized", "truncated"])
def test_rollback_rejects_backup_of_wrong_size(
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
    capsys: pytest.CaptureFixture[str],
    oversized: bool,
) -> None:
    root = tmp_path / "root"
    original = b"original"
    write(root, "edit.py", original)
    saved = save(
        root,
        edits=[{"path": "edit.py", "new_content": "updated"}],
        base_hashes=base_hashes(root, "edit.py"),
    )
    damaged = original + b"x" * (1024 * 1024) if oversized else original[:3]
    identity: os.stat_result | None = None
    requested = 0
    reasons: list[object] = []
    os_read = os.read
    read_backup = apply.Transaction.read_backup

    def damage_backup_and_fail(*_args: object, **_kwargs: object) -> None:
        nonlocal identity
        (directory,) = (saved.path.parent / "backup").iterdir()
        path = backup_file(directory, "edit.py")
        path.write_bytes(damaged)
        identity = path.stat()
        raise OSError("failed to record status")

    def count_backup_reads(fd: int, size: int) -> bytes:
        nonlocal requested
        if identity is not None and os.path.samestat(os.fstat(fd), identity):
            requested += size
        return os_read(fd, size)

    def observe_backup_error(transaction: apply.Transaction, path: str) -> bytes:
        try:
            return read_backup(transaction, path)
        except SemRefactorError as exc:
            assert exc.code == "BACKUP_CORRUPT"
            reasons.append(exc.details["reason"])
            raise

    monkeypatch.setattr(state, "mark_applied", damage_backup_and_fail)
    monkeypatch.setattr(apply.os, "read", count_backup_reads)
    monkeypatch.setattr(apply.Transaction, "read_backup", observe_backup_error)
    status, envelope = invoke_main(root, saved.plan_id, capsys)

    assert status == 6, envelope
    assert error_code(envelope) == "BACKUP_CORRUPT"
    (directory,) = (saved.path.parent / "backup").iterdir()
    report = details(envelope)
    assert report["backup_dir"] == str(directory)
    assert report["corrupt"] == ["edit.py"]
    assert report["unrestored"] == [{"path": "edit.py", "reason": "backup_corrupt"}]
    assert tree(root) == {"edit.py": b"updated"}
    assert backup_file(directory, "edit.py").read_bytes() == damaged
    assert reasons == ["size_mismatch"]
    if oversized:
        assert 0 < requested <= len(original) + 1


@pytest.mark.parametrize("damage", ["rewrite", "retarget_into_target"])
def test_rollback_stops_when_backup_changes_after_preflight(
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
    capsys: pytest.CaptureFixture[str],
    damage: str,
) -> None:
    root = tmp_path / "root"
    root.mkdir()
    write(root, "a.py", b"old a")
    write(root, "b.py", b"old b")
    write(root, "delete.py", b"old delete")
    saved = save(
        root,
        edits=[
            {"path": "a.py", "new_content": "new a"},
            {"path": "b.py", "new_content": "new b"},
        ],
        deletes=[{"path": "delete.py"}],
        base_hashes=base_hashes(root, "a.py", "b.py", "delete.py"),
    )
    open_exclusive = FileOps.open_exclusive

    def fail_mark(*_args: object, **_kwargs: object) -> None:
        raise OSError("failed to record status")

    def damage_during_rollback(ops: FileOps, fd: int, leaf: str, mode: int) -> int:
        if leaf == "delete.py":
            (directory,) = (saved.path.parent / "backup").iterdir()
            path = backup_file(directory, "b.py")
            if damage == "rewrite":
                path.write_bytes(b"changed during rollback")
            else:
                path.unlink()
                path.symlink_to(root / "a.py")
        return open_exclusive(ops, fd, leaf, mode)

    monkeypatch.setattr(state, "mark_applied", fail_mark)
    monkeypatch.setattr(FileOps, "open_exclusive", damage_during_rollback)
    status, envelope = invoke_main(root, saved.plan_id, capsys)

    assert status == 6, envelope
    assert error_code(envelope) == "BACKUP_CORRUPT"
    report = details(envelope)
    assert report["corrupt"] == ["b.py"]
    assert report["unrestored"] == [
        {"path": "b.py", "reason": "backup_corrupt"},
        {"path": "a.py", "reason": "rollback_stopped"},
    ]
    assert tree(root) == {"a.py": b"new a", "b.py": b"new b", "delete.py": b"old delete"}
    assert json.loads(saved.path.read_bytes())["status"] == "ready"


def test_backup_filenames_do_not_collide_on_case_insensitive_storage(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, capsys: pytest.CaptureFixture[str]
) -> None:
    root = tmp_path / "root"
    root.mkdir()
    write(root, "A.py", b"original uppercase")
    if (root / "a.py").exists():
        pytest.skip("Target filesystem does not distinguish case")
    write(root, "a.py", b"original lowercase")
    before = tree(root)
    saved = save(
        root,
        edits=[
            {"path": "A.py", "new_content": "new uppercase"},
            {"path": "a.py", "new_content": "new lowercase"},
        ],
        base_hashes=base_hashes(root, "A.py", "a.py"),
    )
    write_backup = apply._write_backup  # pyright: ignore[reportPrivateUsage]
    read_backup = apply._read_backup  # pyright: ignore[reportPrivateUsage]

    def write_folded(ops: FileOps, path: Path, content: bytes) -> None:
        write_backup(ops, path.with_name(path.name.lower()), content)

    def read_folded(
        path: Path, expected_hash: str, expected_size: int, root: Path, git_tops: tuple[Path, ...]
    ) -> bytes:
        return read_backup(
            path.with_name(path.name.lower()), expected_hash, expected_size, root, git_tops
        )

    def fail_mark(*_args: object, **_kwargs: object) -> None:
        raise OSError("failed to record status")

    monkeypatch.setattr(apply, "_write_backup", write_folded)
    monkeypatch.setattr(apply, "_read_backup", read_folded)
    monkeypatch.setattr(state, "mark_applied", fail_mark)
    status, envelope = invoke_main(root, saved.plan_id, capsys)

    assert status == 5, envelope
    assert error_code(envelope) == "APPLY_FAILED_ROLLED_BACK"
    assert tree(root) == before


@pytest.mark.parametrize(
    ("change", "code"),
    [
        ("stale", "PLAN_STALE"),
        ("move_target", "PLAN_CONFLICT"),
        ("create_target", "PLAN_CONFLICT"),
        ("link_source", "PATH_IS_SYMLINK"),
        ("tampered_path", "PATH_OUTSIDE_ROOT"),
    ],
)
def test_apply_prevalidation_leaves_target_unchanged(
    tmp_path: Path, change: str, code: str
) -> None:
    root = tmp_path / "root"
    root.mkdir()
    write(root, "edit.py", b"edit")
    write(root, "move.py", b"move")
    saved = save(
        root,
        edits=[{"path": "edit.py", "new_content": "updated"}],
        moves=[{"from": "move.py", "to": "moved.py"}],
        creates=[{"path": "created.py", "content": "new"}],
        base_hashes=base_hashes(root, "edit.py", "move.py"),
    )
    if change == "stale":
        write(root, "edit.py", b"different")
        (root / "move.py").unlink()
    elif change == "move_target":
        write(root, "moved.py", b"external")
    elif change == "create_target":
        (root / "created.py").symlink_to("missing")
    elif change == "link_source":
        (root / "move.py").unlink()
        (root / "move.py").symlink_to("edit.py")
    elif change == "tampered_path":
        plan = json.loads(saved.path.read_text(encoding="utf-8"))
        plan["creates"] = [{"path": "../outside.py", "content": "new"}]
        saved.path.write_text(json.dumps(plan), encoding="utf-8")
    before = tree(root)
    status, envelope = invoke(root, saved.plan_id)
    assert status == 3
    assert error_code(envelope) == code
    if change == "stale":
        assert details(envelope)["paths"] == ["edit.py", "move.py"]
    assert tree(root) == before
    assert json.loads(saved.path.read_text(encoding="utf-8"))["status"] == "ready"
    assert not (saved.path.parent / "backup").exists()


def test_apply_rejects_move_file_request_directory_appearing_later(tmp_path: Path) -> None:
    root = tmp_path / "root"
    root.mkdir()
    write(root, "source/a.py", b"content")
    saved = save_plan(
        root=root,
        language="python",
        operation="move-file",
        request={"operation": "move-file", "args": {"from": "source", "to": "target"}},
        plan={
            "edits": [],
            "moves": [{"from": "source/a.py", "to": "target/a.py"}],
            "creates": [],
            "deletes": [],
            "warnings": [],
            "conflicts": [],
            "base_hashes": base_hashes(root, "source/a.py"),
        },
    )
    (root / "target").mkdir()
    before = tree(root)
    status, envelope = invoke(root, saved.plan_id)
    assert status == 3
    assert error_code(envelope) == "PLAN_CONFLICT"
    assert details(envelope) == {
        "conflicts": [{"path": "target", "reason": "request_destination_exists"}]
    }
    assert tree(root) == before
    assert json.loads(saved.path.read_text(encoding="utf-8"))["status"] == "ready"


@pytest.mark.parametrize("where", ["root", "git_top", "link", "plans_link", "root_as_plans"])
def test_apply_refuses_state_paths_in_the_target(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, where: str
) -> None:
    git_top = tmp_path / "checkout"
    root = git_top / "root"
    rejected_state = tmp_path / "rejected"
    if where == "root_as_plans":
        root = rejected_state / "plans"
    root.mkdir(parents=True)

    saved = save(root, creates=[{"path": "new.py", "content": ""}])
    if where == "root":
        rejected_state = root / "state"
    elif where == "git_top":
        (git_top / ".git").mkdir()
        rejected_state = git_top / "state"
        monkeypatch.setenv("PATH", str(tmp_path / "missing-bin"))
    elif where == "link":
        rejected_state.symlink_to(root, target_is_directory=True)
    elif where == "plans_link":
        rejected_state.mkdir()
        (rejected_state / "plans").symlink_to(root, target_is_directory=True)

    before = tree(root)
    monkeypatch.setenv("SEM_REFACTOR_STATE_DIR", str(rejected_state))
    executable = Path(sys.executable).with_name("sem-refactor")
    result = subprocess.run(
        [str(executable), "apply", "--root", str(root), "--plan", saved.plan_id],
        capture_output=True,
        text=True,
    )
    assert result.returncode == 3
    assert result.stderr == ""
    assert (
        error_code(cast(dict[str, object], json.loads(result.stdout))) == "STATE_DIR_INSIDE_TARGET"
    )
    assert tree(root) == before
    assert json.loads(saved.path.read_text(encoding="utf-8"))["status"] == "ready"


@pytest.mark.parametrize("exc", [RuntimeError("unexpected"), KeyboardInterrupt()])
def test_unexpected_exception_is_reported_only_as_json_on_stdout(
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
    capsys: pytest.CaptureFixture[str],
    exc: BaseException,
) -> None:
    def broken(_root: str, _plan: str) -> None:
        raise exc

    monkeypatch.setattr(cli, "apply_plan", broken)
    status = cli.main(["apply", "--root", str(tmp_path), "--plan", "unused"])
    stdout, stderr = capsys.readouterr()
    assert status == 1
    assert len(stdout.splitlines()) == 1
    assert "Traceback" in stderr
    data = cast(dict[str, object], json.loads(stdout))
    assert error_code(data) == "INTERNAL_ERROR"
    assert details(data) == {"exception": type(exc).__name__}


def test_apply_rechecks_hash_after_an_earlier_edit(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, capsys: pytest.CaptureFixture[str]
) -> None:
    root = tmp_path / "root"
    root.mkdir()
    write(root, "a.py", b"original")
    write(root, "b.py", b"original")
    saved = save(
        root,
        edits=[{"path": f"{name}.py", "new_content": name} for name in ("a", "b")],
        base_hashes=base_hashes(root, "a.py", "b.py"),
    )
    replace = FileOps.replace

    def update_future_source(self: FileOps, fd: int, source: str, target: str) -> None:
        replace(self, fd, source, target)
        if target == "a.py":
            write(root, "b.py", b"external")

    monkeypatch.setattr(FileOps, "replace", update_future_source)
    status, envelope = invoke_main(root, saved.plan_id, capsys)
    assert status == 3
    assert error_code(envelope) == "PLAN_STALE"
    assert details(envelope) == {"paths": ["b.py"]}
    assert tree(root) == {"a.py": b"original", "b.py": b"external"}


def test_exclusive_create_does_not_overwrite_new_destination(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, capsys: pytest.CaptureFixture[str]
) -> None:
    root = tmp_path / "root"
    root.mkdir()
    write(root, "a.py", b"original")
    saved = save(
        root,
        edits=[{"path": "a.py", "new_content": "updated"}],
        creates=[{"path": "new.py", "content": "from plan"}],
        base_hashes=base_hashes(root, "a.py"),
    )
    open_exclusive = FileOps.open_exclusive

    def add_destination(self: FileOps, fd: int, leaf: str, mode: int) -> int:
        if leaf == "new.py":
            write(root, "new.py", b"external")
        return open_exclusive(self, fd, leaf, mode)

    monkeypatch.setattr(FileOps, "open_exclusive", add_destination)
    status, envelope = invoke_main(root, saved.plan_id, capsys)
    assert status == 3
    assert error_code(envelope) == "PLAN_CONFLICT"
    assert details(envelope) == {"conflicts": [{"path": "new.py", "reason": "destination_exists"}]}
    assert tree(root) == {"a.py": b"original", "new.py": b"external"}


def test_move_rechecks_source_before_unlinking_it(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, capsys: pytest.CaptureFixture[str]
) -> None:
    root = tmp_path / "root"
    root.mkdir()
    write(root, "old.py", b"original")
    saved = save(
        root,
        moves=[{"from": "old.py", "to": "new.py"}],
        base_hashes=base_hashes(root, "old.py"),
    )
    write_all = FileOps.write_all

    def update_source_after_copy(self: FileOps, fd: int, content: bytes) -> None:
        write_all(self, fd, content)
        write(root, "old.py", b"external")

    monkeypatch.setattr(FileOps, "write_all", update_source_after_copy)
    status, envelope = invoke_main(root, saved.plan_id, capsys)
    assert status == 3
    assert error_code(envelope) == "PLAN_STALE"
    assert details(envelope) == {"paths": ["old.py"]}
    assert tree(root) == {"old.py": b"external"}


@pytest.mark.parametrize("later_operation", ["edit", "move", "create"])
def test_apply_rejects_a_parent_retargeted_outside_before_next_operation(
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
    capsys: pytest.CaptureFixture[str],
    later_operation: str,
) -> None:
    root = tmp_path / "root"
    root.mkdir()
    outside = tmp_path / "outside"
    outside.mkdir()
    write(outside, "guard", b"outside")
    write(root, "a.py", b"original")
    edits = [{"path": "a.py", "new_content": "updated"}]
    moves: list[dict[str, str]] = []
    creates: list[dict[str, str]] = []
    pre = ["a.py"]
    (root / "parent").mkdir()
    if later_operation == "edit":
        write(root, "parent/file.py", b"original nested")
        edits.append({"path": "parent/file.py", "new_content": "updated nested"})
        pre.append("parent/file.py")
    elif later_operation == "move":
        write(root, "old.py", b"original source")
        moves.append({"from": "old.py", "to": "parent/new/file.py"})
        pre.append("old.py")
    else:
        creates.append({"path": "parent/new/file.py", "content": "created"})
    saved = save(
        root, edits=edits, moves=moves, creates=creates, base_hashes=base_hashes(root, *pre)
    )
    before = tree(root)
    replace = FileOps.replace
    modified = False

    def swap_parent(self: FileOps, fd: int, source: str, target: str) -> None:
        nonlocal modified
        replace(self, fd, source, target)
        if modified:
            return
        modified = True
        (root / "parent").rename(root / "original-parent")
        (root / "parent").symlink_to(outside, target_is_directory=True)

    monkeypatch.setattr(FileOps, "replace", swap_parent)
    status, envelope = invoke_main(root, saved.plan_id, capsys)
    assert status == 3
    assert error_code(envelope) == "PATH_OUTSIDE_ROOT"
    assert details(envelope)["reason"] == "outside_root"
    assert tree(outside) == {"guard": b"outside"}
    expected = {path.replace("parent", "original-parent", 1): data for path, data in before.items()}
    expected["parent"] = str(outside)
    assert tree(root) == expected
    assert json.loads(saved.path.read_text(encoding="utf-8"))["status"] == "ready"


@pytest.mark.parametrize("exception_type", [OSError, KeyboardInterrupt])
@pytest.mark.parametrize(
    ("operation", "call"),
    [
        ("open_parent", 4),
        ("open_exclusive", 2),
        ("write_all", 2),
        ("fsync", 2),
        ("fchmod", 2),
        ("replace", 1),
        ("rename", 1),
        ("unlink", 1),
        ("mkdir", 1),
        ("rmdir", 2),
        ("hash_file", 2),
        ("mark_applied", 1),
    ],
)
def test_each_write_failure_restores_tree(
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
    capsys: pytest.CaptureFixture[str],
    exception_type: type[BaseException],
    operation: str,
    call: int,
) -> None:
    root = tmp_path / "root"
    root.mkdir()
    rename_case = operation == "rename"
    write(root, "edit.py", b"edit")
    destination = "new/nested/plain.py"
    write(root, "vacated/plain.py", b"move")
    if rename_case:
        if not (root / "Vacated/plain.py").exists():
            pytest.skip("Filesystem distinguishes case")
        destination = "vacated/Plain.py"
    write(root, "trash/deep/delete.py", b"delete")
    before = tree(root)
    saved = save(
        root,
        edits=[{"path": "edit.py", "new_content": "edited"}],
        moves=[{"from": "vacated/plain.py", "to": destination}],
        creates=[{"path": "newer/created.py", "content": "created"}],
        deletes=[{"path": "trash/deep/delete.py"}],
        base_hashes=base_hashes(root, "edit.py", "vacated/plain.py", "trash/deep/delete.py"),
    )
    owner = state if operation == "mark_applied" else FileOps
    original = cast(Callable[..., object], getattr(owner, operation))
    count = 0

    def inject(*args: object, **kwargs: object) -> object:
        nonlocal count
        if operation == "open_parent" and kwargs.get("reading"):
            return original(*args, **kwargs)
        count += 1
        if count == call:
            raise exception_type("injected failure")
        return original(*args, **kwargs)

    monkeypatch.setattr(owner, operation, inject)
    status, envelope = invoke_main(root, saved.plan_id, capsys)
    assert status == 5
    assert error_code(envelope) == "APPLY_FAILED_ROLLED_BACK"
    assert tree(root) == before
    assert json.loads(saved.path.read_text(encoding="utf-8"))["status"] == "ready"


@pytest.mark.parametrize("exception_type", [OSError, KeyboardInterrupt])
def test_failure_after_case_rename_restores_original_case(
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
    capsys: pytest.CaptureFixture[str],
    exception_type: type[BaseException],
) -> None:
    root = tmp_path / "root"
    root.mkdir()
    write(root, "old.py", b"original").chmod(0o751)
    if not (root / "OLD.py").exists():
        pytest.skip("Filesystem distinguishes case")
    saved = save(
        root,
        edits=[{"path": "old.py", "new_content": "updated"}],
        moves=[{"from": "old.py", "to": "Old.py"}],
        base_hashes=base_hashes(root, "old.py"),
    )

    def fail_mark(*_args: object, **_kwargs: object) -> None:
        assert tree(root) == {"Old.py": b"updated"}
        raise exception_type("injected failure after rename")

    monkeypatch.setattr(state, "mark_applied", fail_mark)
    status, envelope = invoke_main(root, saved.plan_id, capsys)
    assert status == 5
    assert error_code(envelope) == "APPLY_FAILED_ROLLED_BACK"
    assert tree(root) == {"old.py": b"original"}
    assert stat.S_IMODE((root / "old.py").stat().st_mode) == 0o751


@pytest.mark.parametrize("changed", ["edit.py", "created.py"])
def test_rollback_leaves_changes_made_after_apply_writes(
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
    capsys: pytest.CaptureFixture[str],
    changed: str,
) -> None:
    root = tmp_path / "root"
    root.mkdir()
    write(root, "edit.py", b"original edit")
    write(root, "delete.py", b"original delete")
    saved = save(
        root,
        edits=[{"path": "edit.py", "new_content": "edited"}],
        creates=[{"path": "created.py", "content": "created"}],
        deletes=[{"path": "delete.py"}],
        base_hashes=base_hashes(root, "edit.py", "delete.py"),
    )
    unlink = FileOps.unlink

    def external_edit(self: FileOps, fd: int, leaf: str) -> None:
        if leaf == "delete.py":
            write(root, changed, b"external")
            raise OSError("write failed")
        unlink(self, fd, leaf)

    monkeypatch.setattr(FileOps, "unlink", external_edit)
    status, envelope = invoke_main(root, saved.plan_id, capsys)
    assert status == 6
    assert error_code(envelope) == "APPLY_FAILED_PARTIAL"
    fault = details(envelope)
    assert fault["unrestored"] == [{"path": changed, "reason": "modified_after_write"}]
    backup = Path(cast(str, fault["backup_dir"]))
    assert backup_file(backup, "edit.py").read_bytes() == b"original edit"
    assert backup_file(backup, "delete.py").read_bytes() == b"original delete"
    expected = {"edit.py": b"original edit", "delete.py": b"original delete", changed: b"external"}
    assert tree(root) == expected
    assert json.loads(saved.path.read_text(encoding="utf-8"))["status"] == "ready"


def test_rollback_continues_after_its_own_filesystem_failure(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, capsys: pytest.CaptureFixture[str]
) -> None:
    root = tmp_path / "root"
    root.mkdir()
    write(root, "edit.py", b"old")
    saved = save(
        root,
        edits=[{"path": "edit.py", "new_content": "new"}],
        creates=[{"path": "created.py", "content": "created"}],
        base_hashes=base_hashes(root, "edit.py"),
    )
    unlink = FileOps.unlink

    def fail_mark(*_args: object, **_kwargs: object) -> None:
        raise OSError("failed to record status")

    def fail_undo_creation(self: FileOps, fd: int, leaf: str) -> None:
        if leaf == "created.py":
            raise OSError("failed to remove created file")
        unlink(self, fd, leaf)

    monkeypatch.setattr(state, "mark_applied", fail_mark)
    monkeypatch.setattr(FileOps, "unlink", fail_undo_creation)
    status, envelope = invoke_main(root, saved.plan_id, capsys)
    assert status == 6
    assert error_code(envelope) == "APPLY_FAILED_PARTIAL"
    report = details(envelope)
    assert report["unrestored"] == [{"path": "created.py", "reason": "OSError"}]
    assert report["cause"] == {"code": "OSError", "message": "failed to record status"}
    backup = Path(cast(str, report["backup_dir"]))
    assert backup_file(backup, "edit.py").read_bytes() == b"old"
    assert tree(root) == {"edit.py": b"old", "created.py": b"created"}


def test_rollback_refuses_a_parent_retargeted_outside(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, capsys: pytest.CaptureFixture[str]
) -> None:
    root = tmp_path / "root"
    root.mkdir()
    outside = tmp_path / "outside"
    outside.mkdir()
    write(outside, "edit.py", b"edited")
    write(root, "nested/edit.py", b"original")
    saved = save(
        root,
        edits=[{"path": "nested/edit.py", "new_content": "edited"}],
        base_hashes=base_hashes(root, "nested/edit.py"),
    )

    def retarget_and_fail(*_args: object, **_kwargs: object) -> None:
        (root / "nested").rename(root / "original-nested")
        (root / "nested").symlink_to(outside, target_is_directory=True)
        raise OSError("failed to record status")

    monkeypatch.setattr(state, "mark_applied", retarget_and_fail)
    status, envelope = invoke_main(root, saved.plan_id, capsys)
    assert status == 6
    assert error_code(envelope) == "APPLY_FAILED_PARTIAL"
    assert details(envelope)["unrestored"] == [{"path": "nested/edit.py", "reason": "outside_root"}]
    assert tree(outside) == {"edit.py": b"edited"}
    assert (root / "original-nested/edit.py").read_bytes() == b"edited"


@pytest.mark.parametrize("operation", ["edit", "create", "delete"])
def test_sigint_finishes_the_in_progress_apply_operation_before_rollback(
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
    capsys: pytest.CaptureFixture[str],
    operation: str,
) -> None:
    root = tmp_path / "root"
    root.mkdir()
    write(root, "edit.py", b"original edit")
    write(root, "delete.py", b"original delete")
    before = tree(root)
    saved = save(
        root,
        edits=[{"path": "edit.py", "new_content": "updated"}],
        creates=[{"path": "create.py", "content": "created"}],
        deletes=[{"path": "delete.py"}],
        base_hashes=base_hashes(root, "edit.py", "delete.py"),
    )
    write_all = FileOps.write_all
    open_exclusive = FileOps.open_exclusive
    unlink = FileOps.unlink
    resumed = False
    create_written = False

    def interrupt_operation() -> None:
        nonlocal resumed
        signal.raise_signal(signal.SIGINT)
        resumed = True

    def write_then_interrupt(ops: FileOps, fd: int, content: bytes) -> None:
        nonlocal create_written
        write_all(ops, fd, content)
        if operation == "edit" and content == b"updated":
            interrupt_operation()
        if content == b"created":
            create_written = True

    def open_then_interrupt(ops: FileOps, fd: int, leaf: str, mode: int) -> int:
        opened = open_exclusive(ops, fd, leaf, mode)
        if leaf == "create.py":
            interrupt_operation()
        return opened

    def unlink_then_interrupt(ops: FileOps, fd: int, leaf: str) -> None:
        unlink(ops, fd, leaf)
        if leaf == "delete.py":
            interrupt_operation()

    monkeypatch.setattr(FileOps, "write_all", write_then_interrupt)
    if operation == "create":
        monkeypatch.setattr(FileOps, "open_exclusive", open_then_interrupt)
    if operation == "delete":
        monkeypatch.setattr(FileOps, "unlink", unlink_then_interrupt)
    status, envelope = invoke_main(root, saved.plan_id, capsys)

    assert status == 5, envelope
    assert error_code(envelope) == "APPLY_FAILED_ROLLED_BACK"
    assert cast(dict[str, object], details(envelope)["cause"])["code"] == "KeyboardInterrupt"
    assert resumed
    if operation == "create":
        assert create_written
    assert tree(root) == before
    assert json.loads(saved.path.read_bytes())["status"] == "ready"


def test_sigint_during_rollback_keeps_restoring_other_entries(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, capsys: pytest.CaptureFixture[str]
) -> None:
    root = tmp_path / "root"
    root.mkdir()
    write(root, "a.py", b"original a")
    write(root, "b.py", b"original b")
    before = tree(root)
    saved = save(
        root,
        edits=[
            {"path": "a.py", "new_content": "updated a"},
            {"path": "b.py", "new_content": "updated b"},
        ],
        creates=[{"path": "create.py", "content": "created"}],
        base_hashes=base_hashes(root, "a.py", "b.py"),
    )
    replace = FileOps.replace
    unlink = FileOps.unlink
    restoring = False
    interruptions: list[str] = []

    def fail_mark(*_args: object, **_kwargs: object) -> None:
        nonlocal restoring
        restoring = True
        raise OSError("failed to record status")

    def replace_then_interrupt(ops: FileOps, fd: int, source: str, target: str) -> None:
        replace(ops, fd, source, target)
        if restoring and target == "b.py":
            interruptions.append(target)
            signal.raise_signal(signal.SIGINT)

    def unlink_then_interrupt(ops: FileOps, fd: int, leaf: str) -> None:
        unlink(ops, fd, leaf)
        if restoring and leaf == "create.py":
            interruptions.append(leaf)
            signal.raise_signal(signal.SIGINT)

    monkeypatch.setattr(state, "mark_applied", fail_mark)
    monkeypatch.setattr(FileOps, "replace", replace_then_interrupt)
    monkeypatch.setattr(FileOps, "unlink", unlink_then_interrupt)
    previous_handler = signal.getsignal(signal.SIGINT)
    status, envelope = invoke_main(root, saved.plan_id, capsys)

    assert status == 5, envelope
    assert error_code(envelope) == "APPLY_FAILED_ROLLED_BACK"
    assert details(envelope)["cause"] == {"code": "OSError", "message": "failed to record status"}
    assert interruptions == ["create.py", "b.py"]
    assert tree(root) == before
    assert json.loads(saved.path.read_bytes())["status"] == "ready"
    assert signal.getsignal(signal.SIGINT) is previous_handler


@pytest.mark.parametrize(
    "failure",
    ["backup_mkdir_sigint", "backup_write_sigint", "manifest_write_sigint", "backup_write_error"],
)
def test_failed_backup_does_not_leave_an_incomplete_directory(
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
    capsys: pytest.CaptureFixture[str],
    failure: str,
) -> None:
    root = tmp_path / "root"
    root.mkdir()
    write(root, "a.py", b"original a")
    write(root, "b.py", b"original b")
    before = tree(root)
    saved = save(
        root,
        edits=[
            {"path": "a.py", "new_content": "updated a"},
            {"path": "b.py", "new_content": "updated b"},
        ],
        base_hashes=base_hashes(root, "a.py", "b.py"),
    )
    backup_root = saved.path.parent / "backup"
    make_state_directory = state.make_state_directory
    write_backup = apply._write_backup  # pyright: ignore[reportPrivateUsage]
    writes = 0

    def mkdir_then_interrupt(
        path: Path, root: Path, git_tops: tuple[Path, ...], *, exist_ok: bool = True
    ) -> None:
        make_state_directory(path, root, git_tops, exist_ok=exist_ok)
        if path.parent == backup_root:
            signal.raise_signal(signal.SIGINT)

    def inject_write_failure(ops: FileOps, path: Path, content: bytes) -> None:
        nonlocal writes
        writes += 1
        if failure == "manifest_write_sigint":
            if path.name == "manifest.json":
                signal.raise_signal(signal.SIGINT)
        elif writes == 2:
            if failure == "backup_write_error":
                raise state.state_unwritable(path, OSError(errno.EIO, "injected write failure"))
            signal.raise_signal(signal.SIGINT)
        write_backup(ops, path, content)

    if failure == "backup_mkdir_sigint":
        monkeypatch.setattr(state, "make_state_directory", mkdir_then_interrupt)
    else:
        monkeypatch.setattr(apply, "_write_backup", inject_write_failure)
    status = cli.main(["apply", "--root", str(root), "--plan", saved.plan_id])
    stdout, stderr = capsys.readouterr()
    envelope = cast(dict[str, object], json.loads(stdout))

    if failure == "backup_write_error":
        assert stderr == ""
        assert status == 4, envelope
        assert error_code(envelope) == "STATE_DIR_UNWRITABLE"
    else:
        assert status == 1, envelope
        assert error_code(envelope) == "INTERNAL_ERROR"
        assert details(envelope)["exception"] == "KeyboardInterrupt"
    assert tree(root) == before
    assert not backup_root.exists()
    assert json.loads(saved.path.read_bytes())["status"] == "ready"


def test_backup_preserves_replacement_directory_on_failure(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    root = tmp_path / "root"
    root.mkdir()
    write(root, "edit.py", b"original")
    saved = save(
        root,
        edits=[{"path": "edit.py", "new_content": "updated"}],
        base_hashes=base_hashes(root, "edit.py"),
    )
    backup_root = saved.path.parent / "backup"
    moved = tmp_path / "original-backup"
    failure = state.state_unwritable(backup_root, OSError(errno.EIO, "injected backup error"))

    def replace_directory_and_fail(_ops: FileOps, path: Path, _content: bytes) -> None:
        directory = path.parent.parent
        assert directory.parent == backup_root
        directory.rename(moved)
        directory.mkdir()
        (directory / "keep").write_bytes(b"replacement content")
        raise failure

    monkeypatch.setattr(apply, "_write_backup", replace_directory_and_fail)
    with pytest.raises(SemRefactorError) as error:
        apply.apply_plan(root, saved.plan_id)

    assert error.value is failure
    assert tree(root) == {"edit.py": b"original"}
    assert moved.is_dir()
    (directory,) = backup_root.iterdir()
    assert (directory / "keep").read_bytes() == b"replacement content"


def test_sigint_after_replace_is_rolled_back(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, capsys: pytest.CaptureFixture[str]
) -> None:
    root = tmp_path / "root"
    root.mkdir()
    write(root, "edit.py", b"original")
    saved = save(
        root,
        edits=[{"path": "edit.py", "new_content": "new"}],
        base_hashes=base_hashes(root, "edit.py"),
    )
    original = FileOps.replace
    first = True

    def interrupt(self: FileOps, fd: int, source: str, target: str) -> None:
        nonlocal first
        original(self, fd, source, target)
        if first:
            first = False
            signal.raise_signal(signal.SIGINT)

    monkeypatch.setattr(FileOps, "replace", interrupt)
    status, envelope = invoke_main(root, saved.plan_id, capsys)
    assert status == 5
    assert error_code(envelope) == "APPLY_FAILED_ROLLED_BACK"
    assert tree(root) == {"edit.py": b"original"}
    assert json.loads(saved.path.read_text(encoding="utf-8"))["status"] == "ready"


@pytest.mark.parametrize("location", ["file", "target_link"])
def test_apply_refuses_unusable_backup_without_writing_target(
    tmp_path: Path, location: str
) -> None:
    root = tmp_path / "root"
    root.mkdir()
    write(root, "edit.py", b"original")
    saved = save(
        root,
        edits=[{"path": "edit.py", "new_content": "updated"}],
        base_hashes=base_hashes(root, "edit.py"),
    )
    backup = saved.path.parent / "backup"
    if location == "file":
        backup.write_bytes(b"not a directory")
        code = "STATE_DIR_UNWRITABLE"
        exit_status = 4
    else:
        backup.symlink_to(root, target_is_directory=True)
        code = "STATE_DIR_INSIDE_TARGET"
        exit_status = 3
    status, envelope = invoke(root, saved.plan_id)
    assert status == exit_status
    assert error_code(envelope) == code
    assert tree(root) == {"edit.py": b"original"}
    assert json.loads(saved.path.read_text(encoding="utf-8"))["status"] == "ready"


def test_state_override_is_resolved_before_saving_and_applying(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    root = tmp_path / "root"
    root.mkdir()
    write(root, "source.py", b"original")
    monkeypatch.setenv("SEM_REFACTOR_STATE_DIR", str(root / "missing/../../store"))
    saved = save(root)
    assert tree(root) == {"source.py": b"original"}
    assert saved.path == tmp_path / "store" / "plans" / saved.plan_id / "plan.json"
    assert invoke(root, saved.plan_id)[0] == 0
    assert tree(root) == {"source.py": b"original"}


@pytest.mark.parametrize("phase", ["apply", "rollback"])
def test_edit_rechecks_held_parent_after_temporary_file_is_written(
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
    capsys: pytest.CaptureFixture[str],
    phase: str,
) -> None:
    root = tmp_path / "root"
    root.mkdir()
    outside = tmp_path / "outside"
    outside.mkdir()
    write(root, "nested/edit.py", b"original")
    saved = save(
        root,
        edits=[{"path": "nested/edit.py", "new_content": "updated"}],
        base_hashes=base_hashes(root, "nested/edit.py"),
    )
    write_all = FileOps.write_all
    calls = 0

    def move_parent_after_write(self: FileOps, fd: int, content: bytes) -> None:
        nonlocal calls
        write_all(self, fd, content)
        calls += 1
        if calls == (1 if phase == "apply" else 2):
            (root / "nested").rename(outside / "relocated")

    def fail_mark(*_args: object, **_kwargs: object) -> None:
        raise OSError("failed to record status")

    monkeypatch.setattr(FileOps, "write_all", move_parent_after_write)
    if phase == "rollback":
        monkeypatch.setattr(state, "mark_applied", fail_mark)
    status, envelope = invoke_main(root, saved.plan_id, capsys)
    if phase == "apply":
        assert status == 3
        assert error_code(envelope) == "PATH_OUTSIDE_ROOT"
        assert details(envelope) == {"path": "nested/edit.py", "reason": "changed_during_apply"}
        expected = b"original"
    else:
        assert status == 6
        assert error_code(envelope) == "APPLY_FAILED_PARTIAL"
        assert details(envelope)["unrestored"] == [
            {"path": "nested/edit.py", "reason": "changed_during_apply"}
        ]
        expected = b"updated"
    assert tree(root) == {}
    assert tree(outside) == {"relocated": None, "relocated/edit.py": expected}
    assert json.loads(saved.path.read_text(encoding="utf-8"))["status"] == "ready"


@pytest.mark.parametrize("operation", ["edit", "create"])
def test_rollback_will_not_touch_identical_bytes_at_a_retargeted_alias(
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
    capsys: pytest.CaptureFixture[str],
    operation: str,
) -> None:
    root = tmp_path / "root"
    root.mkdir()
    (root / "actual").mkdir()
    write(root, "alternate/file.py", b"updated")
    alias = root / "alias"
    alias.symlink_to("actual", target_is_directory=True)
    if operation == "edit":
        write(root, "actual/file.py", b"original")
        saved = save(
            root,
            edits=[{"path": "alias/file.py", "new_content": "updated"}],
            base_hashes=base_hashes(root, "alias/file.py"),
        )
    else:
        saved = save(root, creates=[{"path": "alias/file.py", "content": "updated"}])

    def retarget_and_fail(*_args: object, **_kwargs: object) -> None:
        alias.unlink()
        alias.symlink_to("alternate", target_is_directory=True)
        raise OSError("failed to record status")

    monkeypatch.setattr(state, "mark_applied", retarget_and_fail)
    status, envelope = invoke_main(root, saved.plan_id, capsys)
    assert status == 6
    assert error_code(envelope) == "APPLY_FAILED_PARTIAL"
    assert details(envelope)["unrestored"] == [
        {"path": "alias/file.py", "reason": "parent_changed"}
    ]
    assert (root / "alternate/file.py").read_bytes() == b"updated"
    assert (root / "actual/file.py").read_bytes() == b"updated"
    assert json.loads(saved.path.read_text(encoding="utf-8"))["status"] == "ready"


def test_move_file_does_not_merge_into_request_directory_created_during_apply(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, capsys: pytest.CaptureFixture[str]
) -> None:
    root = tmp_path / "root"
    root.mkdir()
    write(root, "edit.py", b"original")
    write(root, "old/file.py", b"source")
    saved = save_plan(
        root=root,
        language="python",
        operation="move-file",
        request={"operation": "move-file", "args": {"from": "old", "to": "destination"}},
        plan={
            "edits": [{"path": "edit.py", "new_content": "updated"}],
            "moves": [{"from": "old/file.py", "to": "destination/file.py"}],
            "creates": [],
            "deletes": [],
            "base_hashes": base_hashes(root, "edit.py", "old/file.py"),
            "warnings": [],
            "conflicts": [],
        },
    )
    replace = FileOps.replace
    triggered = False

    def create_request_destination(self: FileOps, fd: int, source: str, target: str) -> None:
        nonlocal triggered
        replace(self, fd, source, target)
        if not triggered:
            triggered = True
            write(root, "destination/guard", b"external")

    monkeypatch.setattr(FileOps, "replace", create_request_destination)
    status, envelope = invoke_main(root, saved.plan_id, capsys)
    assert status == 3
    assert error_code(envelope) == "PLAN_CONFLICT"
    assert details(envelope) == {
        "conflicts": [{"path": "destination", "reason": "request_destination_exists"}]
    }
    assert tree(root) == {
        "edit.py": b"original",
        "old": None,
        "old/file.py": b"source",
        "destination": None,
        "destination/guard": b"external",
    }
    assert json.loads(saved.path.read_text(encoding="utf-8"))["status"] == "ready"


def test_move_file_reserves_one_request_directory_for_multiple_files(tmp_path: Path) -> None:
    root = tmp_path / "root"
    root.mkdir()
    write(root, "old/a.py", b"first")
    write(root, "old/sub/b.py", b"second")
    saved = save_plan(
        root=root,
        language="python",
        operation="move-file",
        request={"operation": "move-file", "args": {"from": "old", "to": "new/destination"}},
        plan={
            "edits": [],
            "moves": [
                {"from": "old/a.py", "to": "new/destination/a.py"},
                {"from": "old/sub/b.py", "to": "new/destination/sub/b.py"},
            ],
            "creates": [],
            "deletes": [],
            "base_hashes": base_hashes(root, "old/a.py", "old/sub/b.py"),
            "warnings": [],
            "conflicts": [],
        },
    )
    status, envelope = invoke(root, saved.plan_id)
    assert status == 0
    result = cast(dict[str, object], envelope["result"])
    assert result["directories_created"] == ["new", "new/destination", "new/destination/sub"]
    assert tree(root) == {
        "new": None,
        "new/destination": None,
        "new/destination/a.py": b"first",
        "new/destination/sub": None,
        "new/destination/sub/b.py": b"second",
    }


@pytest.mark.parametrize("operation", ["unlinked", "renamed", "removed_tmp"])
def test_rollback_rejects_a_retargeted_parent_for_every_source_restore(
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
    capsys: pytest.CaptureFixture[str],
    operation: str,
) -> None:
    root = tmp_path / "root"
    root.mkdir()
    write(root, "actual/file.py", b"original")
    (root / "alternate").mkdir()
    alias = root / "alias"
    alias.symlink_to("actual", target_is_directory=True)
    hashes = base_hashes(root, "alias/file.py")

    def retarget_and_fail(*_args: object, **_kwargs: object) -> None:
        alias.unlink()
        alias.symlink_to("alternate", target_is_directory=True)
        raise OSError("retargeted")

    if operation == "unlinked":
        saved = save(root, deletes=[{"path": "alias/file.py"}], base_hashes=hashes)
        monkeypatch.setattr(state, "mark_applied", retarget_and_fail)
    else:
        if not (root / "actual/FILE.py").is_file():
            pytest.skip("Filesystem distinguishes case")
        saved = save(
            root,
            moves=[{"from": "alias/file.py", "to": "alias/File.py"}],
            base_hashes=hashes,
        )
        if operation == "renamed":
            open_exclusive = FileOps.open_exclusive

            def interrupt_after_rename(self: FileOps, fd: int, leaf: str, mode: int) -> int:
                if leaf == "File.py":
                    retarget_and_fail()
                return open_exclusive(self, fd, leaf, mode)

            monkeypatch.setattr(FileOps, "open_exclusive", interrupt_after_rename)
        else:
            monkeypatch.setattr(state, "mark_applied", retarget_and_fail)

    status, envelope = invoke_main(root, saved.plan_id, capsys)
    assert status == 6
    assert error_code(envelope) == "APPLY_FAILED_PARTIAL"
    unrestored = cast(list[dict[str, str]], details(envelope)["unrestored"])
    assert any(item["reason"] == "parent_changed" for item in unrestored)
    assert any(item["path"] == "alias/file.py" for item in unrestored)
    if operation == "removed_tmp":
        assert any(item["path"].startswith("alias/.file.py.") for item in unrestored)
    assert list((root / "alternate").iterdir()) == []
    assert json.loads(saved.path.read_text(encoding="utf-8"))["status"] == "ready"


def test_rollback_restores_files_below_recreated_directories(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, capsys: pytest.CaptureFixture[str]
) -> None:
    root = tmp_path / "root"
    root.mkdir()
    write(root, "gone/sub/file.py", b"original")
    (root / "gone").chmod(0o751)
    (root / "gone/sub").chmod(0o750)
    before = tree(root)
    saved = save(
        root,
        deletes=[{"path": "gone/sub/file.py"}],
        base_hashes=base_hashes(root, "gone/sub/file.py"),
    )

    def fail_mark(*_args: object, **_kwargs: object) -> None:
        assert tree(root) == {}
        raise OSError("failed to record status")

    monkeypatch.setattr(state, "mark_applied", fail_mark)
    status, envelope = invoke_main(root, saved.plan_id, capsys)
    assert status == 5
    assert error_code(envelope) == "APPLY_FAILED_ROLLED_BACK"
    assert tree(root) == before
    assert stat.S_IMODE((root / "gone").stat().st_mode) == 0o751
    assert stat.S_IMODE((root / "gone/sub").stat().st_mode) == 0o750


def test_apply_rejects_source_symlink_after_validation(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, capsys: pytest.CaptureFixture[str]
) -> None:
    root = tmp_path / "root"
    root.mkdir()
    source = write(root, "edit.py", b"original")
    copy = write(tmp_path, "same-content.py", b"original")
    saved = save(
        root,
        edits=[{"path": "edit.py", "new_content": "updated"}],
        base_hashes=base_hashes(root, "edit.py"),
    )
    validate_plan = cast(Callable[..., object], state.validate_plan)

    def replace_source(*args: object, **kwargs: object) -> object:
        result = validate_plan(*args, **kwargs)
        # The digest still matches if FileOps.read_file loses O_NOFOLLOW.
        source.unlink()
        source.symlink_to(copy)
        return result

    monkeypatch.setattr(state, "validate_plan", replace_source)
    status, envelope = invoke_main(root, saved.plan_id, capsys)

    assert status == 3, envelope
    assert error_code(envelope) == "PATH_IS_SYMLINK"
    assert tree(root) == {"edit.py": str(copy)}
    assert copy.read_bytes() == b"original"
    assert json.loads(saved.path.read_bytes())["status"] == "ready"


def test_apply_rejects_saved_plan_symlink(
    tmp_path: Path, capsys: pytest.CaptureFixture[str]
) -> None:
    root = tmp_path / "root"
    root.mkdir()
    write(root, "edit.py", b"original")
    saved = save(
        root,
        edits=[{"path": "edit.py", "new_content": "updated"}],
        base_hashes=base_hashes(root, "edit.py"),
    )
    data = saved.path.read_bytes()
    copy = write(tmp_path, "same-plan.json", data)
    saved.path.unlink()
    # Only O_NOFOLLOW in state.load_plan rejects this otherwise identical plan.
    saved.path.symlink_to(copy)

    status, envelope = invoke_main(root, saved.plan_id, capsys)

    assert status == 4, envelope
    assert error_code(envelope) == "BACKEND_PROTOCOL_ERROR"
    assert tree(root) == {"edit.py": b"original"}
    assert saved.path.readlink() == copy
    assert copy.read_bytes() == data


def test_apply_rejects_intermediate_symlink_after_boundary_check(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, capsys: pytest.CaptureFixture[str]
) -> None:
    root = tmp_path / "root"
    root.mkdir()
    write(root, "nested/edit.py", b"original")
    outside_dir = tmp_path / "outside"
    write(outside_dir, "edit.py", b"original")
    held_dir = tmp_path / "held"
    saved = save(
        root,
        edits=[{"path": "nested/edit.py", "new_content": "updated"}],
        base_hashes=base_hashes(root, "nested/edit.py"),
    )
    checked_parent = fileops.checked_parent

    def replace_parent(root_real: Path, git_tops: tuple[Path, ...], rel: str) -> Path:
        relative = checked_parent(root_real, git_tops, rel)
        if rel == "nested/edit.py" and not held_dir.exists():
            # DIRECTORY_FLAGS must reject the link even after checked_parent approved this name.
            (root / "nested").rename(held_dir)
            (root / "nested").symlink_to(outside_dir, target_is_directory=True)
        return relative

    monkeypatch.setattr(fileops, "checked_parent", replace_parent)
    status, envelope = invoke_main(root, saved.plan_id, capsys)

    assert status == 3, envelope
    assert error_code(envelope) == "PATH_OUTSIDE_ROOT"
    assert details(envelope) == {"path": "nested/edit.py", "reason": "changed_during_apply"}
    assert tree(root) == {"nested": str(outside_dir)}
    assert tree(held_dir) == tree(outside_dir) == {"edit.py": b"original"}


@pytest.mark.parametrize("phase", ["apply", "rollback"])
def test_replace_refuses_changed_contents_in_its_temporary_file(
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
    capsys: pytest.CaptureFixture[str],
    phase: str,
) -> None:
    root = tmp_path / "root"
    root.mkdir()
    write(root, "edit.py", b"original")
    saved = save(
        root,
        edits=[{"path": "edit.py", "new_content": "updated"}],
        base_hashes=base_hashes(root, "edit.py"),
    )
    write_all = FileOps.write_all
    count = 0

    def damage_contents(ops: FileOps, fd: int, content: bytes) -> None:
        nonlocal count
        write_all(ops, fd, content)
        count += 1
        if count == (1 if phase == "apply" else 2):
            (scratch,) = root.glob(".edit.py.sem-refactor-*.tmp")
            with scratch.open("r+b") as stream:
                stream.write(b"foreign contents")

    def fail_mark(*_args: object, **_kwargs: object) -> None:
        raise OSError("failed to record status")

    monkeypatch.setattr(FileOps, "write_all", damage_contents)
    if phase == "rollback":
        monkeypatch.setattr(state, "mark_applied", fail_mark)
    status, envelope = invoke_main(root, saved.plan_id, capsys)

    if phase == "apply":
        assert status == 3, envelope
        assert error_code(envelope) == "PATH_OUTSIDE_ROOT"
        assert details(envelope) == {"path": "edit.py", "reason": "changed_during_apply"}
        assert tree(root) == {"edit.py": b"original"}
    else:
        assert status == 6, envelope
        assert error_code(envelope) == "APPLY_FAILED_PARTIAL"
        assert details(envelope)["unrestored"] == [
            {"path": "edit.py", "reason": "changed_during_apply"}
        ]
        assert tree(root) == {"edit.py": b"updated"}
    assert json.loads(saved.path.read_text(encoding="utf-8"))["status"] == "ready"


@pytest.mark.parametrize("phase", ["edit", "restore_replaced"])
@pytest.mark.parametrize("change", ["mtime", "size"])
def test_replace_checks_temporary_immediately_before_replace(
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
    capsys: pytest.CaptureFixture[str],
    phase: str,
    change: str,
) -> None:
    root = tmp_path / "root"
    write(root, "edit.py", b"original")
    saved = save(
        root,
        edits=[{"path": "edit.py", "new_content": "updated"}],
        base_hashes=base_hashes(root, "edit.py"),
    )
    recheck_parent = FileOps.recheck_parent
    rollback_started = False
    injected = False

    def change_temporary(ops: FileOps, parent_fd: int, path: str) -> None:
        nonlocal injected
        # Reserving the temporary file also checks the parent, before the file exists.
        temporaries = list(root.glob(".edit.py.sem-refactor-*.tmp"))
        if (
            path == "edit.py"
            and temporaries
            and not injected
            and rollback_started == (phase == "restore_replaced")
        ):
            (temporary,) = temporaries
            before = temporary.stat()
            if change == "mtime":
                temporary.write_bytes(b"x" * before.st_size)
                os.utime(temporary, ns=(before.st_atime_ns, before.st_mtime_ns + 1_000_000_000))
            else:
                temporary.write_bytes(b"x" * (before.st_size + 1))
                os.utime(temporary, ns=(before.st_atime_ns, before.st_mtime_ns))
            after = temporary.stat()
            assert os.path.samestat(before, after)
            assert (before.st_size == after.st_size) == (change == "mtime")
            assert (before.st_mtime_ns == after.st_mtime_ns) == (change == "size")
            injected = True
        recheck_parent(ops, parent_fd, path)

    def fail_mark(*_args: object, **_kwargs: object) -> None:
        nonlocal rollback_started
        assert (root / "edit.py").read_bytes() == b"updated"
        rollback_started = True
        raise OSError("failed to record status")

    monkeypatch.setattr(FileOps, "recheck_parent", change_temporary)
    if phase == "restore_replaced":
        monkeypatch.setattr(state, "mark_applied", fail_mark)
    status, envelope = invoke_main(root, saved.plan_id, capsys)

    assert injected
    assert not list(root.glob(".edit.py.sem-refactor-*.tmp"))
    if phase == "edit":
        assert tree(root) == {"edit.py": b"original"}
        assert status == 3, envelope
        assert error_code(envelope) == "PATH_OUTSIDE_ROOT"
        assert details(envelope) == {"path": "edit.py", "reason": "changed_during_apply"}
    else:
        assert tree(root) == {"edit.py": b"updated"}
        assert status == 6, envelope
        assert error_code(envelope) == "APPLY_FAILED_PARTIAL"
        assert details(envelope)["unrestored"] == [
            {"path": "edit.py", "reason": "changed_during_apply"}
        ]


@pytest.mark.parametrize("phase", ["apply", "rollback"])
@pytest.mark.parametrize("change", ["size", "parent"])
def test_replace_refuses_temporary_changes_during_readback(
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
    capsys: pytest.CaptureFixture[str],
    phase: str,
    change: str,
) -> None:
    root = tmp_path / "root"
    root.mkdir()
    outside_dir = tmp_path / "outside"
    write(root, "nested/edit.py", b"original")
    saved = save(
        root,
        edits=[{"path": "nested/edit.py", "new_content": "updated"}],
        base_hashes=base_hashes(root, "nested/edit.py"),
    )
    read_file = FileOps.read_file
    restoring = False
    injected = False

    def fail_mark(*_args: object, **_kwargs: object) -> None:
        nonlocal restoring
        restoring = True
        raise OSError("failed to record status")

    def read_then_change(
        ops: FileOps, fd: int, leaf: str, rel: str, *, max_bytes: int = -1
    ) -> tuple[bytes, int] | None:
        nonlocal injected
        value = read_file(ops, fd, leaf, rel, max_bytes=max_bytes)
        if not injected and leaf.endswith(".tmp") and restoring == (phase == "rollback"):
            injected = True
            if change == "parent":
                (root / "nested").rename(outside_dir)
            else:
                with (root / rel).open("r+b") as stream:
                    stream.write(b"changed to a different size")
        return value

    monkeypatch.setattr(FileOps, "read_file", read_then_change)
    if phase == "rollback":
        monkeypatch.setattr(state, "mark_applied", fail_mark)
    status, envelope = invoke_main(root, saved.plan_id, capsys)

    assert injected
    if phase == "apply":
        assert status == 3, envelope
        assert error_code(envelope) == "PATH_OUTSIDE_ROOT"
        assert details(envelope) == {"path": "nested/edit.py", "reason": "changed_during_apply"}
        expected = b"original"
    else:
        assert status == 6, envelope
        assert error_code(envelope) == "APPLY_FAILED_PARTIAL"
        assert details(envelope)["unrestored"] == [
            {"path": "nested/edit.py", "reason": "changed_during_apply"}
        ]
        expected = b"updated"
    if change == "parent":
        assert tree(root) == {}
        assert tree(outside_dir) == {"edit.py": expected}
    else:
        assert tree(root) == {"nested": None, "nested/edit.py": expected}
        assert not outside_dir.exists()


def test_sigint_during_temporary_applied_state_creation_keeps_applied(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, capsys: pytest.CaptureFixture[str]
) -> None:
    root = tmp_path / "root"
    root.mkdir()
    write(root, "edit.py", b"original")
    saved = save(
        root,
        edits=[{"path": "edit.py", "new_content": "updated"}],
        base_hashes=base_hashes(root, "edit.py"),
    )
    mkstemp = tempfile.mkstemp
    injected = False

    def mkstemp_then_interrupt(*, dir: Path, prefix: str) -> tuple[int, str]:
        nonlocal injected
        created = mkstemp(dir=dir, prefix=prefix)
        if dir == saved.path.parent and prefix == ".plan-":
            injected = True
            signal.raise_signal(signal.SIGINT)
        return created

    monkeypatch.setattr(tempfile, "mkstemp", mkstemp_then_interrupt)
    status, envelope = invoke_main(root, saved.plan_id, capsys)

    assert injected
    assert status == 0, envelope
    assert envelope["ok"] is True
    assert tree(root) == {"edit.py": b"updated"}
    assert json.loads(saved.path.read_bytes())["status"] == "applied"
    assert list(saved.path.parent.glob(".plan-*")) == []


@pytest.mark.parametrize("phase", ["apply", "rollback"])
@pytest.mark.parametrize("replacement", ["file", "symlink"])
def test_replace_refuses_a_substituted_temporary_file(
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
    capsys: pytest.CaptureFixture[str],
    phase: str,
    replacement: str,
) -> None:
    root = tmp_path / "root"
    root.mkdir()
    payload = write(tmp_path, "payload", b"foreign")
    write(root, "edit.py", b"original")
    saved = save(
        root,
        edits=[{"path": "edit.py", "new_content": "updated"}],
        base_hashes=base_hashes(root, "edit.py"),
    )
    write_all = FileOps.write_all
    count = 0

    def substitute(self: FileOps, fd: int, content: bytes) -> None:
        nonlocal count
        write_all(self, fd, content)
        count += 1
        if count != (1 if phase == "apply" else 2):
            return
        (scratch,) = root.glob(".edit.py.sem-refactor-*.tmp")
        scratch.unlink()
        if replacement == "symlink":
            scratch.symlink_to(payload)
        else:
            scratch.write_bytes(b"foreign replacement")

    def fail_mark(*_args: object, **_kwargs: object) -> None:
        raise OSError("failed to record status")

    monkeypatch.setattr(FileOps, "write_all", substitute)
    if phase == "rollback":
        monkeypatch.setattr(state, "mark_applied", fail_mark)
    status, envelope = invoke_main(root, saved.plan_id, capsys)
    if phase == "apply":
        assert status == 3
        assert error_code(envelope) == "PATH_OUTSIDE_ROOT"
        assert details(envelope) == {"path": "edit.py", "reason": "changed_during_apply"}
        assert (root / "edit.py").read_bytes() == b"original"
    else:
        assert status == 6
        assert error_code(envelope) == "APPLY_FAILED_PARTIAL"
        assert details(envelope)["unrestored"] == [
            {"path": "edit.py", "reason": "changed_during_apply"}
        ]
        assert (root / "edit.py").read_bytes() == b"updated"
    assert not (root / "edit.py").is_symlink()
    (scratch,) = root.glob(".edit.py.sem-refactor-*.tmp")
    if replacement == "symlink":
        assert scratch.readlink() == payload
    else:
        assert scratch.read_bytes() == b"foreign replacement"
    assert payload.read_bytes() == b"foreign"
    assert json.loads(saved.path.read_text(encoding="utf-8"))["status"] == "ready"


@pytest.mark.parametrize("path", [".git", ".git/hooks", ".GIT", "link"])
def test_save_and_apply_reject_roots_in_git_metadata(tmp_path: Path, path: str) -> None:
    checkout = tmp_path / "checkout"
    write(checkout, ".git/hooks/guard", b"original")
    write(checkout, ".GIT/index", b"original")
    (checkout / "link").symlink_to(".git/hooks", target_is_directory=True)
    selected = checkout / path
    normal = save(checkout)
    before = tree(checkout)
    before_plans = list(normal.path.parent.parent.iterdir())

    with pytest.raises(SemRefactorError) as rejection:
        save(selected)
    assert rejection.value.code == "PATH_OUTSIDE_ROOT"
    assert rejection.value.details["reason"] == "git_directory"
    status, envelope = invoke(selected, normal.plan_id)
    assert status == 3
    assert error_code(envelope) == "PATH_OUTSIDE_ROOT"
    assert details(envelope)["reason"] == "git_directory"
    assert tree(checkout) == before
    assert list(normal.path.parent.parent.iterdir()) == before_plans
    assert json.loads(normal.path.read_text(encoding="utf-8"))["status"] == "ready"


@pytest.mark.parametrize("phase", ["save", "apply"])
def test_socket_source_is_a_stale_nonregular_file(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, phase: str
) -> None:
    root = tmp_path / "root"
    root.mkdir()
    monkeypatch.chdir(root)
    original = write(root, "source.py", b"original")
    plan = {"deletes": [{"path": "source.py"}], "base_hashes": base_hashes(root, "source.py")}
    saved = save(root, **plan) if phase == "apply" else None
    original.unlink()

    with socket.socket(socket.AF_UNIX) as listener:
        listener.bind("source.py")
        if saved is None:
            with pytest.raises(SemRefactorError) as rejection:
                save(root, **plan)
            assert rejection.value.code == "BACKEND_RACE"
            assert rejection.value.details == {"paths": ["source.py"]}
            assert not Path(os.environ["SEM_REFACTOR_STATE_DIR"]).exists()
        else:
            status, envelope = invoke(root, saved.plan_id)
            assert status == 3
            assert error_code(envelope) == "PLAN_STALE"
            assert details(envelope) == {"paths": ["source.py"]}
            assert json.loads(saved.path.read_text(encoding="utf-8"))["status"] == "ready"
        assert original.is_socket()

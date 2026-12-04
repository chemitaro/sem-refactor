import hashlib
import json
import stat
import subprocess
from pathlib import Path
from typing import cast

import pytest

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

import hashlib
import json
import os
import re
import subprocess
import sys
from datetime import UTC, datetime
from pathlib import Path
from typing import cast

import pytest

from sem_refactor import state
from sem_refactor.apply import apply_plan
from sem_refactor.changeplan import ChangePlan, check_sources, parse_change_plan
from sem_refactor.errors import SemRefactorError


def payload(**changes: object) -> dict[str, object]:
    return {
        "edits": [],
        "moves": [],
        "creates": [],
        "deletes": [],
        "base_hashes": {},
        "warnings": [],
        "conflicts": [],
        **changes,
    }


def save(root: Path, plan: object, **overrides: object) -> state.SavedPlan:
    return state.save_plan(
        root=root,
        plan=plan,
        language=overrides.get("language", "python"),
        operation=overrides.get("operation", "rename-symbol"),
        request=overrides.get("request", {"operation": "rename-symbol", "args": {}}),
        now=datetime(2026, 12, 4, 3, 0, tzinfo=UTC),
    )


def test_save_plan_removes_directory_when_identity_capture_fails(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    root = tmp_path / "root"
    root.mkdir()
    target = root / "a.py"
    target.write_bytes(b"original")
    plans = (tmp_path / "state" / "plans").resolve()
    identity = state.state_directory_identity

    def fail_new_plan(path: Path) -> tuple[int, int]:
        if path.parent == plans:
            assert path.is_dir()
            raise state.state_unwritable(path, OSError("cannot record plan directory identity"))
        return identity(path)

    monkeypatch.setattr(state, "state_directory_identity", fail_new_plan)
    with pytest.raises(SemRefactorError) as error:
        save(root, payload())

    assert error.value.code == "STATE_DIR_UNWRITABLE"
    assert error.value.exit_code == 4
    assert list(plans.iterdir()) == []
    assert list(root.iterdir()) == [target]
    assert target.read_bytes() == b"original"


def test_saves_normalized_plan_without_changing_target(tmp_path: Path) -> None:
    root = tmp_path / "root"
    root.mkdir()
    original = b"old\r\n"
    (root / ".source.py").write_bytes(original)
    plan = payload(
        edits=[{"path": ".source.py", "new_content": "新\r\n"}],
        base_hashes={".source.py": "sha256:" + hashlib.sha256(original).hexdigest()},
        warnings=[{"code": "warning", "message": "text", "path": ".source.py", "line": 1}],
    )
    saved = save(root, plan)
    state_dir = Path(os.environ["SEM_REFACTOR_STATE_DIR"])
    assert re.fullmatch(r"20261204T030000Z-[0-9a-f]{8}", saved.plan_id)
    assert saved.path == state_dir / "plans" / saved.plan_id / "plan.json"
    assert json.loads(saved.path.read_text(encoding="utf-8")) == {
        **plan,
        "engine": None,
        "leftover_patterns": [],
        "schema": "sem-refactor.changeplan/v1",
        "plan_id": saved.plan_id,
        "created_at": "2026-12-04T03:00:00Z",
        "root": str(root.resolve()),
        "language": "python",
        "operation": "rename-symbol",
        "request": {"operation": "rename-symbol", "args": {}},
        "status": "ready",
        "summary": {
            "files_changed": 1,
            "files_moved": 0,
            "files_created": 0,
            "files_deleted": 0,
            "warnings": plan["warnings"],
            "warnings_truncated": 0,
            "diff_path": None,
        },
    }
    assert [(path.name, path.read_bytes()) for path in root.iterdir()] == [(".source.py", original)]
    assert [path.name for path in saved.path.parent.iterdir()] == ["plan.json"]


def test_rejects_different_or_missing_source_bytes(tmp_path: Path) -> None:
    root = tmp_path / "root"
    root.mkdir()
    (root / "changed.py").write_bytes(b"later")
    (root / "folder.py").mkdir()
    paths = ["changed.py", "gone.py", "folder.py"]
    plan = payload(
        deletes=[{"path": path} for path in paths],
        base_hashes={path: "sha256:" + "a" * 64 for path in paths},
    )
    with pytest.raises(SemRefactorError) as error:
        save(root, plan)
    assert error.value.code == "BACKEND_RACE"
    assert error.value.details["paths"] == paths
    assert not Path(os.environ["SEM_REFACTOR_STATE_DIR"]).exists()


def test_save_rejects_request_root_mismatch(tmp_path: Path) -> None:
    root = tmp_path / "target"
    root.mkdir()
    request: dict[str, object] = {
        "operation": "rename-symbol",
        "args": {},
        "root": str(tmp_path / "previous"),
    }

    with pytest.raises(SemRefactorError) as error:
        save(root, payload(), request=request)

    assert error.value.code == "BACKEND_RACE"
    assert not (tmp_path / "state").exists()


def test_load_and_mark_applied(tmp_path: Path) -> None:
    root = tmp_path / "root"
    root.mkdir()
    saved = save(root, payload())
    state_dir = Path(os.environ["SEM_REFACTOR_STATE_DIR"])

    loaded = state.load_plan(state_dir, saved.plan_id, root=root.resolve())
    assert loaded.status == "ready"
    assert loaded.root == root.resolve()
    assert loaded.plan.pre_paths == ()
    before = json.loads(saved.path.read_text(encoding="utf-8"))
    state.mark_applied(
        loaded, root=root.resolve(), git_tops=(), now=datetime(2026, 12, 4, 4, 0, tzinfo=UTC)
    )
    assert json.loads(saved.path.read_text(encoding="utf-8")) == {
        **before,
        "status": "applied",
        "applied_at": "2026-12-04T04:00:00Z",
    }
    assert state.load_plan(state_dir, saved.plan_id).status == "applied"


@pytest.mark.parametrize(
    ("change", "code"),
    [
        ("malformed_json", "BACKEND_PROTOCOL_ERROR"),
        ("schema", "BACKEND_PROTOCOL_ERROR"),
        ("status", "BACKEND_PROTOCOL_ERROR"),
        ("summary", "BACKEND_PROTOCOL_ERROR"),
        ("request", "BACKEND_PROTOCOL_ERROR"),
        ("edits", "BACKEND_PROTOCOL_ERROR"),
        ("unknown_field", "BACKEND_PROTOCOL_ERROR"),
        ("absent", "PLAN_NOT_FOUND"),
        ("invalid_id", "INVALID_ARGUMENT"),
    ],
)
def test_load_rejects_invalid_records(tmp_path: Path, change: str, code: str) -> None:
    root = tmp_path / "root"
    root.mkdir()
    saved = save(root, payload())
    plan_id = saved.plan_id
    if change == "invalid_id":
        plan_id = "../plan.json"
    elif change == "absent":
        saved.path.unlink()
    elif change == "malformed_json":
        saved.path.write_text("not json", encoding="utf-8")
    else:
        data = json.loads(saved.path.read_text(encoding="utf-8"))
        data[change] = 42
        saved.path.write_text(json.dumps(data), encoding="utf-8")
    with pytest.raises(SemRefactorError) as error:
        state.load_plan(Path(os.environ["SEM_REFACTOR_STATE_DIR"]), plan_id)
    assert error.value.code == code


def test_state_directory_precedence(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.chdir(tmp_path)
    env = {
        "SEM_REFACTOR_STATE_DIR": "chosen",
        "XDG_STATE_HOME": str(tmp_path / "xdg"),
        "HOME": str(tmp_path / "env-home"),
    }
    assert state.resolve_state_dir(env) == tmp_path / "chosen"
    env["SEM_REFACTOR_STATE_DIR"] = ""
    assert state.resolve_state_dir(env) == tmp_path / "xdg/sem-refactor"
    env["XDG_STATE_HOME"] = "relative"
    assert state.resolve_state_dir(env) == tmp_path / "env-home/.local/state/sem-refactor"
    assert state.resolve_state_dir({}) == tmp_path / "home/.local/state/sem-refactor"


@pytest.mark.parametrize(
    "location",
    ["root", "worktree", "no_git", "link", "root_under_state", "plans_link", "root_case"],
)
def test_state_inside_target_is_refused(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, location: str
) -> None:
    worktree = tmp_path / "worktree"
    root = worktree / "root"
    root.mkdir(parents=True)
    state_dir = tmp_path / "state"

    if location == "root":
        state_dir = root / "inner"
    elif location in {"worktree", "no_git"}:
        (worktree / ".git").write_text("gitdir: unavailable\n", encoding="utf-8")
        state_dir = worktree / "inner"
        if location == "no_git":
            monkeypatch.setenv("PATH", str(tmp_path / "missing-bin"))
    elif location == "link":
        state_dir.symlink_to(root, target_is_directory=True)
        state_dir = state_dir / "inner"
    elif location == "root_under_state":
        state_dir.mkdir()
        root = state_dir / "plans"
        root.mkdir()
    elif location == "plans_link":
        state_dir.mkdir()
        (state_dir / "plans").symlink_to(root, target_is_directory=True)
    elif location == "root_case":
        upper = worktree / "ROOT"
        if not upper.is_dir():
            pytest.skip("Filesystem distinguishes case")
        state_dir = upper / "inner"

    monkeypatch.setenv("SEM_REFACTOR_STATE_DIR", str(state_dir))
    root_real = root.resolve()
    before = list(tmp_path.rglob("*"))
    with pytest.raises(SemRefactorError) as error:
        save(root, payload())
    assert error.value.code == "STATE_DIR_INSIDE_TARGET"
    assert error.value.details["root"] == str(root_real)
    assert list(tmp_path.rglob("*")) == before


def test_unwritable_state_directory(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> None:
    state_dir = tmp_path / "unwritable"
    state_dir.write_text("not a directory", encoding="utf-8")
    root = tmp_path / "root"
    root.mkdir()
    monkeypatch.setenv("SEM_REFACTOR_STATE_DIR", str(state_dir))
    with pytest.raises(SemRefactorError) as error:
        save(root, payload())
    assert error.value.code == "STATE_DIR_UNWRITABLE"
    assert error.value.details["path"] == str(state_dir)
    assert isinstance(error.value.details["errno"], int)
    assert list(root.iterdir()) == []


@pytest.mark.parametrize(
    "overrides",
    [
        {"language": "other"},
        {"operation": "doctor"},
        {"request": {}},
        {"request": {"operation": "rename-symbol"}},
        {"request": {"operation": "move-symbol", "args": {}}},
        {
            "operation": "move-file",
            "request": {"operation": "move-file", "args": {"from": 1, "to": "dst"}},
        },
        {
            "operation": "move-file",
            "request": {"operation": "move-file", "args": {"from": "src", "to": 1}},
        },
    ],
)
def test_save_rejects_invalid_request(tmp_path: Path, overrides: dict[str, object]) -> None:
    root = tmp_path / "root"
    root.mkdir()
    with pytest.raises(SemRefactorError) as error:
        save(root, payload(), **overrides)
    assert error.value.code == "BACKEND_PROTOCOL_ERROR"
    assert not Path(os.environ["SEM_REFACTOR_STATE_DIR"]).exists()


@pytest.mark.parametrize(
    ("path", "reason"),
    [
        ("/abs", "absolute"),
        ("../x", "parent_reference"),
        ("./a", "not_normalized"),
        ("a//b", "not_normalized"),
        ("a/", "not_normalized"),
        ("a\\b", "not_normalized"),
        ("a\x00", "not_normalized"),
        (".git/x", "git_directory"),
        ("sub/.GIT/x", "git_directory"),
        ("metadata/config", "git_directory"),
        ("outside/x", "outside_root"),
    ],
)
def test_save_rejects_unsafe_paths(tmp_path: Path, path: str, reason: str) -> None:
    root = tmp_path / "root"
    root.mkdir()
    (root / ".git").mkdir()
    (root / "metadata").symlink_to(".git", target_is_directory=True)
    (root / "outside").symlink_to(tmp_path, target_is_directory=True)
    invalid = payload(creates=[{"path": path, "content": ""}])

    with pytest.raises(SemRefactorError) as error:
        save(root, invalid)
    assert error.value.code == "PATH_OUTSIDE_ROOT"
    assert error.value.details == {"path": path, "reason": reason}
    assert not Path(os.environ["SEM_REFACTOR_STATE_DIR"]).exists()


def test_save_rejects_link_source(tmp_path: Path) -> None:
    root = tmp_path / "root"
    root.mkdir()
    (root / "alias").symlink_to("missing")
    invalid = payload(deletes=[{"path": "alias"}], base_hashes={"alias": "sha256:" + "a" * 64})
    with pytest.raises(SemRefactorError) as error:
        save(root, invalid)
    assert error.value.code == "PATH_IS_SYMLINK"
    assert not Path(os.environ["SEM_REFACTOR_STATE_DIR"]).exists()


@pytest.mark.parametrize(
    ("destination", "code", "details"),
    [
        (
            "../elsewhere",
            "PATH_OUTSIDE_ROOT",
            {"path": "../elsewhere", "reason": "parent_reference"},
        ),
        (
            "present",
            "PLAN_CONFLICT",
            {"conflicts": [{"path": "present", "reason": "request_destination_exists"}]},
        ),
    ],
)
def test_save_checks_move_file_request_destination(
    tmp_path: Path, destination: str, code: str, details: dict[str, object]
) -> None:
    root = tmp_path / "root"
    root.mkdir()
    (root / "source").mkdir()
    (root / "present").mkdir()
    with pytest.raises(SemRefactorError) as error:
        save(
            root,
            payload(),
            operation="move-file",
            request={"operation": "move-file", "args": {"from": "source", "to": destination}},
        )
    assert error.value.code == code
    assert error.value.details == details
    assert not Path(os.environ["SEM_REFACTOR_STATE_DIR"]).exists()


def test_save_accepts_file_case_rename_and_refuses_directory_case_rename(tmp_path: Path) -> None:
    root = tmp_path / "root"
    root.mkdir()
    (root / "folder").mkdir()
    (root / "source.py").touch()
    if not (root / "SOURCE.py").exists():
        pytest.skip("Filesystem distinguishes case")

    with pytest.raises(SemRefactorError) as error:
        save(
            root,
            payload(),
            operation="move-file",
            request={"operation": "move-file", "args": {"from": "folder", "to": "Folder"}},
        )
    assert error.value.code == "PLAN_CONFLICT"
    assert error.value.details == {
        "conflicts": [{"path": "Folder", "reason": "case_only_directory_rename"}]
    }

    plan = payload(
        moves=[{"from": "source.py", "to": "Source.py"}],
        base_hashes={"source.py": "sha256:" + hashlib.sha256(b"").hexdigest()},
    )
    saved = save(
        root,
        plan,
        operation="move-file",
        request={"operation": "move-file", "args": {"from": "source.py", "to": "Source.py"}},
    )
    assert saved.path.is_file()
    assert (root / "source.py").is_file()


@pytest.mark.parametrize(
    ("changes", "code", "reason"),
    [
        ({"extra": True}, "BACKEND_PROTOCOL_ERROR", None),
        (
            {
                "edits": [{"path": "existing", "new_content": ""}],
                "deletes": [{"path": "existing"}],
            },
            "BACKEND_PROTOCOL_ERROR",
            None,
        ),
        (
            {
                "moves": [{"from": "existing", "to": "new"}],
                "deletes": [{"path": "existing"}],
            },
            "BACKEND_PROTOCOL_ERROR",
            None,
        ),
        (
            {
                "deletes": [{"path": "actual/x"}, {"path": "alias/x"}],
                "base_hashes": {
                    "actual/x": "sha256:" + hashlib.sha256(b"").hexdigest(),
                    "alias/x": "sha256:" + hashlib.sha256(b"").hexdigest(),
                },
            },
            "BACKEND_PROTOCOL_ERROR",
            None,
        ),
        (
            {
                "deletes": [{"path": "existing"}],
                "base_hashes": {"new": "sha256:" + hashlib.sha256(b"").hexdigest()},
            },
            "BACKEND_PROTOCOL_ERROR",
            None,
        ),
        (
            {"creates": [{"path": "new", "content": ""}, {"path": "new", "content": ""}]},
            "BACKEND_PROTOCOL_ERROR",
            None,
        ),
        (
            {
                "creates": [
                    {"path": "actual/new", "content": ""},
                    {"path": "alias/new", "content": ""},
                ]
            },
            "PLAN_CONFLICT",
            "duplicate_destination",
        ),
        ({"creates": [{"path": "existing", "content": ""}]}, "PLAN_CONFLICT", "destination_exists"),
        (
            {"creates": [{"path": "existing/sub", "content": ""}]},
            "PLAN_CONFLICT",
            "destination_exists",
        ),
        (
            {"creates": [{"path": "new", "content": ""}, {"path": "new/sub", "content": ""}]},
            "PLAN_CONFLICT",
            "destination_is_directory_of_other",
        ),
        ({"conflicts": [{"path": "src"}]}, "PLAN_CONFLICT", "backend_conflict"),
    ],
)
def test_save_does_not_store_malformed_or_conflicting_plans(
    tmp_path: Path, changes: dict[str, object], code: str, reason: str | None
) -> None:
    root = tmp_path / "root"
    root.mkdir()
    (root / "actual").mkdir()
    (root / "actual/x").touch()
    (root / "alias").symlink_to("actual", target_is_directory=True)
    (root / "existing").touch()
    first = save(root, payload())
    plans_dir = first.path.parent.parent

    with pytest.raises(SemRefactorError) as error:
        save(root, payload(**changes))
    assert error.value.code == code
    if reason is not None:
        (conflict,) = cast(list[dict[str, object]], error.value.details["conflicts"])
        assert conflict["reason"] == reason
    assert list(plans_dir.iterdir()) == [first.path.parent]


def test_save_refuses_hardlink_destination(tmp_path: Path) -> None:
    root = tmp_path / "root"
    root.mkdir()
    (root / "a.py").touch()
    (root / "b.py").hardlink_to(root / "a.py")
    plan = payload(
        moves=[{"from": "a.py", "to": "b.py"}],
        base_hashes={"a.py": "sha256:" + hashlib.sha256(b"").hexdigest()},
    )
    with pytest.raises(SemRefactorError) as error:
        save(root, plan)
    assert error.value.code == "PLAN_CONFLICT"
    assert error.value.details == {"conflicts": [{"path": "b.py", "reason": "destination_exists"}]}
    assert not Path(os.environ["SEM_REFACTOR_STATE_DIR"]).exists()


def test_save_detects_case_collisions_and_accepts_existing_parent_alias(tmp_path: Path) -> None:
    root = tmp_path / "root"
    root.mkdir()
    (root / "pkg").mkdir()
    (root / "a.py").touch()
    if not (root / "PKG").is_dir():
        pytest.skip("Filesystem distinguishes case")
    saved = save(
        root,
        payload(
            moves=[{"from": "a.py", "to": "PKG/b.py"}],
            base_hashes={"a.py": "sha256:" + hashlib.sha256(b"").hexdigest()},
        ),
    )
    plans_dir = saved.path.parent.parent
    conflicting = payload(
        creates=[{"path": "pkg/new.py", "content": ""}, {"path": "PKG/NEW.py", "content": ""}]
    )
    with pytest.raises(SemRefactorError) as error:
        save(root, conflicting)
    assert error.value.code == "PLAN_CONFLICT"
    assert error.value.details == {
        "conflicts": [{"path": "PKG/NEW.py", "reason": "duplicate_destination"}]
    }
    assert list(plans_dir.iterdir()) == [saved.path.parent]


@pytest.mark.parametrize("next_destination", ["a.py", "c.py"], ids=["swap", "chain"])
def test_save_rejects_moves_into_another_move_source(tmp_path: Path, next_destination: str) -> None:
    root = tmp_path / "root"
    root.mkdir()
    (root / "a.py").touch()
    (root / "b.py").touch()
    current_hash = "sha256:" + hashlib.sha256(b"").hexdigest()
    first = save(root, payload())
    moves = payload(
        moves=[{"from": "a.py", "to": "b.py"}, {"from": "b.py", "to": next_destination}],
        base_hashes={"a.py": current_hash, "b.py": current_hash},
    )
    with pytest.raises(SemRefactorError) as error:
        save(root, moves)
    assert error.value.code == "PLAN_CONFLICT"
    assert error.value.details == {"conflicts": [{"path": "b.py", "reason": "destination_exists"}]}
    assert list(first.path.parent.parent.iterdir()) == [first.path.parent]


@pytest.mark.parametrize("replacement", ["symlink", "file", "none"])
@pytest.mark.parametrize("entry", ["save", "validate", "apply"])
def test_prevalidation_reads_within_checked_root(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, replacement: str, entry: str
) -> None:
    root = tmp_path.resolve() / "root"
    parent = root / "pkg"
    parent.mkdir(parents=True)
    outside = tmp_path / "outside"
    outside.mkdir()
    original = b"old\n"
    (parent / "a.py").write_bytes(original)
    (outside / "a.py").write_bytes(original)
    plan = payload(
        deletes=[{"path": "pkg/a.py"}],
        base_hashes={"pkg/a.py": "sha256:" + hashlib.sha256(original).hexdigest()},
    )
    saved = save(root, plan) if entry == "apply" else None

    def replace_after_check(
        checked_root: Path, candidate: ChangePlan, *, git_tops: tuple[Path, ...]
    ) -> None:
        check_sources(checked_root, candidate, git_tops=git_tops)
        if replacement != "none":
            parent.rename(root / "original")
        if replacement == "symlink":
            parent.symlink_to(outside, target_is_directory=True)
        elif replacement == "file":
            parent.write_bytes(b"replacement")

    monkeypatch.setattr(state, "check_sources", replace_after_check)

    def run() -> None:
        if entry == "save":
            save(root, plan)
        elif saved is not None:
            apply_plan(root, saved.plan_id)
        else:
            state.validate_plan(root, (), parse_change_plan(plan), None, stale_code="PLAN_STALE")

    if replacement == "none":
        run()
        return

    with pytest.raises(SemRefactorError) as error:
        run()
    if replacement == "symlink":
        assert error.value.code == "PATH_OUTSIDE_ROOT"
        assert error.value.details["reason"] in ("outside_root", "changed_during_apply")
        assert parent.is_symlink()
    else:
        assert error.value.code == ("BACKEND_RACE" if entry == "save" else "PLAN_STALE")
        assert parent.read_bytes() == b"replacement"
    assert (root / "original" / "a.py").read_bytes() == original
    assert (outside / "a.py").read_bytes() == original
    if saved is None:
        assert not (state.resolve_state_dir() / "plans").exists()
    else:
        assert json.loads(saved.path.read_bytes())["status"] == "ready"


@pytest.mark.parametrize("replacement", ["fifo", "symlink"])
def test_apply_rejects_non_regular_plan(tmp_path: Path, replacement: str) -> None:
    root = tmp_path / "root"
    root.mkdir()
    original = b"old\n"
    source = root / "a.py"
    source.write_bytes(original)
    saved = save(
        root,
        payload(
            deletes=[{"path": "a.py"}],
            base_hashes={"a.py": "sha256:" + hashlib.sha256(original).hexdigest()},
        ),
    )
    outside = tmp_path / "outside.json"
    outside.write_bytes(saved.path.read_bytes())
    saved.path.unlink()
    if replacement == "fifo":
        os.mkfifo(saved.path)
    else:
        saved.path.symlink_to(outside)

    result = subprocess.run(
        [
            sys.executable,
            "-m",
            "sem_refactor",
            "apply",
            "--root",
            str(root),
            "--plan",
            saved.plan_id,
        ],
        capture_output=True,
        timeout=3,
        check=False,
    )

    assert result.returncode == 4, result.stdout
    error = json.loads(result.stdout)["error"]
    assert error["code"] == "BACKEND_PROTOCOL_ERROR"
    assert error["details"]["field"] == "plan"
    assert [(path.name, path.read_bytes()) for path in root.iterdir()] == [("a.py", original)]


@pytest.mark.parametrize("size", [20, 21])
def test_saved_summary_limits_backend_warnings(tmp_path: Path, size: int) -> None:
    root = tmp_path / "root"
    root.mkdir()
    warnings = [{"code": "backend", "message": f"warning {index}"} for index in range(size)]

    saved = save(root, payload(warnings=warnings))
    data = json.loads(saved.path.read_bytes())
    assert data["summary"] == {
        "files_changed": 0,
        "files_moved": 0,
        "files_created": 0,
        "files_deleted": 0,
        "warnings": warnings[:20],
        "warnings_truncated": size - 20,
        "diff_path": None,
    }
    assert data["warnings"] == warnings
    assert (
        state.load_plan(state.resolve_state_dir(), saved.plan_id).data["summary"] == data["summary"]
    )


@pytest.mark.parametrize(
    ("extra", "field"),
    [
        ({}, None),
        ({"warnings": [False]}, "summary.warnings"),
        ({"warnings_truncated": -1}, "summary.warnings_truncated"),
        ({"warnings_truncated": True}, "summary.warnings_truncated"),
        ({"diff_path": []}, "summary.diff_path"),
    ],
)
def test_load_summary_compatibility(
    tmp_path: Path, extra: dict[str, object], field: str | None
) -> None:
    root = tmp_path / "root"
    root.mkdir()
    saved = save(root, payload())
    data = json.loads(saved.path.read_bytes())
    summary = {
        "files_changed": 0,
        "files_moved": 0,
        "files_created": 0,
        "files_deleted": 0,
        **extra,
    }
    data["summary"] = summary
    saved.path.write_text(json.dumps(data), encoding="utf-8")

    if field is None:
        assert state.load_plan(state.resolve_state_dir(), saved.plan_id).data["summary"] == summary
    else:
        with pytest.raises(SemRefactorError) as error:
            state.load_plan(state.resolve_state_dir(), saved.plan_id)
        assert error.value.code == "BACKEND_PROTOCOL_ERROR"
        assert error.value.details["field"] == field

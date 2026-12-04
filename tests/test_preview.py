import errno
import hashlib
import json
import os
import signal
import subprocess
import tempfile
from pathlib import Path
from typing import Any
from unittest.mock import patch

import pytest
from fake_backend import command_for
from test_state import payload

from sem_refactor import backend, cli, state
from sem_refactor.changeplan import parse_change_plan
from sem_refactor.errors import SemRefactorError
from sem_refactor.fileops import PreContent


def mixed_diff_plan() -> tuple[dict[str, object], dict[str, PreContent], bytes]:
    contents = {
        "body.py": PreContent(b"old\r\nold\x0csame\rvalue", 0o644),
        "move.py": PreContent(b"move\n", 0o644),
        "rename.py": PreContent(b"old\n", 0o644),
        "run.py": PreContent(b"run", 0o755),
        "z.bin": PreContent(b"\xff", 0o644),
    }
    plan = payload(
        edits=[
            {"path": "rename.py", "new_content": "new\n"},
            {"path": "body.py", "new_content": "new\r\nnew\x0csame\rvalue"},
        ],
        moves=[{"from": "rename.py", "to": "renamed.py"}, {"from": "move.py", "to": "moved.py"}],
        creates=[{"path": "new.py", "content": "created\n"}, {"path": "empty.py", "content": ""}],
        deletes=[{"path": "z.bin"}, {"path": "run.py"}],
        base_hashes={
            path: "sha256:" + hashlib.sha256(before.data).hexdigest()
            for path, before in contents.items()
        },
    )
    expected = (
        b"diff --git a/body.py b/body.py\n--- a/body.py\n+++ b/body.py\n"
        b"@@ -1,2 +1,2 @@\n-old\r\n-old\x0csame\rvalue\n\\ No newline at end of file\n"
        b"+new\r\n+new\x0csame\rvalue\n\\ No newline at end of file\n"
        b"diff --git a/move.py b/moved.py\nrename from move.py\nrename to moved.py\n"
        b"diff --git a/rename.py b/renamed.py\nrename from rename.py\nrename to renamed.py\n"
        b"--- a/rename.py\n+++ b/renamed.py\n@@ -1 +1 @@\n-old\n+new\n"
        b"diff --git a/empty.py b/empty.py\nnew file mode 100644\n--- /dev/null\n+++ b/empty.py\n"
        b"diff --git a/new.py b/new.py\nnew file mode 100644\n--- /dev/null\n+++ b/new.py\n"
        b"@@ -0,0 +1 @@\n+created\n"
        b"diff --git a/run.py b/run.py\ndeleted file mode 100755\n--- a/run.py\n+++ /dev/null\n"
        b"@@ -1 +0,0 @@\n-run\n\\ No newline at end of file\n"
        b"diff --git a/z.bin b/z.bin\ndeleted file mode 100644\n--- a/z.bin\n+++ /dev/null\n"
        b"Binary files a/z.bin and b/z.bin differ\n"
    )
    return plan, contents, expected


def test_render_diff_mixed_changes() -> None:
    from sem_refactor.preview import render_diff

    plan, contents, expected = mixed_diff_plan()
    assert render_diff(parse_change_plan(plan), contents) == expected


def test_save_preview_writes_verified_diff(tmp_path: Path) -> None:
    from sem_refactor.state import save_plan

    root = tmp_path / "target"
    root.mkdir()
    plan, contents, expected = mixed_diff_plan()
    for path, content in contents.items():
        source = root / path
        source.write_bytes(content.data)
        source.chmod(content.mode)
    saved = save_plan(
        root=root,
        plan=plan,
        language="python",
        operation="rename-symbol",
        request={"operation": "rename-symbol", "args": {}},
        preview=True,
    )
    assert saved.path.with_name("diff.patch").read_bytes() == expected
    assert saved.summary["diff_path"] == str(saved.path.with_name("diff.patch"))


def isolated_git_environment(tmp_path: Path) -> dict[str, str]:
    return {
        "PATH": os.environ.get("PATH", os.defpath),
        "HOME": str(tmp_path / "home"),
        "GIT_CONFIG_NOSYSTEM": "1",
        "GIT_CONFIG_GLOBAL": os.devnull,
        "LC_ALL": "C",
    }


def run_git(root: Path, environment: dict[str, str], *args: str) -> bytes:
    return subprocess.run(
        ["git", *args], cwd=root, env=environment, check=True, capture_output=True
    ).stdout


@pytest.mark.parametrize(
    "name",
    ["plain.py", "a b.py", "line\nbreak.py", "a\tb.py", "a\x01b.py", 'a"b.py', "a\x7fb.py", "é.py"],
)
def test_git_quote_matches_git_path_headers(tmp_path: Path, name: str) -> None:
    from sem_refactor import preview

    target = tmp_path / "target"
    target.mkdir()
    try:
        (target / name).write_bytes(b"added\n")
    except OSError:
        pytest.skip("filesystem does not accept the test filename")
    environment = isolated_git_environment(tmp_path)
    run_git(target, environment, "init", "-q")
    run_git(target, environment, "add", "--", name)
    tracked = run_git(target, environment, "ls-files").decode().removesuffix("\n")
    patch = run_git(target, environment, "diff", "--cached").decode()
    added = next(line[4:] for line in patch.split("\n") if line.startswith("+++ "))

    assert preview.git_quote(name) == tracked
    assert preview.git_quote(f"b/{name}") == added.removesuffix("\t")


def test_preview_patch_applies_paths_with_special_characters(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    from sem_refactor.preview import preview

    target = tmp_path / "target"
    copy = tmp_path / "copy"
    target.mkdir()
    copy.mkdir()
    before = {
        "edit space.py": b"old edit\n",
        "rename\nsource.py": b"keep me\n",
        'edit"source.py': b"old rename\n",
        "delete\tfile.py": b"remove me\n",
    }
    after = {
        "edit space.py": b"new edit\n",
        "rename\tdestination.py": b"keep me\n",
        "edit é.py": b"new rename\n",
        "create\nfile.py": b"added\n",
    }
    for name, content in before.items():
        (target / name).write_bytes(content)
        (copy / name).write_bytes(content)
    environment = isolated_git_environment(tmp_path)
    run_git(copy, environment, "init", "-q")
    plan = payload(
        base_hashes={
            name: "sha256:" + hashlib.sha256(content).hexdigest()
            for name, content in before.items()
        },
        edits=[
            {"path": "edit space.py", "new_content": "new edit\n"},
            {"path": 'edit"source.py', "new_content": "new rename\n"},
        ],
        moves=[
            {"from": "rename\nsource.py", "to": "rename\tdestination.py"},
            {"from": 'edit"source.py', "to": "edit é.py"},
        ],
        creates=[{"path": "create\nfile.py", "content": "added\n"}],
        deletes=[{"path": "delete\tfile.py"}],
    )
    install_fake(tmp_path, monkeypatch, plan)
    with patch.dict(os.environ, environment, clear=True):
        result = preview(
            operation="rename-symbol",
            root=target,
            args_raw={"file": "edit space.py", "symbol": "old", "to": "new"},
            language_explicit="python",
            options_raw={},
            timeout=5,
            env={"SEM_REFACTOR_STATE_DIR": str(tmp_path / "state")},
        )
    diff = Path(str(result["diff_path"]))
    run_git(copy, environment, "apply", "--check", str(diff))
    run_git(copy, environment, "apply", str(diff))

    assert {p.name: p.read_bytes() for p in copy.iterdir() if p.name != ".git"} == after
    assert snapshot(target) == before
    diff_bytes = diff.read_bytes()
    assert b"--- a/edit space.py\t\n+++ b/edit space.py\t\n" in diff_bytes
    assert b'+++ "b/edit \\303\\251.py"\t\n' in diff_bytes


@pytest.mark.parametrize(
    ("operation", "argv", "args"),
    [
        (
            "move-file",
            ["--from", "./pkg//a.py", "--to", "pkg/b.py/"],
            {"from": "pkg/a.py", "to": "pkg/b.py"},
        ),
        (
            "move-symbol",
            ["--from", "pkg/a.py", "--symbol", "a", "--to", "pkg/c.py"],
            {"from": "pkg/a.py", "symbol": "a", "to": "pkg/c.py"},
        ),
        (
            "rename-symbol",
            ["--file", "pkg/a.py", "--symbol", "a", "--to", "b"],
            {"file": "pkg/a.py", "symbol": "a", "new_name": "b"},
        ),
    ],
)
def test_cli_preview_and_apply(
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
    capsys: pytest.CaptureFixture[str],
    operation: str,
    argv: list[str],
    args: dict[str, str],
) -> None:
    root = tmp_path / "target"
    (root / "pkg").mkdir(parents=True)
    source = root / "pkg" / "a.py"
    source.write_bytes(b"a\n")
    (root / ".keep").write_bytes(b"hidden\n")
    before = snapshot(root)
    plan = payload(
        base_hashes={"pkg/a.py": "sha256:" + hashlib.sha256(b"a\n").hexdigest()},
        moves=[{"from": "pkg/a.py", "to": "pkg/b.py"}] if operation == "move-file" else [],
        edits=[{"path": "pkg/a.py", "new_content": "b\n"}] if operation != "move-file" else [],
        warnings=[{"code": "NOTE", "message": "backend warning"}],
    )
    observation = install_fake(tmp_path, monkeypatch, plan)
    status, envelope = invoke(
        capsys,
        operation,
        "--root",
        str(root),
        *argv,
        "--source-root",
        "./src",
        "--source-root",
        "./lib",
        "--python-venv",
        "./.venv",
        "--json",
    )

    assert status == 0, envelope
    assert envelope["command"] == operation
    assert envelope["ok"] is True
    result = envelope["result"]
    plan_id = result["plan_id"]
    directory = tmp_path / "state" / "plans" / plan_id
    diff = directory / "diff.patch"
    saved = json.loads((directory / "plan.json").read_bytes())
    assert {path.name for path in directory.iterdir()} == {"plan.json", "diff.patch"}
    assert diff.is_absolute() and diff.read_bytes().startswith(b"diff --git")
    assert result == {
        "plan_id": plan_id,
        "operation": operation,
        "language": "python",
        "files_changed": int(operation != "move-file"),
        "files_moved": int(operation == "move-file"),
        "files_created": 0,
        "files_deleted": 0,
        "warnings": plan["warnings"],
        "warnings_truncated": 0,
        "diff_path": str(diff),
    }
    assert saved["summary"] == {
        k: v for k, v in result.items() if k not in {"operation", "language", "plan_id"}
    }
    seen = json.loads(observation.read_bytes())["request"]
    assert saved["request"] == seen
    assert seen["args"] == args
    assert seen["options"] == {"source_roots": ["./src", "./lib"], "python_venv": "./.venv"}
    assert snapshot(root) == before

    if operation == "move-file":
        status, envelope = invoke(capsys, "apply", "--root", str(root), "--plan", plan_id)
        assert status == 0, envelope
        assert not source.exists()
        assert source.with_name("b.py").read_bytes() == b"a\n"


def snapshot(root: Path) -> dict[str, bytes | None]:
    return {
        path.relative_to(root).as_posix(): path.read_bytes() if path.is_file() else None
        for path in root.rglob("*")
    }


def install_fake(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, plan: object, *, language: str = "python"
) -> Path:
    directory = tmp_path / "fake"
    command = command_for(
        directory,
        response={"protocol": "sem-refactor.backend/v1", "ok": True, "plan": plan},
        stderr="backend diagnostics",
    )
    monkeypatch.setitem(backend.LAUNCHERS, language, lambda: command)
    return directory / "observation.json"


def invoke(capsys: pytest.CaptureFixture[str], *argv: str) -> tuple[int, dict[str, Any]]:
    status = cli.main(argv)
    captured = capsys.readouterr()
    assert captured.err == ""
    return status, json.loads(captured.out)


@pytest.mark.parametrize(
    ("operation", "argv", "code"),
    [
        ("move-file", ["--from", "leaf.py", "--to", "b.py"], "PATH_IS_SYMLINK"),
        ("move-file", ["--from", "a.py", "--to", "leaf.py"], "PATH_IS_SYMLINK"),
        ("move-symbol", ["--from", "a.py", "--symbol", "a", "--to", "leaf.py"], "PATH_IS_SYMLINK"),
        ("rename-symbol", ["--file", "leaf.py", "--symbol", "a", "--to", "b"], "PATH_IS_SYMLINK"),
        ("move-file", ["--from", "a.ext", "--to", "b.py"], "LANGUAGE_AMBIGUOUS"),
        (
            "move-file",
            ["--from", "a.py", "--to", "b.py", "--tsconfig", "ts.json"],
            "INVALID_ARGUMENT",
        ),
        (
            "move-file",
            ["--from", "a.py", "--to", "b.py", "--language", "typescript", "--python-venv", "venv"],
            "INVALID_ARGUMENT",
        ),
    ],
)
def test_invalid_preview_never_starts_backend(
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
    capsys: pytest.CaptureFixture[str],
    operation: str,
    argv: list[str],
    code: str,
) -> None:
    root = tmp_path / "target"
    root.mkdir()
    outside = tmp_path / "outside.py"
    outside.touch()
    (root / "leaf.py").symlink_to(outside)
    observation = install_fake(tmp_path, monkeypatch, payload())
    monkeypatch.setitem(backend.LAUNCHERS, "typescript", backend.LAUNCHERS["python"])
    status, envelope = invoke(capsys, operation, "--root", str(root), *argv)
    assert status == {"PATH_IS_SYMLINK": 3, "LANGUAGE_AMBIGUOUS": 2, "INVALID_ARGUMENT": 2}[code]
    assert envelope["command"] == operation
    assert envelope["error"]["code"] == code
    assert not observation.exists()
    assert not (tmp_path / "state").exists()


@pytest.mark.parametrize(
    ("kind", "code"),
    [
        ("exists", "PLAN_CONFLICT"),
        ("duplicate_destination", "PLAN_CONFLICT"),
        ("reported_conflict", "PLAN_CONFLICT"),
        ("stale", "BACKEND_RACE"),
        ("outside_root", "PATH_OUTSIDE_ROOT"),
        ("bad_plan", "BACKEND_PROTOCOL_ERROR"),
        ("state_inside_target", "STATE_DIR_INSIDE_TARGET"),
    ],
)
def test_preview_rejects_unsafe_plans_without_saving(
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
    capsys: pytest.CaptureFixture[str],
    kind: str,
    code: str,
) -> None:
    root = tmp_path / "target"
    root.mkdir()
    (root / "a.py").write_bytes(b"a\n")
    if kind == "exists":
        (root / "b.py").write_bytes(b"other\n")
    if kind == "state_inside_target":
        monkeypatch.setenv("SEM_REFACTOR_STATE_DIR", str(root / "state"))
    before = snapshot(root)
    plan = payload()
    sha = "sha256:" + hashlib.sha256(b"a\n").hexdigest()
    if kind == "stale":
        plan = payload(
            edits=[{"path": "a.py", "new_content": "b\n"}],
            base_hashes={"a.py": "sha256:" + "0" * 64},
        )
    elif kind == "reported_conflict":
        plan = payload(conflicts=[{"code": "conflict", "message": "conflict"}])
    elif kind == "duplicate_destination":
        plan = payload(
            moves=[{"from": "a.py", "to": "b.py"}],
            creates=[{"path": "b.py", "content": "duplicate"}],
            base_hashes={"a.py": sha},
        )
    elif kind == "outside_root":
        plan = payload(creates=[{"path": "../b.py", "content": "outside"}])
    elif kind == "bad_plan":
        del plan["base_hashes"]
    observation = install_fake(tmp_path, monkeypatch, plan)
    status, envelope = invoke(
        capsys, "move-file", "--root", str(root), "--from", "a.py", "--to", "b.py"
    )
    assert status == (4 if code.startswith("BACKEND") else 3)
    error = envelope["error"]
    assert error["code"] == code
    if code == "PLAN_CONFLICT":
        assert error["details"]["conflicts"]
    if code.startswith("BACKEND"):
        assert error["details"]["backend"] == {
            "language": "python",
            "stderr_tail": "backend diagnostics",
            "returncode": 0,
        }
    assert observation.exists() == (kind != "state_inside_target")
    assert not (tmp_path / "state" / "plans").exists()
    assert not list(tmp_path.rglob("diff.patch"))
    assert snapshot(root) == before


def test_preview_rejects_request_root_mismatch_after_backend(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, capsys: pytest.CaptureFixture[str]
) -> None:
    parent = tmp_path / "original"
    root = parent / "target"
    replacement = tmp_path / "replacement"
    for directory in (root, replacement / "target"):
        directory.mkdir(parents=True)
        (directory / "a.py").write_text("original\n", encoding="utf-8")
    observation = install_fake(tmp_path, monkeypatch, payload())
    run_backend = backend.run_backend

    def replace_parent_after_backend(**kwargs: Any) -> backend.BackendReply:
        reply = run_backend(**kwargs)
        parent.rename(tmp_path / "moved")
        parent.symlink_to(replacement, target_is_directory=True)
        return reply

    monkeypatch.setattr(backend, "run_backend", replace_parent_after_backend)
    status, envelope = invoke(
        capsys, "move-file", "--root", str(root), "--from", "a.py", "--to", "b.py"
    )

    assert observation.exists()
    assert status == 4
    assert envelope["error"]["code"] == "BACKEND_RACE"
    assert envelope["error"]["details"]["backend"] == {
        "language": "python",
        "stderr_tail": "backend diagnostics",
        "returncode": 0,
    }
    assert not (tmp_path / "state" / "plans").exists()


def test_save_plan_preserves_replacement_directory_on_failure(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    root = tmp_path / "target"
    root.mkdir()
    plans = (tmp_path / "state" / "plans").resolve()
    moved = tmp_path / "original-plan"
    failure = state.state_unwritable(plans, OSError(errno.EIO, "injected write error"))

    def replace_directory_and_fail(
        path: Path, _data: bytes, _root: Path, _git_tops: tuple[Path, ...]
    ) -> None:
        directory = path.parent
        assert directory.parent == plans
        directory.rename(moved)
        directory.mkdir()
        (directory / "keep").write_bytes(b"replacement content")
        raise failure

    monkeypatch.setattr(state, "_write_state_file", replace_directory_and_fail)
    with pytest.raises(SemRefactorError) as error:
        state.save_plan(
            root=root,
            plan=payload(),
            language="python",
            operation="rename-symbol",
            request={"operation": "rename-symbol", "args": {}},
        )

    assert error.value is failure
    assert moved.is_dir()
    (directory,) = plans.iterdir()
    assert (directory / "keep").read_bytes() == b"replacement content"


def test_save_plan_cleans_directory_after_sigint_during_creation(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    root = tmp_path / "target"
    root.mkdir()
    plans = (tmp_path / "state" / "plans").resolve()
    mkdir = Path.mkdir

    def mkdir_then_interrupt(
        path: Path, mode: int = 0o777, parents: bool = False, exist_ok: bool = False
    ) -> None:
        mkdir(path, mode=mode, parents=parents, exist_ok=exist_ok)
        if path.parent == plans:
            signal.raise_signal(signal.SIGINT)

    monkeypatch.setattr(Path, "mkdir", mkdir_then_interrupt)
    with pytest.raises(KeyboardInterrupt):
        state.save_plan(
            root=root,
            plan=payload(),
            language="python",
            operation="rename-symbol",
            request={"operation": "rename-symbol", "args": {}},
            preview=True,
        )

    assert list(plans.iterdir()) == []
    assert list(root.iterdir()) == []


def test_save_plan_cleans_directory_after_sigint_during_state_file_creation(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    root = tmp_path / "target"
    root.mkdir()
    plans = (tmp_path / "state" / "plans").resolve()
    mkstemp = tempfile.mkstemp
    injected = False

    def mkstemp_then_interrupt(*, dir: Path, prefix: str) -> tuple[int, str]:
        nonlocal injected
        created = mkstemp(dir=dir, prefix=prefix)
        if dir.parent == plans and prefix == ".plan-":
            injected = True
            signal.raise_signal(signal.SIGINT)
        return created

    monkeypatch.setattr(tempfile, "mkstemp", mkstemp_then_interrupt)
    with pytest.raises(KeyboardInterrupt):
        state.save_plan(
            root=root,
            plan=payload(),
            language="python",
            operation="rename-symbol",
            request={"operation": "rename-symbol", "args": {}},
            preview=True,
        )

    assert injected
    assert list(plans.iterdir()) == []
    assert list(root.iterdir()) == []


@pytest.mark.parametrize("interrupt_after_publish", [False, True])
def test_failed_save_leaves_no_published_plan(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, interrupt_after_publish: bool
) -> None:
    root = tmp_path / "target"
    root.mkdir()
    replace = os.replace

    def reject_plan_publish(source: Path, destination: Path) -> None:
        if destination.name == "plan.json":
            assert destination.with_name("diff.patch").exists()
            if interrupt_after_publish:
                replace(source, destination)
                raise KeyboardInterrupt
            raise OSError(errno.EIO, "injected write error")
        replace(source, destination)

    monkeypatch.setattr(os, "replace", reject_plan_publish)
    with pytest.raises(KeyboardInterrupt if interrupt_after_publish else SemRefactorError) as error:
        state.save_plan(
            root=root,
            plan=payload(),
            language="python",
            operation="rename-symbol",
            request={"operation": "rename-symbol", "args": {}},
            preview=True,
        )
    if not interrupt_after_publish:
        assert isinstance(error.value, SemRefactorError)
        assert error.value.code == "STATE_DIR_UNWRITABLE"
    assert list((tmp_path / "state" / "plans").iterdir()) == []
    assert list(root.iterdir()) == []

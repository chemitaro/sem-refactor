import ast
import importlib.metadata
import importlib.util
import json
import subprocess
import sys
import time
from pathlib import Path

import pytest
from test_preview import invoke

from sem_refactor import backend
from sem_refactor.backends import python
from sem_refactor.errors import SemRefactorError


@pytest.fixture
def target(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> Path:
    monkeypatch.setenv("SEM_REFACTOR_STATE_DIR", str(tmp_path / "state"))
    root = tmp_path / "target"
    root.mkdir()
    return root.resolve()


def request_for(root: Path, operation: str = "doctor") -> dict[str, object]:
    return {
        "protocol": "sem-refactor.backend/v1",
        "operation": operation,
        "root": str(root),
        "args": {},
        "options": {},
        "started_at_ns": 1,
    }


def run_python_backend(
    cwd: Path, payload: bytes | dict[str, object], *, script: str | None = None
) -> subprocess.CompletedProcess[bytes]:
    invocation = ["-m", "sem_refactor.backends.python"] if script is None else ["-c", script]
    return subprocess.run(
        [sys.executable, "-I", "-B", *invocation],
        input=payload if isinstance(payload, bytes) else json.dumps(payload).encode(),
        cwd=cwd,
        capture_output=True,
        timeout=10,
    )


def test_invalid_json_reaches_core_as_invalid_request(target: Path) -> None:
    reply = run_python_backend(target.parent, b"{")
    assert reply.returncode == 1
    with pytest.raises(SemRefactorError) as error:
        backend._decode_response(reply.stdout, "doctor", reply.returncode)  # pyright: ignore[reportPrivateUsage]
    assert error.value.code == "INVALID_REQUEST"


@pytest.mark.parametrize(
    ("overrides", "removed", "expected"),
    [
        ({"protocol": "wrong"}, None, {"field": "protocol"}),
        ({"operation": "unknown"}, None, {"field": "operation"}),
        ({"operation": "move-file"}, None, {"reason": "operation_not_implemented"}),
        ({"operation": "move-symbol"}, None, {"reason": "operation_not_implemented"}),
        ({"extra": True}, None, {"field": "request"}),
        ({}, "protocol", {"field": "request"}),
        ({"args": []}, None, {"field": "args"}),
        ({"args": {"file": "a.py"}}, None, {"field": "args"}),
        ({"options": []}, None, {"field": "options"}),
        ({"options": {"extra": True}}, None, {"field": "options"}),
        ({"options": {"source_roots": [False]}}, None, {"field": "options.source_roots"}),
        ({"options": {"python_venv": None}}, None, {"field": "options.python_venv"}),
        ({"started_at_ns": True}, None, {"field": "started_at_ns"}),
        ({"root": "."}, None, {"field": "root"}),
    ],
)
def test_invalid_request_details(
    target: Path, overrides: dict[str, object], removed: str | None, expected: dict[str, str]
) -> None:
    request = request_for(target) | overrides
    if removed is not None:
        del request[removed]
    reply = run_python_backend(target.parent, request)
    assert reply.returncode == 1
    with pytest.raises(SemRefactorError) as error:
        backend._decode_response(reply.stdout, "doctor", reply.returncode)  # pyright: ignore[reportPrivateUsage]
    assert error.value.code == "INVALID_REQUEST"
    assert expected.items() <= error.value.details.items()


@pytest.mark.parametrize("inside", [True, False])
def test_request_rejects_inside_cwd_and_missing_root(target: Path, inside: bool) -> None:
    cwd = target if inside else target.parent
    request = request_for(target if inside else target / "missing")
    reply = run_python_backend(cwd, request)
    assert reply.returncode == 1
    assert json.loads(reply.stdout)["error"]["details"] == (
        {"reason": "cwd_inside_root"} if inside else {"field": "root"}
    )


@pytest.mark.parametrize("fails", [False, True])
def test_operation_stdout_isolated_and_exception_mapped(target: Path, fails: bool) -> None:
    statement = 'raise RuntimeError("unexpected")' if fails else 'return {"checks": []}'
    script = f"""
import os
from sem_refactor.backends.python import protocol
def operation(request):
    print("text output")
    os.write(1, b"descriptor output\\n")
    {statement}
protocol._execute = operation
raise SystemExit(protocol.main())
"""
    reply = run_python_backend(target.parent, request_for(target), script=script)
    response = json.loads(reply.stdout)
    assert reply.returncode == int(fails)
    assert response["ok"] is (not fails)
    assert b"text output" in reply.stderr and b"descriptor output" in reply.stderr
    if fails:
        assert b"Traceback" in reply.stderr
        assert response["error"]["code"] == "ENGINE_ERROR"
        assert response["error"]["details"] == {
            "exception": "RuntimeError",
            "message": "unexpected",
        }


def test_rename_reports_missing_rope(target: Path) -> None:
    script = """
import importlib.util
import sys
from sem_refactor.backends.python.protocol import main
importlib.util.find_spec = lambda name: None
assert main() == 1
assert 'sem_refactor.backends.python.engine' not in sys.modules
raise SystemExit(1)
"""
    request = request_for(target, "rename-symbol") | {
        "args": {"file": "file.py", "symbol": "old", "new_name": "new"},
    }
    reply = run_python_backend(target.parent, request, script=script)
    assert reply.returncode == 1
    error = json.loads(reply.stdout)["error"]
    assert error["code"] == "UNSUPPORTED_ENGINE"
    assert error["details"] == {"rope": None}
    assert b"Traceback" not in reply.stderr


def rename_request(
    target: Path, *, file: str = "a.py", symbol: str = "old", new_name: str = "new"
) -> dict[str, object]:
    return request_for(target, "rename-symbol") | {
        "args": {"file": file, "symbol": symbol, "new_name": new_name},
        "started_at_ns": time.time_ns(),
    }


def test_rename_plan_preserves_crlf_and_reports_old_name(target: Path) -> None:
    src = target / "src"
    src.mkdir()
    original = b"# comment\r\nold = 1\r\nprint(old)\r\n"
    (src / "a.py").write_bytes(original)
    reply = run_python_backend(target.parent, rename_request(target, file="src/a.py"))
    assert reply.returncode == 0, reply.stdout
    plan = json.loads(reply.stdout)["plan"]
    assert plan["edits"] == [
        {"path": "src/a.py", "new_content": "# comment\r\nnew = 1\r\nprint(new)\r\n"}
    ]
    assert plan["leftover_patterns"] == ["a.old"]
    assert plan["engine"] == {"name": "rope", "version": importlib.metadata.version("rope")}
    assert (src / "a.py").read_bytes() == original


def test_rename_supports_stub_definitions(target: Path) -> None:
    (target / "a.pyi").write_text("def old() -> int: ...\n")
    reply = run_python_backend(target.parent, rename_request(target, file="a.pyi"))
    assert reply.returncode == 0, reply.stdout
    assert json.loads(reply.stdout)["plan"]["edits"] == [
        {"path": "a.pyi", "new_content": "def new() -> int: ...\n"}
    ]


def test_rename_module_valued_binding_does_not_move_the_module(target: Path) -> None:
    (target / "a.py").write_text("import library\nold = library\nprint(old.constant)\n")
    (target / "library.py").write_text("constant = 42\n")
    (target / "caller.py").write_text("from a import old\nimport library\nprint(old, library)\n")
    reply = run_python_backend(target.parent, rename_request(target))
    assert reply.returncode == 0, reply.stdout
    plan = json.loads(reply.stdout)["plan"]
    assert plan["edits"] == [
        {"path": "a.py", "new_content": "import library\nnew = library\nprint(new.constant)\n"},
        {
            "path": "caller.py",
            "new_content": "from a import new\nimport library\nprint(new, library)\n",
        },
    ]
    assert plan["moves"] == []


def test_rope_refactoring_error_has_no_plan(target: Path) -> None:
    # AST records an augmented assignment, which Rope cannot bind on its own.
    (target / "a.py").write_text("old += 1\n")
    reply = run_python_backend(target.parent, rename_request(target))
    assert reply.returncode == 1
    response = json.loads(reply.stdout)
    assert response["error"]["code"] == "ENGINE_ERROR"
    assert response["error"]["details"]["exception"] == "RefactoringError"
    assert response["error"]["details"]["message"]
    assert b"Traceback" in reply.stderr
    assert "plan" not in response


@pytest.mark.parametrize(
    ("setup", "file", "code", "details"),
    [
        ("missing", "a.py", "INVALID_REQUEST", {"reason": "file_not_found"}),
        ("non_python", "a.txt", "UNSUPPORTED_TARGET", {}),
        ("symlink", "a.py", "UNSUPPORTED_TARGET", {}),
        ("ignored", "a.py", "UNSUPPORTED_TARGET", {"reason": "not_in_listing"}),
        ("syntax", "a.py", "UNSUPPORTED_SYNTAX", {"path": "a.py", "line": 1}),
        ("imported_syntax", "a.py", "UNSUPPORTED_SYNTAX", {"path": "broken.py"}),
    ],
)
def test_rename_errors_have_no_plan(
    target: Path, setup: str, file: str, code: str, details: dict[str, object]
) -> None:
    source = target / file
    if setup == "symlink":
        external = target.parent / "outside.py"
        external.write_text("old = 1\n")
        source.symlink_to(external)
    elif setup == "ignored":
        subprocess.run(["git", "init", "-q", str(target)], check=True)
        (target / ".gitignore").write_text("a.py\n")
        source.write_text("old = 1\n")
    elif setup == "syntax":
        source.write_text("def old(:\n")
    elif setup == "imported_syntax":
        source.write_text("from broken import name\nold = name\n")
        (target / "broken.py").write_text("def invalid(:\nname = 1\n")
        (target / "caller.py").write_text("from a import old\nprint(old)\n")
    elif setup != "missing":
        source.write_text("old = 1\n")
    reply = run_python_backend(target.parent, rename_request(target, file=file))
    assert reply.returncode == 1
    response = json.loads(reply.stdout)
    assert response["error"]["code"] == code
    assert details.items() <= response["error"]["details"].items()
    assert "plan" not in response
    assert not list(target.parent.glob("shadow-*"))


def test_unexpected_rename_failure_is_mapped(target: Path) -> None:
    (target / "a.py").write_text("old = 1\n")
    script = """
from sem_refactor.backends.python import engine
from sem_refactor.backends.python.protocol import main
def fail(*args):
    raise RuntimeError("rename failed")
engine.Rename = fail
raise SystemExit(main())
"""
    reply = run_python_backend(target.parent, rename_request(target), script=script)
    assert reply.returncode == 1
    response = json.loads(reply.stdout)
    assert response["error"]["code"] == "ENGINE_ERROR"
    assert response["error"]["details"] == {"exception": "RuntimeError", "message": "rename failed"}
    assert b"Traceback" in reply.stderr
    assert "plan" not in response


def test_real_python_backend_doctor(target: Path) -> None:
    reply = backend.run_backend(
        language="python",
        operation="doctor",
        root_real=target.resolve(),
        git_tops=(),
        args={},
        options={},
        state_dir=target.parent / "state",
        timeout=10,
    )
    assert reply.returncode == 0
    assert reply.response["ok"] is True
    assert list(target.iterdir()) == []


def test_doctor_reports_checks_independently(
    target: Path, capsys: pytest.CaptureFixture[str]
) -> None:
    (target / "pyproject.toml").write_text(
        f'[project]\nrequires-python = ">=3.{sys.version_info.minor + 1}"\n'
    )
    status, response = invoke(
        capsys,
        "doctor",
        "--root",
        str(target),
        "--language",
        "python",
        "--source-root",
        "missing",
        "--json",
    )
    assert status == 0
    checks = {
        check["id"]: check
        for check in response["result"]["checks"]
        if check["language"] == "python"
    }
    assert {key: value["status"] for key, value in checks.items()} == {
        "rope": "ok",
        "cli_python": "ok",
        "target_venv": "warning",
        "target_python": "error",
        "source_folders": "error",
    }
    for key in ("target_venv", "target_python", "source_folders"):
        assert checks[key]["hint"]


def test_doctor_reports_missing_rope_and_invalid_venv(
    target: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    from sem_refactor.backends.python.doctor import checks
    from sem_refactor.backends.python.protocol import Options

    def missing_rope(_name: str) -> None:
        return None

    monkeypatch.setattr(importlib.util, "find_spec", missing_rope)
    by_id = {check["id"]: check for check in checks(target, Options(python_venv="missing"))}
    assert by_id["rope"]["status"] == "error"
    assert by_id["rope"].get("hint")
    assert by_id["target_venv"]["status"] == "error"
    assert by_id["target_python"]["status"] == "warning"
    assert by_id["source_folders"]["status"] == "ok"


def test_backends_have_no_core_or_other_external_imports() -> None:
    base = Path(python.__file__).resolve().parents[1]
    for path in base.rglob("*.py"):
        package = ".".join(("sem_refactor", "backends", *path.relative_to(base).parts[:-1]))
        for node in ast.walk(ast.parse(path.read_bytes())):
            if isinstance(node, ast.Import):
                names = [alias.name for alias in node.names]
            elif isinstance(node, ast.ImportFrom):
                name = node.module or ""
                if node.level:
                    name = importlib.util.resolve_name("." * node.level + name, package)
                names = [name]
            else:
                continue
            for name in names:
                assert (
                    name.split(".")[0] in sys.stdlib_module_names
                    or name == "sem_refactor.backends"
                    or name.startswith("sem_refactor.backends.")
                    or (name.split(".")[0] == "rope" and path.name == "engine.py")
                ), (path.name, name)

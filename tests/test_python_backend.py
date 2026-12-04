import ast
import importlib.util
import json
import subprocess
import sys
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

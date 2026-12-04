import importlib.util
import json
import subprocess
from pathlib import Path

import pytest
from fake_backend import command_for
from test_preview import invoke

from sem_refactor import backend

_PROTOCOL = "sem-refactor.backend/v1"


def install_check_backend(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, language: str, **settings: object
) -> Path:
    fake = tmp_path / language
    script: dict[str, object] = {
        "response": {
            "protocol": _PROTOCOL,
            "ok": True,
            "checks": [{"id": "engine", "status": "ok", "message": language}],
        },
        **settings,
    }
    command = command_for(fake, **script)
    monkeypatch.setitem(backend.LAUNCHERS, language, lambda: command)
    return fake / "observation.json"


@pytest.mark.parametrize("selected", [None, "typescript"])
def test_doctor_checks_and_backend_options(
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
    capsys: pytest.CaptureFixture[str],
    selected: str | None,
) -> None:
    root = tmp_path / "target"
    root.mkdir()
    python = install_check_backend(tmp_path, monkeypatch, "python")
    typescript = install_check_backend(tmp_path, monkeypatch, "typescript")
    args = ["doctor", "--root", str(root), "--tsconfig", "./tsconfig.json", "--json"]
    if selected is None:
        args.extend(["--source-root", "./src", "--python-venv", "./.venv"])
    else:
        args.extend(["--language", selected])

    status, envelope = invoke(capsys, *args)

    assert status == 0 and envelope["ok"] is True
    assert envelope["command"] == "doctor"
    assert set(envelope["result"]) == {"checks"}
    checks = envelope["result"]["checks"]
    assert [(check["id"], check["language"], check["status"]) for check in checks[:3]] == [
        ("root", None, "ok"),
        ("state_dir", None, "ok"),
        ("git_worktree", None, "warning"),
    ]
    expected_languages = ["python", "typescript"] if selected is None else [selected]
    assert checks[3:] == [
        {"id": "engine", "language": language, "status": "ok", "message": language, "hint": None}
        for language in expected_languages
    ]
    assert all(set(item) == {"id", "language", "status", "message", "hint"} for item in checks)
    assert not list(root.iterdir())
    assert not list((tmp_path / "state").glob(".doctor-*"))
    assert not list((tmp_path / "state" / "tmp").iterdir())
    assert python.exists() == (selected is None)
    if selected is None:
        request = json.loads(python.read_bytes())["request"]
        assert request["operation"] == "doctor" and request["args"] == {}
        assert request["options"] == {"source_roots": ["./src"], "python_venv": "./.venv"}
    request = json.loads(typescript.read_bytes())["request"]
    assert request["operation"] == "doctor" and request["args"] == {}
    assert request["options"] == {"tsconfigs": ["./tsconfig.json"]}


@pytest.mark.parametrize(
    ("failure", "code"),
    [
        ("missing", "BACKEND_START_FAILED"),
        ("timeout", "BACKEND_TIMEOUT"),
        ("bad_checks", "BACKEND_PROTOCOL_ERROR"),
        ("error_response", "ENGINE_ERROR"),
    ],
)
def test_doctor_continues_after_backend_error(
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
    capsys: pytest.CaptureFixture[str],
    failure: str,
    code: str,
) -> None:
    root = tmp_path / "target"
    root.mkdir()
    subprocess.run(["git", "init", "-q", str(root)], check=True)
    other = install_check_backend(tmp_path, monkeypatch, "typescript")
    if failure == "missing":
        monkeypatch.setitem(backend.LAUNCHERS, "python", lambda: [str(tmp_path / "missing")])
    elif failure == "timeout":
        install_check_backend(tmp_path, monkeypatch, "python", sleep=5)
    elif failure == "bad_checks":
        install_check_backend(
            tmp_path,
            monkeypatch,
            "python",
            response={"protocol": _PROTOCOL, "ok": True, "checks": [{"id": "bad", "status": True}]},
        )
    else:
        install_check_backend(
            tmp_path,
            monkeypatch,
            "python",
            response={
                "protocol": _PROTOCOL,
                "ok": False,
                "error": {"code": "ENGINE_ERROR", "message": "engine failed"},
            },
        )
    status, envelope = invoke(capsys, "doctor", "--root", str(root), "--timeout", "1")

    assert status == 0 and envelope["ok"] is True
    checks = envelope["result"]["checks"]
    assert checks[2]["id"] == "git_worktree" and checks[2]["status"] == "ok"
    assert len(checks) == 5
    failing, remaining = checks[3:]
    assert failing["id"] == "backend" and failing["language"] == "python"
    assert failing["status"] == "error" and code in failing["message"]
    assert isinstance(failing["hint"], str) and failing["hint"]
    assert remaining["language"] == "typescript" and remaining["status"] == "ok"
    assert other.exists()


@pytest.mark.parametrize(
    "problem", ["missing_root", "inside_root", "inside_worktree", "unwritable"]
)
def test_doctor_skips_backends_when_root_or_state_is_unusable(
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
    capsys: pytest.CaptureFixture[str],
    problem: str,
) -> None:
    root = tmp_path / "target"
    if problem != "missing_root":
        root.mkdir()
    if problem == "unwritable":
        state_path = tmp_path / "state"
        state_path.write_text("occupied")
    elif problem == "inside_worktree":
        subprocess.run(["git", "init", "-q", str(root)], check=True)
        state_path = root / "state"
        root = root / "subdir"
        root.mkdir()
    else:
        state_path = root / "state"

    monkeypatch.setenv("SEM_REFACTOR_STATE_DIR", str(state_path))
    observations = [
        install_check_backend(tmp_path, monkeypatch, language)
        for language in ("python", "typescript")
    ]

    status, envelope = invoke(capsys, "doctor", "--root", str(root))

    assert status == 0 and envelope["ok"] is True
    checks = envelope["result"]["checks"]
    assert [check["id"] for check in checks] == [
        "root",
        "state_dir",
        "git_worktree",
        "backend",
        "backend",
    ]
    assert checks[0]["status"] == ("error" if problem == "missing_root" else "ok")
    assert checks[1]["status"] == "error" and isinstance(checks[1]["hint"], str)
    if problem == "missing_root":
        assert checks[2]["status"] == "error"
        assert checks[1]["message"] == "skipped: --root is not usable"
    elif problem in ("inside_root", "inside_worktree"):
        assert "STATE_DIR_INSIDE_TARGET" in checks[1]["message"]
    else:
        assert "STATE_DIR_UNWRITABLE" in checks[1]["message"]
    assert [item["language"] for item in checks[3:]] == ["python", "typescript"]
    assert all(item["status"] == "error" and isinstance(item["hint"], str) for item in checks[3:])
    assert not any(path.exists() for path in observations)
    if problem != "unwritable":
        assert not state_path.exists()
    else:
        assert state_path.read_text() == "occupied"


def test_doctor_default_backends_report_uninstalled(
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
    capsys: pytest.CaptureFixture[str],
) -> None:
    monkeypatch.setattr(backend, "TYPESCRIPT_BACKEND", tmp_path / "missing.mjs")

    def missing_backend(_name: str) -> None:
        return None

    monkeypatch.setattr(importlib.util, "find_spec", missing_backend)
    root = tmp_path / "target"
    root.mkdir()
    status, envelope = invoke(capsys, "doctor", "--root", str(root))
    assert status == 0 and envelope["ok"] is True
    checks = envelope["result"]["checks"][3:]
    assert len(checks) == 2
    assert [check["language"] for check in checks] == ["python", "typescript"]
    assert all(
        check["id"] == "backend"
        and check["status"] == "error"
        and "BACKEND_START_FAILED" in check["message"]
        and isinstance(check["hint"], str)
        for check in checks
    )


def test_doctor_rejects_explicit_language_with_incompatible_options(
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
    capsys: pytest.CaptureFixture[str],
) -> None:
    root = tmp_path / "target"
    root.mkdir()
    observation = install_check_backend(tmp_path, monkeypatch, "python")
    status, envelope = invoke(
        capsys,
        "doctor",
        "--root",
        str(root),
        "--language",
        "python",
        "--tsconfig",
        "tsconfig.json",
    )
    assert status == 2
    assert envelope["command"] == "doctor"
    assert envelope["error"]["code"] == "INVALID_ARGUMENT"
    assert envelope["error"]["details"] == {"option": "--tsconfig", "language": "python"}
    assert not observation.exists()
    assert not (tmp_path / "state").exists()

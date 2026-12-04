import json
import os
import subprocess
from pathlib import Path

import pytest

from sem_refactor import cli

COMMAND = "install-skill"


def _invoke(
    args: list[str], in_process: bool, capsys: pytest.CaptureFixture[str]
) -> tuple[int, str]:
    if in_process:
        status = cli.main(args)
        stdout, stderr = capsys.readouterr()
    else:
        result = subprocess.run(["sem-refactor", *args], capture_output=True, text=True, timeout=10)
        status, stdout, stderr = result.returncode, result.stdout, result.stderr
    assert stderr == ""
    return status, stdout


@pytest.mark.parametrize("in_process", [True, False])
def test_install_skill_success_and_force_follow_the_cli_contract(
    in_process: bool, tmp_path: Path, capsys: pytest.CaptureFixture[str]
) -> None:
    target = tmp_path / "custom skills"
    dest = target / "semantic-refactoring"
    args = [COMMAND, "--target", str(target), "--json"]
    status, stdout = _invoke([*args, "--dry-run"], in_process, capsys)
    assert status == 0
    assert len(stdout.splitlines()) == 1
    envelope = json.loads(stdout)
    assert set(envelope) == {"schema", "command", "ok", "result", "error"}
    assert envelope["schema"] == "sem-refactor.cli/v1"
    assert envelope["command"] == COMMAND
    assert envelope["ok"] is True
    assert envelope["error"] is None
    result = envelope["result"]
    assert set(result) == {
        "target",
        "version",
        "previous_version",
        "dry_run",
        "changed",
        "requires_force",
        "files",
        "backup_dir",
        "warnings",
    }
    assert result["target"] == str(dest)
    assert result["dry_run"] is True
    assert result["changed"] is True
    assert result["files"]["created"] == ["SKILL.md", "scripts/sem-refactor"]
    assert not target.exists()

    dest.mkdir(parents=True)
    (dest / "SKILL.md").write_bytes(b"user version")
    status, stdout = _invoke([*args, "--force"], in_process, capsys)
    assert status == 0
    envelope = json.loads(stdout)
    assert envelope["ok"] is True
    result = envelope["result"]
    assert result["dry_run"] is False
    assert result["requires_force"] is True
    assert result["files"]["conflicts"] == ["SKILL.md"]
    assert (Path(result["backup_dir"]) / "SKILL.md").read_bytes() == b"user version"
    assert (dest / "scripts/sem-refactor").is_file()


@pytest.mark.parametrize("in_process", [True, False])
@pytest.mark.parametrize(
    ("kind", "code", "exit_code"),
    [
        ("conflict", "SKILL_CONFLICT", 3),
        ("unsafe", "SKILL_TARGET_UNSAFE", 3),
        ("nested", "STATE_DIR_INSIDE_TARGET", 3),
        ("unwritable", "STATE_DIR_UNWRITABLE", 4),
    ],
)
def test_install_skill_refusals_use_the_error_envelope(
    kind: str,
    code: str,
    exit_code: int,
    in_process: bool,
    tmp_path: Path,
    capsys: pytest.CaptureFixture[str],
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    dest = tmp_path / "semantic-refactoring"
    args = [COMMAND, "--target", str(tmp_path)]
    if kind == "unsafe":
        dest.write_bytes(b"not a directory")
    else:
        dest.mkdir()
        (dest / "SKILL.md").write_bytes(b"user version")
        if kind == "nested":
            monkeypatch.setenv("SEM_REFACTOR_STATE_DIR", str(dest / "state"))
            args.extend(["--force", "--dry-run"])
        elif kind == "unwritable":
            blocked = tmp_path / "blocked"
            blocked.touch()
            monkeypatch.setenv("SEM_REFACTOR_STATE_DIR", str(blocked / "state"))
            args.append("--force")
    status, stdout = _invoke(args, in_process, capsys)
    assert status == exit_code
    envelope = json.loads(stdout)
    assert envelope["command"] == COMMAND
    assert envelope["ok"] is False
    assert envelope["result"] is None
    assert envelope["error"]["code"] == code
    assert not Path(os.environ["SEM_REFACTOR_STATE_DIR"]).exists()


@pytest.mark.parametrize("in_process", [True, False])
@pytest.mark.parametrize("invalid", [["--unknown"], ["--root", "."], ["--tar", "."]])
def test_install_skill_rejects_unknown_and_abbreviated_flags(
    in_process: bool, invalid: list[str], capsys: pytest.CaptureFixture[str]
) -> None:
    status, stdout = _invoke([COMMAND, *invalid], in_process, capsys)
    assert status == 2
    envelope = json.loads(stdout)
    assert envelope["command"] == COMMAND
    assert envelope["error"]["code"] == "INVALID_ARGUMENT"


@pytest.mark.parametrize("args", [["--help"], [COMMAND, "--help"]])
def test_install_skill_is_documented_in_cli_help(
    args: list[str], capsys: pytest.CaptureFixture[str]
) -> None:
    status, stdout = _invoke(args, False, capsys)
    assert status == 0
    assert COMMAND in stdout

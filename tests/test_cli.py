import json
import subprocess
import sys
from importlib import metadata
from pathlib import Path

import pytest

from sem_refactor import __version__, cli


def test_version(tmp_path: Path) -> None:
    executable = Path(sys.executable).with_name("sem-refactor")
    result = subprocess.run(
        [str(executable), "--version"],
        cwd=tmp_path,
        env={"SEM_REFACTOR_STATE_DIR": str(tmp_path / "state")},
        capture_output=True,
        text=True,
        timeout=10,
    )
    assert result.returncode == 0
    assert result.stdout == f"sem-refactor {metadata.version('sem-refactor')}\n"
    assert result.stderr == ""


def test_package_version_falls_back_when_metadata_is_missing(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    def missing_metadata(name: str) -> str:
        assert name == "sem-refactor"
        raise metadata.PackageNotFoundError(name)

    monkeypatch.setattr(metadata, "version", missing_metadata)
    assert cli._package_version() == __version__  # pyright: ignore[reportPrivateUsage]


@pytest.mark.parametrize(
    ("args", "command"),
    [
        ([], None),
        (["move-file"], "move-file"),
        (["move-symbol", "--root", ".", "--from", "a.py", "--to", "b.py"], "move-symbol"),
        (["rename-symbol", "--root", ".", "--file", "a.py", "--symbol", "a"], "rename-symbol"),
        *[
            (["move-file", "--root", ".", "--from", "a.py", "--to", "b.py", *extra], "move-file")
            for extra in [
                ["--unknown"],
                ["--timeout", "0"],
                ["--timeout", "-1"],
                ["--timeout", "nan"],
                ["--timeout", "inf"],
                ["--timeout", "bad"],
                ["--language", "ruby"],
            ]
        ],
        (["doctor"], "doctor"),
        *[
            (["doctor", "--root", ".", *extra], "doctor")
            for extra in [
                ["--unknown"],
                ["--timeout", "0"],
                ["--timeout", "-1"],
                ["--timeout", "nan"],
                ["--timeout", "inf"],
                ["--timeout", "bad"],
                ["--language", "ruby"],
            ]
        ],
        (["apply", "--root", "."], "apply"),
        (["apply", "--root", ".", "--plan", "p", "--other"], "apply"),
    ],
)
@pytest.mark.parametrize("in_process", [True, False])
def test_invalid_arguments(
    args: list[str],
    command: str | None,
    in_process: bool,
    capsys: pytest.CaptureFixture[str],
) -> None:
    if in_process:
        status = cli.main(args)
        stdout, stderr = capsys.readouterr()
    else:
        result = subprocess.run(["sem-refactor", *args], capture_output=True, text=True)
        status, stdout, stderr = result.returncode, result.stdout, result.stderr
    assert status == 2
    assert stderr == ""
    assert len(stdout.splitlines()) == 1
    envelope = json.loads(stdout)
    assert set(envelope) == {"schema", "command", "ok", "result", "error"}
    assert envelope["schema"] == "sem-refactor.cli/v1"
    assert envelope["command"] == command
    assert envelope["ok"] is False
    assert envelope["result"] is None
    assert set(envelope["error"]) == {"code", "message", "hint", "details"}
    assert envelope["error"]["code"] == "INVALID_ARGUMENT"
    assert envelope["error"]["details"] == {}


@pytest.mark.parametrize(
    "args",
    [
        ["--help"],
        ["apply", "-h"],
        ["doctor", "-h"],
        ["move-file", "-h"],
        ["move-symbol", "-h"],
        ["rename-symbol", "-h"],
    ],
)
def test_help(args: list[str]) -> None:
    result = subprocess.run(["sem-refactor", *args], capture_output=True, text=True)
    assert result.returncode == 0
    assert result.stdout.startswith("usage: sem-refactor")
    assert result.stderr == ""

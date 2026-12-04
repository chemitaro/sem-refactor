import json
import subprocess

import pytest

from sem_refactor import cli


@pytest.mark.parametrize(
    ("args", "command"),
    [
        ([], None),
        (["doctor"], None),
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


@pytest.mark.parametrize("args", [["--help"], ["apply", "-h"]])
def test_help(args: list[str]) -> None:
    result = subprocess.run(["sem-refactor", *args], capture_output=True, text=True)
    assert result.returncode == 0
    assert result.stdout.startswith("usage: sem-refactor")
    assert result.stderr == ""

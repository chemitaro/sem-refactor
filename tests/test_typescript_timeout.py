import json
import os
import shutil
import subprocess
import sys
from pathlib import Path

import pytest
from readme_e2e_support import isolated_environment
from test_typescript_backend import FIXTURES, PROTOCOL, SCRIPT
from typescript_support import node as node_fixture

__all__ = ["node_fixture"]


@pytest.fixture
def unresponsive_project(tmp_path: Path) -> tuple[Path, dict[str, str]]:
    root = (tmp_path / "project").resolve()
    package = root / "node_modules/typescript"
    lib = package / "lib"
    lib.mkdir(parents=True)
    (package / "package.json").write_text('{"name":"typescript","version":"6.0.3"}')
    shutil.copyfile(FIXTURES / "engines/unresponsive.js", lib / "tsserver.js")
    (lib / "tsc.js").write_text("console.log('{}');\n")
    (root / "tsconfig.json").write_text('{"files":["a.ts"]}')
    (root / "a.ts").write_text("export function f() {}\n")
    env = isolated_environment(tmp_path / "sandbox", FIXTURES.parents[2], os.environ)
    env["SEM_REFACTOR_TEST_PIDFILE"] = str(tmp_path / "server.json")
    return root, env


def test_direct_backend_times_out_and_cleans_up(
    node_fixture: str, unresponsive_project: tuple[Path, dict[str, str]]
) -> None:
    root, env = unresponsive_project
    env["SEM_REFACTOR_BACKEND_TIMEOUT_MS"] = "1500"
    request = {
        "protocol": PROTOCOL,
        "operation": "rename-symbol",
        "root": str(root),
        "args": {"file": "a.ts", "symbol": "f", "new_name": "g"},
        "options": {},
        "started_at_ns": 0,
    }
    result = subprocess.run(
        [node_fixture, str(SCRIPT)],
        input=json.dumps(request),
        env=env,
        capture_output=True,
        text=True,
        timeout=10,
    )
    assert result.returncode == 1
    error = json.loads(result.stdout)["error"]
    assert error["code"] == "ENGINE_ERROR"
    assert error["details"]["reason"] == "no_response"
    observation = json.loads(Path(env["SEM_REFACTOR_TEST_PIDFILE"]).read_text())
    assert observation["receivedTimeout"] is False
    with pytest.raises(ProcessLookupError):
        os.kill(observation["pid"], 0)
    assert not list(Path(env["TMPDIR"]).glob("sem-refactor-ts-*"))


def test_cli_owns_backend_timeout(
    node_fixture: str, unresponsive_project: tuple[Path, dict[str, str]]
) -> None:
    root, env = unresponsive_project
    assert shutil.which("node", path=env["PATH"]) == node_fixture
    result = subprocess.run(
        [
            sys.executable,
            "-I",
            "-B",
            "-m",
            "sem_refactor",
            "rename-symbol",
            "--root",
            str(root),
            "--language",
            "typescript",
            "--file",
            "a.ts",
            "--symbol",
            "f",
            "--to",
            "g",
            "--timeout",
            "2",
            "--json",
        ],
        env=env,
        capture_output=True,
        text=True,
        timeout=10,
    )
    assert result.returncode == 4
    error = json.loads(result.stdout)["error"]
    assert error["code"] == "BACKEND_TIMEOUT"
    assert error["details"]["timeout"] == 2
    observation = json.loads(Path(env["SEM_REFACTOR_TEST_PIDFILE"]).read_text())
    with pytest.raises(ProcessLookupError):
        os.kill(observation["pid"], 0)
    assert not list((Path(env["SEM_REFACTOR_STATE_DIR"]) / "plans").glob("*"))

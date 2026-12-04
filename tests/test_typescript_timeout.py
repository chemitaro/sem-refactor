import json
import os
import shutil
import signal
import subprocess
import sys
import time
from contextlib import suppress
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


def cli_rename_command(root: Path, timeout: int) -> list[str]:
    return [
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
        str(timeout),
        "--json",
    ]


def test_cli_timeout_cleans_typescript_temporary_directories(
    node_fixture: str, unresponsive_project: tuple[Path, dict[str, str]]
) -> None:
    root, env = unresponsive_project
    selected_node = shutil.which("node", path=env["PATH"])
    assert selected_node == node_fixture
    external_tmp = Path(env["TMPDIR"])
    work_root = Path(env["SEM_REFACTOR_STATE_DIR"]) / "tmp"
    result = subprocess.run(
        cli_rename_command(root, 2),
        cwd=root,
        env=env,
        capture_output=True,
        text=True,
        timeout=10,
    )

    assert result.returncode == 4
    assert json.loads(result.stdout)["error"]["code"] == "BACKEND_TIMEOUT"
    tsserver_started = Path(env["SEM_REFACTOR_TEST_PIDFILE"]).is_file()
    assert tsserver_started
    external_tmp_empty = not any(external_tmp.iterdir())
    work_root_empty = not any(work_root.iterdir())
    assert external_tmp_empty
    assert work_root_empty


def test_killing_cli_keeps_typescript_temporary_directories_out_of_external_tmp(
    node_fixture: str, unresponsive_project: tuple[Path, dict[str, str]]
) -> None:
    root, env = unresponsive_project
    selected_node = shutil.which("node", path=env["PATH"])
    assert selected_node == node_fixture
    external_tmp = Path(env["TMPDIR"])
    work_root = Path(env["SEM_REFACTOR_STATE_DIR"]) / "tmp"
    pidfile = Path(env["SEM_REFACTOR_TEST_PIDFILE"])

    with subprocess.Popen(
        cli_rename_command(root, 15),
        cwd=root,
        env=env,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
    ) as cli:
        backend_group: int | None = None
        in_state = False
        try:
            deadline = time.monotonic() + 10
            while time.monotonic() < deadline:
                if backend_group is None:
                    with suppress(FileNotFoundError, json.JSONDecodeError, ProcessLookupError):
                        pid = json.loads(pidfile.read_bytes())["pid"]
                        group = os.getpgid(pid)
                        assert group != os.getpgrp()
                        backend_group = group
                in_state = any(work_root.glob("*/sem-refactor-ts-*"))
                in_external_tmp = any(external_tmp.glob("sem-refactor-ts-*"))
                if backend_group is not None and (in_state or in_external_tmp):
                    break
                assert cli.poll() is None, "CLI exited before starting tsserver"
                time.sleep(0.025)

            assert backend_group is not None
            assert in_state
            cli.kill()
            assert cli.wait(timeout=5) == -signal.SIGKILL
            in_external_tmp = any(external_tmp.glob("sem-refactor-ts-*"))
            assert not in_external_tmp
        finally:
            if backend_group is not None:
                if cli.poll() is None:
                    cli.kill()
                with suppress(ProcessLookupError):
                    os.killpg(backend_group, signal.SIGKILL)
            cli.communicate(timeout=20)
            if work_root.is_dir():
                shutil.rmtree(work_root)
            for temporary in external_tmp.glob("sem-refactor-ts-*"):
                shutil.rmtree(temporary)

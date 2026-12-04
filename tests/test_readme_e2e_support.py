import os
from pathlib import Path

import pytest
from readme_e2e_support import isolated_environment, require_tools, run_block


def test_isolated_environment(tmp_path: Path) -> None:
    repository = tmp_path / "repository"
    scratch = tmp_path / "scratch"
    venv_bin = repository / ".venv/bin"
    tool_bin = tmp_path / "path-tools"
    inherited = {
        "HOME": str(tmp_path / "real-home"),
        "PATH": os.pathsep.join(map(str, (venv_bin, tool_bin))),
        "UV_CACHE_DIR": str(tmp_path / "uv-cache"),
        "XDG_CACHE_HOME": str(tmp_path / "xdg-cache"),
    }
    removed = (
        "VIRTUAL_ENV",
        "XDG_STATE_HOME",
        "XDG_CONFIG_HOME",
        "XDG_DATA_HOME",
        "PYTHONPATH",
        "UV_PROJECT_ENVIRONMENT",
        "BASH_ENV",
        "GIT_DIR",
        "GIT_WORK_TREE",
        "GIT_INDEX_FILE",
        "GIT_COMMON_DIR",
    )
    inherited.update(dict.fromkeys(removed, "inherited"))

    env = isolated_environment(scratch, repository, inherited)
    for name, directory in {
        "HOME": "home",
        "UV_TOOL_DIR": "uv-tools",
        "UV_TOOL_BIN_DIR": "uv-bin",
        "SEM_REFACTOR_STATE_DIR": "state",
        "TMPDIR": "tmp",
    }.items():
        assert Path(env[name]) == scratch / directory
        assert Path(env[name]).is_dir()
    assert env["PATH"].split(os.pathsep) == [str(scratch / "uv-bin"), str(tool_bin)]
    assert all(name not in env for name in removed)
    assert env["UV_CACHE_DIR"] == inherited["UV_CACHE_DIR"]
    assert env["XDG_CACHE_HOME"] == inherited["XDG_CACHE_HOME"]


def test_missing_tools_fail_instead_of_skipping() -> None:
    with pytest.raises(RuntimeError, match="Missing README e2e tools") as error:
        require_tools("")
    for tool in ("uv", "git", "node", "npm", "jq", "python3"):
        assert tool in str(error.value)


def test_failed_block_reports_name_code_and_output(tmp_path: Path) -> None:
    env = isolated_environment(tmp_path / "scratch", tmp_path / "repository", os.environ)
    with pytest.raises(RuntimeError, match="example exited with code 3") as error:
        run_block("example", "echo expected-stdout; echo expected-stderr >&2; exit 3", env)
    assert "stdout:\nexpected-stdout" in str(error.value)
    assert "stderr:\nexpected-stderr" in str(error.value)


def test_environment_hides_values_from_pytest_tracebacks(tmp_path: Path) -> None:
    env = isolated_environment(
        tmp_path / "scratch", tmp_path / "repository", {"EXAMPLE_TOKEN": "placeholder-token"}
    )
    assert "placeholder-token" not in repr(env)

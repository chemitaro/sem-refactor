import os
from pathlib import Path

import pytest
from readme_e2e_support import isolated_environment, require_tools, run_block


def test_isolated_environment(tmp_path: Path) -> None:
    repository = tmp_path / "repository"
    scratch = tmp_path / "scratch"
    venv_bin = repository / ".venv/bin"
    tool_bin = tmp_path / "path-tools"
    allowed = {
        "LANG": "en_US.UTF-8",
        "LC_ALL": "C",
        "LC_CTYPE": "C",
        "TZ": "UTC",
        "UV_CACHE_DIR": str(tmp_path / "uv-cache"),
        "XDG_CACHE_HOME": str(tmp_path / "xdg-cache"),
        "UV_PYTHON": "3.11",
        "SSL_CERT_FILE": str(tmp_path / "ca.pem"),
        "SSL_CERT_DIR": str(tmp_path / "certs"),
        "NODE_EXTRA_CA_CERTS": str(tmp_path / "node-ca.pem"),
        "HTTP_PROXY": "http://proxy.invalid",
        "HTTPS_PROXY": "http://proxy.invalid",
        "NO_PROXY": "localhost",
        "http_proxy": "http://proxy.invalid",
        "https_proxy": "http://proxy.invalid",
        "no_proxy": "localhost",
    }
    inherited = {
        **allowed,
        "HOME": str(tmp_path / "real-home"),
        "PATH": os.pathsep.join(map(str, (venv_bin, tool_bin))),
        "EXAMPLE_TOKEN": "placeholder-token",
        "VIRTUAL_ENV": str(tmp_path / "project-env"),
        "XDG_STATE_HOME": str(tmp_path / "real-state"),
    }

    env = isolated_environment(scratch, repository, inherited)
    directories = {
        "HOME": "home",
        "UV_TOOL_DIR": "uv-tools",
        "UV_TOOL_BIN_DIR": "uv-bin",
        "SEM_REFACTOR_STATE_DIR": "state",
        "TMPDIR": "tmp",
    }
    for name, directory in directories.items():
        assert Path(env[name]) == scratch / directory
        assert Path(env[name]).is_dir()
    assert env["PATH"].split(os.pathsep) == [str(scratch / "uv-bin"), str(tool_bin)]
    assert set(env) == {*allowed, *directories, "PATH", "GIT_OPTIONAL_LOCKS"}
    assert all(env[name] == value for name, value in allowed.items())


def test_missing_tools_fail_instead_of_skipping() -> None:
    with pytest.raises(RuntimeError, match="Missing README e2e tools") as error:
        require_tools("")
    for tool in ("uv", "git", "node", "npm", "jq", "python3"):
        assert tool in str(error.value)


def test_failed_block_reports_name_code_and_output(tmp_path: Path) -> None:
    env = isolated_environment(
        tmp_path / "scratch", tmp_path / "repository", {"EXAMPLE_TOKEN": "placeholder-token"}
    )
    with pytest.raises(RuntimeError, match="example exited with code 3") as error:
        run_block(
            "example",
            'echo expected-stdout; echo expected-stderr >&2; echo "${EXAMPLE_TOKEN-}"; exit 3',
            env,
        )
    assert "stdout:\nexpected-stdout" in str(error.value)
    assert "stderr:\nexpected-stderr" in str(error.value)
    assert "placeholder-token" not in str(error.value)


def test_environment_hides_values_from_pytest_tracebacks(tmp_path: Path) -> None:
    env = isolated_environment(
        tmp_path / "scratch", tmp_path / "repository", {"HTTP_PROXY": "http://proxy.invalid"}
    )
    assert "proxy.invalid" not in repr(env)

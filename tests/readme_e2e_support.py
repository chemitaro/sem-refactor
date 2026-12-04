import os
import shutil
import subprocess
from collections.abc import Mapping
from pathlib import Path

_INHERITED_VARIABLES = (
    "LANG",
    "LC_ALL",
    "LC_CTYPE",
    "TZ",
    "UV_CACHE_DIR",
    "XDG_CACHE_HOME",
    "UV_PYTHON",
    "SSL_CERT_FILE",
    "SSL_CERT_DIR",
    "NODE_EXTRA_CA_CERTS",
    "HTTP_PROXY",
    "HTTPS_PROXY",
    "NO_PROXY",
    "http_proxy",
    "https_proxy",
    "no_proxy",
)


class _SubprocessEnvironment(dict[str, str]):
    def __repr__(self) -> str:
        return "<README subprocess environment>"


def isolated_environment(
    work: Path, repository: Path, inherited: Mapping[str, str]
) -> dict[str, str]:
    env = _SubprocessEnvironment(
        (name, inherited[name]) for name in _INHERITED_VARIABLES if name in inherited
    )

    for name, directory in {
        "HOME": "home",
        "UV_TOOL_DIR": "uv-tools",
        "UV_TOOL_BIN_DIR": "uv-bin",
        "SEM_REFACTOR_STATE_DIR": "state",
        "TMPDIR": "tmp",
    }.items():
        path = work.resolve() / directory
        path.mkdir(parents=True)
        env[name] = str(path)

    venv_bin = (repository / ".venv/bin").resolve()
    search_path = [
        entry
        for entry in inherited.get("PATH", os.defpath).split(os.pathsep)
        if entry and Path(entry).resolve() != venv_bin
    ]
    env["GIT_OPTIONAL_LOCKS"] = "0"
    env["PATH"] = os.pathsep.join([env["UV_TOOL_BIN_DIR"], *search_path])
    return env


def require_tools(path: str) -> None:
    tools = ("uv", "git", "node", "npm", "jq", "python3")
    missing = [tool for tool in tools if shutil.which(tool, path=path) is None]
    if missing:
        raise RuntimeError(f"Missing README e2e tools on PATH: {', '.join(missing)}")


def run_block(name: str, body: str, env: Mapping[str, str]) -> str:
    try:
        result = subprocess.run(
            ["bash", "-e", "-u", "-o", "pipefail", "-c", body],
            cwd=env["HOME"],
            env=env,
            capture_output=True,
            text=True,
            timeout=600,
        )
    except subprocess.TimeoutExpired as exc:
        raise RuntimeError(
            f"README block {name} timed out after {exc.timeout}s\n"
            f"stdout:\n{exc.stdout!r}\nstderr:\n{exc.stderr!r}"
        ) from exc
    if result.returncode:
        raise RuntimeError(
            f"README block {name} exited with code {result.returncode}\n"
            f"stdout:\n{result.stdout}\nstderr:\n{result.stderr}"
        )
    return result.stdout

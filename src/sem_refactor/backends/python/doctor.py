import sys
from pathlib import Path
from typing import Literal, NotRequired, TypedDict

from . import environment
from .protocol import BackendError, Options


class Check(TypedDict):
    id: str
    status: Literal["ok", "warning", "error"]
    message: str
    hint: NotRequired[str]


def _rope_check() -> Check:
    try:
        version = environment.rope_version()
    except BackendError as error:
        return {
            "id": "rope",
            "status": "error",
            "message": str(error),
            "hint": "Install rope>=1.15,<2 in the CLI environment.",
        }
    return {"id": "rope", "status": "ok", "message": version}


def _venv_check(root: Path, options: Options) -> tuple[Check, Path | None]:
    try:
        venv = environment.target_venv(root, options.python_venv)
    except BackendError as error:
        return {
            "id": "target_venv",
            "status": "error",
            "message": str(error),
            "hint": "Pass an existing directory to --python-venv.",
        }, None
    if venv is None:
        return {
            "id": "target_venv",
            "status": "warning",
            "message": "No .venv found",
            "hint": "Pass --python-venv to use an existing environment.",
        }, None
    return {"id": "target_venv", "status": "ok", "message": str(venv)}, venv


def _python_check(detected: environment.PythonVersion | None) -> Check:
    if detected is None:
        return {"id": "target_python", "status": "warning", "message": "Unknown Python version"}
    message = f"{detected.text()} ({detected.source})"
    try:
        environment.check_target_python(detected)
    except BackendError:
        return {
            "id": "target_python",
            "status": "error",
            "message": message,
            "hint": "Install sem-refactor with a Python version at least as new as the target.",
        }
    return {"id": "target_python", "status": "ok", "message": message}


def _folders_check(root: Path, options: Options) -> Check:
    try:
        folders = environment.source_folders(root, options.source_roots)
    except BackendError as error:
        return {
            "id": "source_folders",
            "status": "error",
            "message": str(error),
            "hint": "Pass an existing directory within root to --source-root.",
        }
    return {"id": "source_folders", "status": "ok", "message": ", ".join(folders)}


def checks(root: Path, options: Options) -> list[Check]:
    venv_check, venv = _venv_check(root, options)
    detected = environment.target_python(root, venv) if venv_check["status"] != "error" else None
    major, minor, micro = sys.version_info[:3]
    return [
        _rope_check(),
        {
            "id": "cli_python",
            "status": "ok",
            "message": f"{major}.{minor}.{micro} ({sys.executable})",
        },
        venv_check,
        _python_check(detected),
        _folders_check(root, options),
    ]

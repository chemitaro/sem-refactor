import importlib.metadata
import importlib.util
import re
import sys
import tomllib
from dataclasses import dataclass
from pathlib import Path
from typing import cast

from .protocol import BackendError, Options


@dataclass(frozen=True)
class PythonVersion:
    version: tuple[int, int]
    source: Path

    def text(self) -> str:
        return f"{self.version[0]}.{self.version[1]}"


@dataclass(frozen=True)
class Environment:
    source_folders: tuple[str, ...]
    site_packages: tuple[Path, ...]
    rope_version: str


def source_folders(root: Path, configured: tuple[str, ...] | None) -> tuple[str, ...]:
    if configured is None:
        return (".", "src") if (root / "src").is_dir() else (".",)
    folders: list[str] = []
    for value in configured:
        try:
            folder = (root / value).resolve(strict=True)
            if folder.is_relative_to(root) and folder.is_dir():
                folders.append(folder.relative_to(root).as_posix())
                continue
        except (OSError, RuntimeError, ValueError):
            pass
        raise BackendError(
            "INVALID_REQUEST",
            "Invalid source folder",
            {
                "option": "source_roots",
                "path": value,
            },
        )
    return tuple(folders)


def target_venv(root: Path, configured: str | None) -> Path | None:
    if configured is None:
        default = root / ".venv"
        return default if default.is_dir() else None
    path = root / configured
    try:
        if configured and path.is_dir():
            return path.resolve(strict=True)
    except (OSError, RuntimeError, ValueError):
        pass
    raise BackendError(
        "INVALID_REQUEST",
        "Python environment directory does not exist",
        {
            "option": "python_venv",
            "path": configured,
        },
    )


def site_packages(venv: Path | None) -> tuple[Path, ...]:
    if venv is None:
        return ()
    return tuple(sorted(path for path in venv.glob("lib/python3.*/site-packages") if path.is_dir()))


def _venv_version(source: Path) -> tuple[int, int] | None:
    settings: dict[str, str] = {}
    for line in source.read_text(encoding="utf-8").splitlines():
        key, equals, value = line.partition("=")
        if equals:
            settings[key.strip()] = value.strip()
    value = settings.get("version_info", settings.get("version", ""))
    match = re.match(r"([0-9]+)\.([0-9]+)", value)
    return (int(match[1]), int(match[2])) if match else None


def _project_version(source: Path) -> tuple[int, int] | None:
    with source.open("rb") as stream:
        project: object = tomllib.load(stream).get("project")
    if not isinstance(project, dict):
        return None
    requires = cast(dict[str, object], project).get("requires-python")
    if not isinstance(requires, str):
        return None
    return max(
        (
            (int(match[1]), int(match[2]))
            for match in re.finditer(r"(?:^|,)\s*(?:>=|~=|==)\s*([0-9]+)\.([0-9]+)", requires)
        ),
        default=None,
    )


def target_python(root: Path, venv: Path | None) -> PythonVersion | None:
    try:
        if venv is None:
            source = root / "pyproject.toml"
            version = _project_version(source)
        else:
            source = venv / "pyvenv.cfg"
            version = _venv_version(source)
    except (OSError, ValueError):
        return None
    return PythonVersion(version, source) if version is not None else None


def check_target_python(detected: PythonVersion | None) -> None:
    if detected is not None and detected.version > sys.version_info[:2]:
        raise BackendError(
            "UNSUPPORTED_ENGINE",
            "Target Python is newer than CLI Python",
            {
                "target_python": detected.text(),
                "cli_python": f"{sys.version_info.major}.{sys.version_info.minor}",
                "source": str(detected.source),
            },
        )


def rope_version() -> str:
    version: str | None = None
    try:
        if importlib.util.find_spec("rope") is not None:
            version = importlib.metadata.version("rope")
    except (ImportError, ValueError):
        pass
    # Installed distribution metadata uses normalized release versions.
    if version is not None:
        match = re.fullmatch(r"1\.([0-9]+)(?:\.[0-9]+)*(?:\.post[0-9]+)?(?:\+[a-z0-9.]+)?", version)
        if match and int(match[1]) >= 15:
            return version
    raise BackendError(
        "UNSUPPORTED_ENGINE",
        "Rope is missing or outside the supported range",
        {
            "rope": version,
        },
    )


def resolve_environment(root: Path, options: Options) -> Environment:
    folders = source_folders(root, options.source_roots)
    venv = target_venv(root, options.python_venv)
    check_target_python(target_python(root, venv))
    return Environment(folders, site_packages(venv), rope_version())

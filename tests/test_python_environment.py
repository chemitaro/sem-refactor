import importlib.metadata
import importlib.util
import sys
from pathlib import Path

import pytest

from sem_refactor.backends.python import environment
from sem_refactor.backends.python.protocol import BackendError, Options


def test_source_folders_default_and_explicit(tmp_path: Path) -> None:
    root = tmp_path / "target"
    src = root / "src"
    src.mkdir(parents=True)
    assert environment.source_folders(root, None) == (".", "src")
    assert environment.source_folders(root, (str(src), ".")) == ("src", ".")
    for invalid in (str(tmp_path), "../", "missing"):
        with pytest.raises(BackendError) as failure:
            environment.source_folders(root, (invalid,))
        assert failure.value.code == "INVALID_REQUEST"
        assert failure.value.details["option"] == "source_roots"


def test_venv_and_site_packages(tmp_path: Path) -> None:
    root = tmp_path / "root"
    root.mkdir()
    assert environment.target_venv(root, None) is None
    with pytest.raises(BackendError) as failure:
        environment.target_venv(root, "missing")
    assert failure.value.code == "INVALID_REQUEST"
    default = root / ".venv"
    default.mkdir()
    assert environment.target_venv(root, None) == default
    assert environment.target_venv(root, ".venv") == default
    explicit = tmp_path / "external"
    first = explicit / "lib/python3.11/site-packages"
    second = explicit / "lib/python3.14/site-packages"
    for folder in (second, first):
        folder.mkdir(parents=True)
        (folder / "editable.pth").write_text(f"{root}\nimport ignored\n")
    (explicit / "lib/python3.12").mkdir()
    (explicit / "lib/python3.12/site-packages").touch()
    assert environment.site_packages(environment.target_venv(root, str(explicit))) == (
        first,
        second,
    )


@pytest.mark.parametrize(
    ("config", "version"),
    [
        ("version_info = 3.11.7.final.0\nversion = 3.14.1\n", (3, 11)),
        ("version = 3.12.1\n", (3, 12)),
        ("home = absent\n", None),
    ],
)
def test_target_python_uses_venv_config(
    tmp_path: Path, config: str, version: tuple[int, int] | None
) -> None:
    (tmp_path / "pyvenv.cfg").write_text(config)
    detected = environment.target_python(tmp_path, tmp_path)
    assert (detected.version if detected else None) == version


@pytest.mark.parametrize("bound", [">=3.12.1,<4", "~=3.12.1", "==3.12.*"])
def test_target_python_uses_project_lower_bound(tmp_path: Path, bound: str) -> None:
    (tmp_path / "pyproject.toml").write_text(f'[project]\nrequires-python = "{bound}"\n')
    detected = environment.target_python(tmp_path, None)
    assert detected is not None
    assert detected.version == (3, 12)
    assert str(detected.source).endswith("pyproject.toml")


def test_newer_target_python_is_not_supported(tmp_path: Path) -> None:
    major, minor = sys.version_info[:2]
    (tmp_path / "pyproject.toml").write_text(
        f'[project]\nrequires-python = ">={major}.{minor + 1}"\n'
    )
    with pytest.raises(BackendError) as failure:
        environment.resolve_environment(tmp_path, Options())
    assert failure.value.code == "UNSUPPORTED_ENGINE"
    assert failure.value.details["target_python"] == f"{major}.{minor + 1}"
    assert failure.value.details["cli_python"] == f"{major}.{minor}"


@pytest.mark.parametrize("version", [None, "1.14.9", "1.15.0", "1.16.1", "2.0.0"])
def test_rope_is_required(monkeypatch: pytest.MonkeyPatch, version: str | None) -> None:
    def find_spec(_name: str) -> object | None:
        return object() if version else None

    def distribution_version(_name: str) -> str | None:
        return version

    monkeypatch.setattr(importlib.util, "find_spec", find_spec)
    monkeypatch.setattr(importlib.metadata, "version", distribution_version)
    with pytest.raises(BackendError) as failure:
        environment.rope_version()
    assert failure.value.code == "UNSUPPORTED_ENGINE"
    assert "rope" in failure.value.details

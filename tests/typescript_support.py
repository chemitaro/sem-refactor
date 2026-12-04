import errno
import os
import re
import shutil
import subprocess
from pathlib import Path
from typing import Never

import pytest

TYPESCRIPT_DIR = Path(__file__).resolve().parents[1] / "backends/typescript"


def unavailable(reason: str) -> Never:
    if os.environ.get("CI"):
        pytest.fail(reason)
    pytest.skip(reason)


def require_node() -> str:
    node = shutil.which("node")
    if node is not None:
        try:
            result = subprocess.run([node, "--version"], capture_output=True, text=True, timeout=10)
            version = re.fullmatch(r"v(\d+)\.\d+\.\d+(?:[-+][^\s]+)?", result.stdout.strip())
            if result.returncode == 0 and version and int(version[1]) >= 20:
                return node
        except (OSError, subprocess.TimeoutExpired, UnicodeError):
            pass
    unavailable("TypeScript tests require Node.js 20 or later on PATH")


def require_typescript(version: str) -> Path:
    source = (TYPESCRIPT_DIR / "node_modules" / f"typescript-{version}").resolve()
    if not (source / "lib/tsserver.js").is_file():
        unavailable(
            f"Test TypeScript {version} is missing. Run pnpm install in backends/typescript."
        )
    return source


@pytest.fixture(scope="session")
def typescript_packages(tmp_path_factory: pytest.TempPathFactory) -> dict[str, Path]:
    versions = ("5.1", "5.9", "6.0")
    sources = {version: require_typescript(version) for version in versions}
    staging = tmp_path_factory.mktemp("typescript-packages")
    return {
        version: shutil.copytree(source, staging / version, symlinks=False)
        for version, source in sources.items()
    }


def _link_or_copy(source: str, destination: str) -> str:
    try:
        os.link(source, destination)
    except OSError as error:
        if error.errno not in (errno.EXDEV, errno.EPERM, errno.EACCES, errno.EMLINK, errno.ENOTSUP):
            raise
        return shutil.copy2(source, destination)
    return destination


def install_typescript(root: Path, source: Path) -> Path:
    return shutil.copytree(
        source, root / "node_modules/typescript", copy_function=_link_or_copy, symlinks=False
    )


@pytest.fixture(scope="session")
def node() -> str:
    return require_node()

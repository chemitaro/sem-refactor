import errno
import hashlib
import os
import re
import shutil
import stat
import subprocess
import time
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
    versions = ("5.1", "5.5", "5.9", "6.0")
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


def change_keeping_mtime(path: Path, started_ns: int, suffix: bytes) -> None:
    before = path.stat()
    changed = path.read_bytes() + suffix
    # A coarse filesystem clock can lag the time_ns() used to start the request.
    deadline = time.monotonic() + 1
    while True:
        path.write_bytes(changed)
        os.utime(path, ns=(before.st_atime_ns, before.st_mtime_ns))
        ctime_ns = path.stat().st_ctime_ns
        if ctime_ns >= started_ns:
            return
        assert time.monotonic() < deadline, f"ctime {ctime_ns} did not reach {started_ns}"
        time.sleep(0.001)


def tree_snapshot(root: Path) -> dict[str, tuple[int, str | None]]:
    entries: dict[str, tuple[int, str | None]] = {}
    for directory, subdirectories, files in os.walk(root, followlinks=False):
        for name in (*subdirectories, *files):
            path = Path(directory) / name
            mode = path.lstat().st_mode
            digest = None
            if stat.S_ISREG(mode):
                digest = hashlib.sha256(path.read_bytes()).hexdigest()
            elif stat.S_ISLNK(mode):
                digest = hashlib.sha256(os.fsencode(os.readlink(path))).hexdigest()
            entries[path.relative_to(root).as_posix()] = (mode, digest)
    return entries


@pytest.fixture(scope="session")
def node() -> str:
    return require_node()

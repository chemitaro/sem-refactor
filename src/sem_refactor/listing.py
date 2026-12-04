import os
import stat
import subprocess
from collections.abc import Iterator
from pathlib import Path

from .boundary import check_lexical_path, git_environment
from .errors import SemRefactorError

_EXCLUDED_DIRECTORIES = frozenset(
    {".git", ".venv", "venv", "node_modules", "__pycache__", ".tox", ".nox", "build", "dist"}
)


class ListingUnavailable(Exception):
    pass


def _git_files(root_real: Path) -> Iterator[str]:
    try:
        result = subprocess.run(
            [
                "git",
                "-C",
                str(root_real),
                "ls-files",
                "-z",
                "--cached",
                "--others",
                "--exclude-standard",
            ],
            env=git_environment(),
            capture_output=True,
            check=True,
        )
    except (OSError, subprocess.CalledProcessError) as exc:
        raise ListingUnavailable("Git could not list target files") from exc
    for path in result.stdout.split(b"\0"):
        if path:
            yield os.fsdecode(path)


def _walk_files(root_real: Path) -> Iterator[str]:
    for directory, children, filenames in os.walk(root_real, followlinks=False):
        children[:] = [child for child in children if child not in _EXCLUDED_DIRECTORIES]
        for filename in filenames:
            path = Path(directory) / filename
            try:
                mode = path.lstat().st_mode
            except OSError:
                continue
            if stat.S_ISREG(mode):
                yield path.relative_to(root_real).as_posix()


def list_files(root_real: Path, git_tops: tuple[Path, ...]) -> list[str]:
    paths = _git_files(root_real) if git_tops else _walk_files(root_real)
    accepted: set[str] = set()
    for path in paths:
        try:
            check_lexical_path(path)
        except SemRefactorError:
            continue
        accepted.add(path)
    return sorted(accepted)

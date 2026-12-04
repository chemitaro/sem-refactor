import os
import stat
import subprocess
from collections.abc import Iterable
from pathlib import Path

from .errors import SemRefactorError
from .fsrules import fold_name, relative_within, resolved_parent


def resolve_root(root: str | os.PathLike[str]) -> Path:
    if not os.fspath(root) or "\x00" in os.fspath(root):
        raise SemRefactorError("INVALID_ARGUMENT", "Invalid root directory")
    resolved = Path(os.path.realpath(root))
    if _has_git(resolved.parts):
        raise outside(os.fspath(root), "git_directory")
    if not resolved.is_dir():
        raise SemRefactorError("INVALID_ARGUMENT", "Root must be an existing directory")
    return resolved


def git_environment() -> dict[str, str]:
    return {
        key: value for key, value in os.environ.items() if key not in {"GIT_DIR", "GIT_WORK_TREE"}
    }


def git_worktree_tops(root_real: Path) -> tuple[Path, ...]:
    tops: list[Path] = []
    for parent in (root_real, *root_real.parents):
        marker = parent / ".git"
        if marker.is_dir() or marker.is_file():
            tops.append(parent)
            break

    try:
        result = subprocess.run(
            ["git", "-C", str(root_real), "rev-parse", "--show-toplevel"],
            env=git_environment(),
            check=True,
            capture_output=True,
        )
    except (OSError, subprocess.CalledProcessError):
        return tuple(tops)
    top = Path(os.path.realpath(os.fsdecode(result.stdout.removesuffix(b"\n"))))
    if top not in tops:
        tops.append(top)
    return tuple(tops)


def outside(path: str, reason: str) -> SemRefactorError:
    return SemRefactorError(
        "PATH_OUTSIDE_ROOT",
        "Path is outside the permitted boundary",
        details={"path": path, "reason": reason},
    )


def _has_git(components: Iterable[str]) -> bool:
    return any(fold_name(component, case_insensitive=True) == ".git" for component in components)


def check_lexical_path(rel: str) -> None:
    if rel.startswith("/"):
        raise outside(rel, "absolute")
    components = rel.split("/")
    if ".." in components:
        raise outside(rel, "parent_reference")
    if "." in components or "" in components or "\\" in rel or "\x00" in rel:
        raise outside(rel, "not_normalized")
    if _has_git(components):
        raise outside(rel, "git_directory")


def checked_parent(root_real: Path, git_tops: Iterable[Path], rel: str) -> Path:
    check_lexical_path(rel)
    parent = resolved_parent(root_real, rel)
    relative = relative_within(parent, root_real)
    if relative is None:
        raise outside(rel, "outside_root")
    if any(relative_within(parent, top) is None for top in git_tops):
        raise outside(rel, "outside_worktree")
    if _has_git(relative.parts):
        raise outside(rel, "git_directory")
    return relative


def symlink_source(rel: str) -> SemRefactorError:
    return SemRefactorError(
        "PATH_IS_SYMLINK", "Source path is a symbolic link", details={"path": rel}
    )


def check_paths(
    root_real: Path,
    git_tops: Iterable[Path],
    paths: Iterable[str],
    *,
    pre_paths: Iterable[str],
) -> None:
    pre = set(pre_paths)
    tops = tuple(git_tops)
    for rel in paths:
        checked_parent(root_real, tops, rel)
        if rel in pre:
            try:
                mode = (root_real / rel).lstat().st_mode
            except (FileNotFoundError, NotADirectoryError):
                continue
            if stat.S_ISLNK(mode):
                raise symlink_source(rel)

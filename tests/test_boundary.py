from pathlib import Path

import pytest

from sem_refactor import boundary
from sem_refactor.errors import SemRefactorError


@pytest.mark.parametrize(
    ("path", "reason"),
    [
        ("/abs", "absolute"),
        ("../x", "parent_reference"),
        ("./a", "not_normalized"),
        ("a//b", "not_normalized"),
        ("a/", "not_normalized"),
        ("a\\b", "not_normalized"),
        ("a\x00", "not_normalized"),
        ("", "not_normalized"),
        (".git/x", "git_directory"),
        ("sub/.GIT/x", "git_directory"),
        ("alias/config", "git_directory"),
        ("outside/new/file", "outside_root"),
    ],
)
def test_rejects_outside_paths(tmp_path: Path, path: str, reason: str) -> None:
    root = tmp_path / "root"
    root.mkdir()
    (root / ".git").mkdir()
    (root / "alias").symlink_to(".git", target_is_directory=True)
    (root / "outside").symlink_to(tmp_path, target_is_directory=True)

    with pytest.raises(SemRefactorError) as error:
        boundary.check_paths(root.resolve(), (), [path], pre_paths=())
    assert error.value.code == "PATH_OUTSIDE_ROOT"
    assert error.value.details == {"path": path, "reason": reason}


def test_pre_path_cannot_be_a_symlink(tmp_path: Path) -> None:
    (tmp_path / "path").symlink_to("missing")
    with pytest.raises(SemRefactorError) as error:
        boundary.check_paths(tmp_path.resolve(), (), ["path"], pre_paths=["path"])
    assert error.value.code == "PATH_IS_SYMLINK"
    assert error.value.details["path"] == "path"

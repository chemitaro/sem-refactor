import subprocess
from pathlib import Path

import pytest

from sem_refactor.boundary import git_worktree_tops
from sem_refactor.errors import SemRefactorError


@pytest.mark.parametrize(
    ("value", "expected"),
    [("./a.py", "a.py"), ("a//b.py", "a/b.py"), ("a/b.py/", "a/b.py"), ("{root}/a.py", "a.py")],
)
def test_normalize_path(tmp_path: Path, value: str, expected: str) -> None:
    from sem_refactor.language import normalize_arg_path

    root = tmp_path.resolve()
    assert normalize_arg_path(root, value.format(root=root)) == expected


@pytest.mark.parametrize(
    ("value", "code", "reason"),
    [
        ("{parent}/outside.py", "PATH_OUTSIDE_ROOT", "outside_root"),
        ("{root}/alias/a.py", "PATH_OUTSIDE_ROOT", "outside_root"),
        ("{root}/pkg/../a.py", "PATH_OUTSIDE_ROOT", "parent_reference"),
        ("../a.py", "PATH_OUTSIDE_ROOT", "parent_reference"),
        ("bad\\name.py", "PATH_OUTSIDE_ROOT", "not_normalized"),
        ("bad\x00name.py", "PATH_OUTSIDE_ROOT", "not_normalized"),
        ("", "PATH_OUTSIDE_ROOT", "not_normalized"),
        (".git/a.py", "PATH_OUTSIDE_ROOT", "git_directory"),
        (".", "INVALID_ARGUMENT", None),
        ("{root}", "INVALID_ARGUMENT", None),
    ],
)
def test_invalid_path(tmp_path: Path, value: str, code: str, reason: str | None) -> None:
    from sem_refactor.language import normalize_args

    root = tmp_path.resolve() / "target"
    root.mkdir()
    outside = tmp_path / "outside"
    outside.mkdir()
    (root / "alias").symlink_to(outside, target_is_directory=True)

    with pytest.raises(SemRefactorError) as error:
        normalize_args(
            "move-file",
            root,
            (),
            {
                "from": "a.py",
                "to": value.format(root=root, parent=tmp_path),
            },
        )
    assert error.value.code == code
    if reason is not None:
        assert error.value.details["reason"] == reason
    else:
        assert error.value.details["argument"]


@pytest.mark.parametrize(
    ("extension", "expected"),
    [
        (".py", "python"),
        *((suffix, "typescript") for suffix in (".ts", ".tsx", ".js", ".jsx", ".mts", ".cts")),
    ],
)
def test_extension_dispatch(tmp_path: Path, extension: str, expected: str) -> None:
    from sem_refactor.language import detect_language

    assert detect_language(tmp_path.resolve(), (), f"test{extension}", None) == expected
    assert detect_language(tmp_path.resolve(), (), "unknown.ext", "typescript") == "typescript"


@pytest.mark.parametrize("git", [False, True])
def test_directory_dispatch(tmp_path: Path, git: bool) -> None:
    from sem_refactor.language import detect_language

    root = tmp_path.resolve()
    subdir = root / "actual" / "sub"
    subdir.mkdir(parents=True)
    (root / "alias").symlink_to(root / "actual", target_is_directory=True)
    (subdir / "a.py").touch()
    ignored = subdir / "node_modules"
    ignored.mkdir()
    (ignored / "bad.ts").touch()
    if git:
        subprocess.run(["git", "init", "-q", str(root)], check=True)
        (root / ".gitignore").write_text("node_modules/\n")
    tops = git_worktree_tops(root)
    assert bool(tops) is git
    assert detect_language(root, tops, "alias/sub", None) == "python"
    (subdir / "b.ts").touch()
    with pytest.raises(SemRefactorError) as error:
        detect_language(root, tops, "alias/sub", None)
    assert error.value.code == "LANGUAGE_AMBIGUOUS"
    assert error.value.details == {"path": "alias/sub", "languages": ["python", "typescript"]}


def test_git_listing_failure_is_ambiguous(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> None:
    from sem_refactor.language import detect_language

    root = tmp_path.resolve() / "target"
    (root / "pkg").mkdir(parents=True)
    (root / "pkg" / "a.py").touch()
    subprocess.run(["git", "init", "-q", str(root)], check=True)
    monkeypatch.setenv("PATH", str(tmp_path))
    with pytest.raises(SemRefactorError) as error:
        detect_language(root, git_worktree_tops(root), "pkg", None)
    assert error.value.code == "LANGUAGE_AMBIGUOUS"
    assert error.value.details["reason"] == "listing_unavailable"


@pytest.mark.parametrize("path", ["empty", "unknown.ext", "uppercase.PY"])
def test_no_language_is_ambiguous(tmp_path: Path, path: str) -> None:
    from sem_refactor.language import detect_language

    (tmp_path / "empty").mkdir()
    with pytest.raises(SemRefactorError) as error:
        detect_language(tmp_path.resolve(), (), path, None)
    assert error.value.code == "LANGUAGE_AMBIGUOUS"
    assert error.value.details == {"path": path, "languages": []}

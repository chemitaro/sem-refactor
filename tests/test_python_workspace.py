import hashlib
import os
import shutil
import subprocess
import time
from pathlib import Path

import pytest

from sem_refactor.backends.python import workspace
from sem_refactor.backends.python.environment import Environment
from sem_refactor.backends.python.protocol import BackendError
from sem_refactor.changeplan import check_destinations, check_sources, parse_change_plan


@pytest.fixture
def roots(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> tuple[Path, Path]:
    root = (tmp_path / "target").resolve()
    cwd = (tmp_path / "state" / "tmp").resolve()
    root.mkdir()
    cwd.mkdir(parents=True)
    monkeypatch.setenv("SEM_REFACTOR_STATE_DIR", str(cwd.parent))
    return root, cwd


def test_conversion_preserves_original_paths_and_bytes(roots: tuple[Path, Path]) -> None:
    root, cwd = roots
    original = {
        "a.py": b"old = 1\r\n",
        "folder/b.py": b"b = 2\n",
        "folder/nested/c.pyi": b"c: int\n",
        "unused.py": b"",
        "kept.py": b"kept = 3\n",
    }
    for path, data in original.items():
        target = root / path
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(data)

    def operate(shadow: Path, _env: Environment) -> workspace.OperationResult:
        assert shadow.parent == cwd
        assert (shadow / "a.py").read_bytes() == original["a.py"]
        (shadow / "a.py").write_bytes(b"new = 1\r\n")
        (shadow / "a.py").rename(shadow / "renamed.py")
        (shadow / "folder").rename(shadow / "moved")
        (shadow / "new.py").write_bytes(b"created = 3\r\n")
        (shadow / "unused.py").unlink()
        (shadow / "temporary.py").touch()
        (shadow / "temporary.py").unlink()
        return workspace.OperationResult(
            events=(
                workspace.ResourceEvent("move", "a.py", "renamed.py"),
                workspace.ResourceEvent("move", "folder/b.py", "moved/b.py"),
                workspace.ResourceEvent("move", "folder/nested/c.pyi", "moved/nested/c.pyi"),
                workspace.ResourceEvent("create", "new.py"),
                workspace.ResourceEvent("remove", "unused.py"),
                workspace.ResourceEvent("create", "temporary.py"),
                workspace.ResourceEvent("remove", "temporary.py"),
            )
        )

    result = workspace.build_plan(
        root, cwd, time.time_ns(), Environment((".",), (), "1.16.0"), operate
    )
    plan = parse_change_plan(result.changes | {"warnings": list(result.warnings), "conflicts": []})
    check_sources(root, plan)
    check_destinations(root, plan)
    assert [(edit.path, edit.new_content) for edit in plan.edits] == [("a.py", "new = 1\r\n")]
    assert [(move.source, move.destination) for move in plan.moves] == [
        ("a.py", "renamed.py"),
        ("folder/b.py", "moved/b.py"),
        ("folder/nested/c.pyi", "moved/nested/c.pyi"),
    ]
    assert [(create.path, create.content) for create in plan.creates] == [
        ("new.py", "created = 3\r\n")
    ]
    assert plan.deletes == ("unused.py",)
    assert plan.base_hashes == {
        path: "sha256:" + hashlib.sha256(data).hexdigest()
        for path, data in original.items()
        if path != "kept.py"
    }
    assert {path: (root / path).read_bytes() for path in original} == original
    assert list(cwd.iterdir()) == []


@pytest.mark.parametrize("use_git", [False, True])
def test_file_listing_excludes_ignored_paths_and_symlinks(
    roots: tuple[Path, Path], monkeypatch: pytest.MonkeyPatch, use_git: bool
) -> None:
    root, cwd = roots
    (root / "kept.py").write_text("kept = 1")
    (root / "stub.pyi").write_text("kept: int")
    (root / "readme.md").touch()
    (root / "build").mkdir()
    (root / "build/not_listed.py").touch()
    outside = cwd.parent / "outside"
    outside.mkdir()
    (outside / "external.py").touch()
    (root / "link.py").symlink_to(outside / "external.py")
    if use_git:
        tracked = root / "tracked"
        tracked.mkdir()
        (tracked / "external.py").touch()
        subprocess.run(["git", "init", "-q", str(root)], check=True)
        subprocess.run(["git", "-C", str(root), "add", "--", "tracked/external.py"], check=True)
        shutil.rmtree(tracked)
        tracked.symlink_to(outside)
        (root / ".gitignore").write_text("build/\n")
        monkeypatch.setenv("GIT_INDEX_FILE", str(outside / "missing"))
        monkeypatch.setenv("GIT_DIR", str(outside / "missing"))
    else:
        (root / "tracked").symlink_to(outside)

    def operate(shadow: Path, _env: Environment) -> workspace.OperationResult:
        assert [path.name for path in sorted(shadow.iterdir())] == ["kept.py", "stub.pyi"]
        return workspace.OperationResult()

    result = workspace.build_plan(
        root, cwd, time.time_ns(), Environment((".",), (), "1.16"), operate
    )
    assert result.changes["base_hashes"] == {}
    assert list(cwd.iterdir()) == []


def test_git_listing_failure_has_no_walk_fallback(
    roots: tuple[Path, Path], monkeypatch: pytest.MonkeyPatch
) -> None:
    root, cwd = roots
    (root / ".git").mkdir()
    (root / "would_be_listed.py").touch()
    monkeypatch.setenv("PATH", str(cwd))

    def operate(_shadow: Path, _env: Environment) -> workspace.OperationResult:
        pytest.fail("Git listing failure must stop planning")

    with pytest.raises(BackendError) as failure:
        workspace.build_plan(root, cwd, time.time_ns(), Environment((".",), (), "1.16"), operate)
    assert failure.value.code == "UNSUPPORTED_ENGINE"
    assert failure.value.details == {"reason": "git_listing_unavailable"}
    assert list(cwd.iterdir()) == []


def test_unrepresentable_edit_still_cleans_shadow(roots: tuple[Path, Path]) -> None:
    root, cwd = roots
    (root / "a.py").write_bytes(b"old = 1\n")

    def operate(shadow: Path, _env: Environment) -> workspace.OperationResult:
        (shadow / "a.py").write_bytes(b"\xff")
        return workspace.OperationResult()

    with pytest.raises(BackendError) as failure:
        workspace.build_plan(root, cwd, time.time_ns(), Environment((".",), (), "1.16"), operate)
    assert failure.value.code == "UNSUPPORTED_TARGET"
    assert failure.value.details == {"path": "a.py"}
    assert list(cwd.iterdir()) == []
    assert (root / "a.py").read_bytes() == b"old = 1\n"


@pytest.mark.parametrize("mutate", [False, True])
def test_race_detects_changes_even_with_original_mtime(
    roots: tuple[Path, Path], mutate: bool
) -> None:
    root, cwd = roots
    source = root / "a.py"
    source.write_text("old = 1")
    original = source.stat()
    started = time.time_ns()

    def operate(shadow: Path, _env: Environment) -> workspace.OperationResult:
        (shadow / "a.py").write_text("new = 1")
        if mutate:
            source.write_text("old = 2")
            os.utime(source, ns=(original.st_atime_ns, original.st_mtime_ns))
        return workspace.OperationResult()

    env = Environment((".",), (), "1.16")
    if mutate:
        with pytest.raises(BackendError) as failure:
            workspace.build_plan(root, cwd, started, env, operate)
        assert failure.value.code == "BACKEND_RACE"
        assert failure.value.details == {"paths": ["a.py"]}
    else:
        result = workspace.build_plan(root, cwd, started, env, operate)
        assert result.changes["edits"] == [{"path": "a.py", "new_content": "new = 1"}]
    assert list(cwd.iterdir()) == []


def test_real_rope_project_applies_creation_in_shadow(roots: tuple[Path, Path]) -> None:
    from sem_refactor.backends.python.engine import open_project

    root, cwd = roots
    (root / "a.py").write_bytes(b"assignment = 1\r\n")
    (root / "src").mkdir()

    def operate(shadow: Path, env: Environment) -> workspace.OperationResult:
        with open_project(shadow, env) as project:
            assert project.read_source("a.py") == "assignment = 1\n"
            events = project.create_file("src/new.py")
        assert (shadow / "src/new.py").read_bytes() == b""
        assert not (shadow / ".ropeproject").exists()
        return workspace.OperationResult(events=events)

    result = workspace.build_plan(
        root, cwd, time.time_ns(), Environment((".", "src"), (), "1.16"), operate
    )
    assert result.changes["creates"] == [{"path": "src/new.py", "content": ""}]
    assert not list((root / "src").iterdir())
    assert list(cwd.iterdir()) == []


def test_real_rope_applies_nested_resource_changes(roots: tuple[Path, Path]) -> None:
    from sem_refactor.backends.python.engine import open_project

    root, cwd = roots
    original = {
        "old.py": b"old = 1\r\n",
        "package/__init__.py": b"",
        "package/nested/value.pyi": b"old: int\n",
        "obsolete/__init__.py": b"",
        "obsolete/nested/unused.py": b"unused = 1\n",
    }
    for path, content in original.items():
        file = root / path
        file.parent.mkdir(parents=True, exist_ok=True)
        file.write_bytes(content)

    def operate(shadow: Path, env: Environment) -> workspace.OperationResult:
        with open_project(shadow, env) as project:
            changes = project.changes()
            changes.edit("old.py", "new = 1\n")
            changes.move("old.py", "renamed.py")
            changes.move("package", "reordered")
            changes.remove("obsolete")
            events = project.apply_changes(changes)
        assert events == (
            workspace.ResourceEvent("move", "old.py", "renamed.py"),
            workspace.ResourceEvent("move", "package/__init__.py", "reordered/__init__.py"),
            workspace.ResourceEvent(
                "move", "package/nested/value.pyi", "reordered/nested/value.pyi"
            ),
            workspace.ResourceEvent("remove", "obsolete/__init__.py"),
            workspace.ResourceEvent("remove", "obsolete/nested/unused.py"),
        )
        return workspace.OperationResult(events=events)

    result = workspace.build_plan(
        root, cwd, time.time_ns(), Environment((".",), (), "1.16"), operate
    )
    plan = parse_change_plan(result.changes | {"warnings": [], "conflicts": []})
    check_sources(root, plan)
    check_destinations(root, plan)
    assert [(edit.path, edit.new_content) for edit in plan.edits] == [("old.py", "new = 1\r\n")]
    assert [(move.source, move.destination) for move in plan.moves] == [
        ("old.py", "renamed.py"),
        ("package/__init__.py", "reordered/__init__.py"),
        ("package/nested/value.pyi", "reordered/nested/value.pyi"),
    ]
    assert plan.deletes == ("obsolete/__init__.py", "obsolete/nested/unused.py")
    assert {path: (root / path).read_bytes() for path in original} == original
    assert list(cwd.iterdir()) == []

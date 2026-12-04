import errno
import hashlib
import json
import os
import stat
import subprocess
from datetime import UTC, datetime
from pathlib import Path
from zipfile import ZipFile

import pytest

from sem_refactor import fsrules
from sem_refactor import skill_installer as installer
from sem_refactor.errors import SemRefactorError

ROOT = Path(__file__).resolve().parents[1]
SKILL = ROOT / "skills/semantic-refactoring"
RECORD = ".sem-refactor-skill.json"


def test_bundle_reads_canonical_skill_files() -> None:
    bundle = installer.bundled_skill()
    assert list(bundle.files) == ["SKILL.md", "scripts/sem-refactor"]
    for name, bundled_file in bundle.files.items():
        assert bundled_file.data == (SKILL / name).read_bytes()
        assert bundled_file.executable is (name == "scripts/sem-refactor")


def test_wheel_contains_the_canonical_skill(tmp_path: Path) -> None:
    subprocess.run(
        ["uv", "build", "--wheel", "--out-dir", str(tmp_path)], cwd=ROOT, check=True, timeout=90
    )
    (artifact,) = tmp_path.glob("*.whl")
    prefix = "sem_refactor/_skill/semantic-refactoring/"
    with ZipFile(artifact) as wheel:
        bundled = {
            name.removeprefix(prefix) for name in wheel.namelist() if name.startswith(prefix)
        }
        assert bundled == {"SKILL.md", "scripts/sem-refactor"}
        for name in bundled:
            assert wheel.read(prefix + name) == (SKILL / name).read_bytes()


def _snapshot(root: Path) -> dict[str, tuple[bytes, int, int]]:
    return {
        path.relative_to(root).as_posix(): (
            path.read_bytes(),
            path.stat().st_mtime_ns,
            stat.S_IMODE(path.stat().st_mode),
        )
        for path in root.rglob("*")
        if path.is_file()
    }


def test_install_defaults_to_home_and_reinstall_preserves_mtime() -> None:
    target = Path(os.environ["HOME"]) / ".agents/skills"
    dest = target / SKILL.name
    result = installer.install_skill(None, dry_run=False, force=False)
    assert result["target"] == str(dest)
    assert result["changed"] is True
    assert result["previous_version"] is None
    assert result["files"]["created"] == ["SKILL.md", "scripts/sem-refactor"]
    assert stat.S_IMODE((dest / "scripts/sem-refactor").stat().st_mode) == 0o755
    assert stat.S_IMODE((dest / "SKILL.md").stat().st_mode) == 0o644
    assert stat.S_IMODE(dest.stat().st_mode) == 0o755
    snapshot = _snapshot(dest)
    assert json.loads((dest / RECORD).read_bytes()) == {
        "version": result["version"],
        "files": {
            name: f"sha256:{hashlib.sha256((SKILL / name).read_bytes()).hexdigest()}"
            for name in ("SKILL.md", "scripts/sem-refactor")
        },
    }
    result = installer.install_skill(None, dry_run=False, force=False)
    assert result["changed"] is False
    assert result["previous_version"] == result["version"]
    assert result["files"]["unchanged"] == ["SKILL.md", "scripts/sem-refactor"]
    assert snapshot == _snapshot(dest)


def test_update_replaces_managed_files_and_preserves_user_files(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    target = tmp_path / "custom" / "skills"
    original = installer.bundled_skill()
    legacy = installer.SkillBundle(
        "legacy", {**original.files, "retired.txt": installer.BundledFile(b"retired", False)}
    )
    monkeypatch.setattr(installer, "bundled_skill", lambda: legacy)
    first = installer.install_skill(str(target), dry_run=False, force=False)
    dest = target / SKILL.name
    assert first["target"] == str(dest)
    (dest / "notes.md").write_bytes(b"notes")
    (dest / "sub").mkdir()
    (dest / "sub/x.txt").write_bytes(b"x")
    (dest / "empty").mkdir()
    users = {
        name: data for name, data in _snapshot(dest).items() if name in {"notes.md", "sub/x.txt"}
    }

    updated = installer.SkillBundle(
        "next", {**original.files, "SKILL.md": installer.BundledFile(b"updated", False)}
    )
    monkeypatch.setattr(installer, "bundled_skill", lambda: updated)
    result = installer.install_skill(str(target), dry_run=False, force=False)
    assert result["previous_version"] == "legacy"
    assert result["changed"] is True
    assert result["files"] == {
        "created": [],
        "updated": ["SKILL.md"],
        "unchanged": ["scripts/sem-refactor"],
        "deleted": ["retired.txt"],
        "conflicts": [],
        "preserved": ["notes.md", "sub/x.txt"],
    }
    assert (dest / "SKILL.md").read_bytes() == b"updated"
    assert not (dest / "retired.txt").exists()
    assert (dest / "empty").is_dir()
    assert {name: _snapshot(dest)[name] for name in users} == users


def test_identical_unrecorded_file_is_adopted(tmp_path: Path) -> None:
    dest = tmp_path / SKILL.name
    dest.mkdir()
    (dest / "SKILL.md").write_bytes((SKILL / "SKILL.md").read_bytes())

    result = installer.install_skill(str(tmp_path), dry_run=False, force=False)

    assert result["previous_version"] is None
    assert result["files"]["unchanged"] == ["SKILL.md"]
    assert result["files"]["created"] == ["scripts/sem-refactor"]
    assert (dest / RECORD).is_file()


@pytest.mark.parametrize("kind", ["managed", "unrecorded", "retired"])
def test_conflicts_require_force_and_dry_run_leaves_the_tree_alone(
    kind: str, tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    dest = tmp_path / SKILL.name
    name = "retired.txt" if kind == "retired" else "SKILL.md"
    if kind == "unrecorded":
        dest.mkdir()
    else:
        original = installer.bundled_skill()
        if kind == "retired":
            legacy = installer.SkillBundle(
                "old", {**original.files, name: installer.BundledFile(b"original", False)}
            )
            monkeypatch.setattr(installer, "bundled_skill", lambda: legacy)
        installer.install_skill(str(tmp_path), dry_run=False, force=False)
        monkeypatch.setattr(installer, "bundled_skill", lambda: original)
    (dest / name).write_bytes(b"user changes")
    before = _snapshot(dest)

    result = installer.install_skill(str(tmp_path), dry_run=True, force=False)
    assert result["requires_force"] is True
    assert result["changed"] is True
    assert result["files"]["conflicts"] == [name]
    assert result["backup_dir"] is None
    assert _snapshot(dest) == before

    with pytest.raises(SemRefactorError) as refused:
        installer.install_skill(str(tmp_path), dry_run=False, force=False)
    assert refused.value.code == "SKILL_CONFLICT"
    assert refused.value.exit_code == 3
    assert refused.value.details == {"target": str(dest), "conflicts": [name]}
    assert refused.value.hint and "--force" in refused.value.hint
    assert _snapshot(dest) == before
    assert not Path(os.environ["SEM_REFACTOR_STATE_DIR"]).exists()


def test_dry_run_does_not_create_target_or_state(tmp_path: Path) -> None:
    target = tmp_path / "missing"
    result = installer.install_skill(str(target), dry_run=True, force=True)
    assert result["files"]["created"] == ["SKILL.md", "scripts/sem-refactor"]
    assert result["requires_force"] is False
    assert result["dry_run"] is True
    assert result["backup_dir"] is None
    assert not target.exists()
    assert not Path(os.environ["SEM_REFACTOR_STATE_DIR"]).exists()


@pytest.mark.parametrize(
    ("kind", "reason"),
    [
        ("dest-link", "symlink"),
        ("dest-file", "not_directory"),
        ("nested-link", "symlink"),
        ("nested-fifo", "special_file"),
        ("target-file", "target_not_directory"),
        ("target-readonly", "not_writable"),
    ],
)
def test_unsafe_targets_are_refused_even_with_force_and_dry_run(
    kind: str, reason: str, tmp_path: Path
) -> None:
    outside = tmp_path / "other"
    outside.mkdir()
    (outside / "kept").write_bytes(b"unchanged")
    outside_before = _snapshot(outside)
    target = tmp_path / "target"
    dest = target / SKILL.name
    if kind == "target-file":
        target.write_bytes(b"target file")
        unsafe = target
    else:
        target.mkdir()
        unsafe = dest
        if kind == "dest-link":
            dest.symlink_to(outside, target_is_directory=True)
        elif kind == "dest-file":
            dest.write_bytes(b"dest file")
        elif kind == "target-readonly":
            if os.geteuid() == 0:
                pytest.skip("root can write to the target")
            target.chmod(0o500)
            unsafe = target
        else:
            dest.mkdir()
            unsafe = dest / "nested"
            if kind == "nested-link":
                unsafe.symlink_to(outside, target_is_directory=True)
            else:
                os.mkfifo(unsafe)
    before = sorted((str(path), path.lstat().st_mode) for path in target.rglob("*"))
    try:
        for force, dry_run in ((False, False), (True, False), (True, True)):
            with pytest.raises(SemRefactorError) as refused:
                installer.install_skill(str(target), force=force, dry_run=dry_run)
            assert refused.value.code == "SKILL_TARGET_UNSAFE"
            assert refused.value.exit_code == 3
            assert refused.value.details == {"path": str(unsafe), "reason": reason}
            assert sorted((str(path), path.lstat().st_mode) for path in target.rglob("*")) == before
            assert _snapshot(outside) == outside_before
            assert not Path(os.environ["SEM_REFACTOR_STATE_DIR"]).exists()
    finally:
        if kind == "target-readonly":
            target.chmod(0o700)


def test_target_symlink_is_allowed(tmp_path: Path) -> None:
    real = tmp_path / "real"
    real.mkdir()
    target = tmp_path / "target"
    target.symlink_to(real, target_is_directory=True)

    result = installer.install_skill(str(target), dry_run=False, force=False)
    assert result["target"] == str(target / SKILL.name)
    assert (real / SKILL.name / "SKILL.md").is_file()


@pytest.mark.parametrize("kind", ["managed", "retired", "shape", "record_directory"])
def test_force_backs_up_conflict_files_and_directory_trees(
    kind: str, tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    target = tmp_path / "target"
    dest = target / SKILL.name
    if kind in {"managed", "retired"}:
        installer.install_skill(str(target), dry_run=False, force=False)
        name = "SKILL.md" if kind == "managed" else "retired.txt"
        conflict = dest / name
        conflict.write_bytes(b"changed")
        conflict.chmod(0o700)
        if kind == "retired":
            record = json.loads((dest / RECORD).read_bytes())
            record["files"][name] = f"sha256:{hashlib.sha256(b'original').hexdigest()}"
            (dest / RECORD).write_text(json.dumps(record), encoding="utf-8")
        conflicts = [name]
        backups = {name: b"changed"}
    else:
        directory = dest / ("SKILL.md" if kind == "shape" else RECORD)
        (directory / "nested").mkdir(parents=True)
        (directory / "nested/notes.txt").write_bytes(b"notes")
        conflicts = [f"{directory.name}/"]
        backups = {f"{directory.name}/nested/notes.txt": b"notes"}
        if kind == "shape":
            (dest / "scripts").write_bytes(b"blocked scripts directory")
            conflicts.append("scripts")
            backups["scripts"] = b"blocked scripts directory"
        else:
            bundle = installer.bundled_skill()
            monkeypatch.setattr(
                installer, "bundled_skill", lambda: installer.SkillBundle("next", bundle.files)
            )

    before = _snapshot(dest)
    with pytest.raises(SemRefactorError) as refused:
        installer.install_skill(str(target), dry_run=False, force=False)
    assert refused.value.code == "SKILL_CONFLICT"
    assert refused.value.details["conflicts"] == conflicts
    assert _snapshot(dest) == before

    when = datetime(2026, 12, 4, 15, 30, 5, tzinfo=UTC)
    result = installer.install_skill(str(target), dry_run=False, force=True, now=when)
    assert result["requires_force"] is True
    assert result["files"]["conflicts"] == conflicts
    assert result["files"]["preserved"] == []
    if kind == "record_directory":
        assert [warning["code"] for warning in result["warnings"]] == ["SKILL_RECORD_INVALID"]
        assert result["version"] == "next"
        assert result["previous_version"] is None
    state = Path(os.environ["SEM_REFACTOR_STATE_DIR"]).resolve()
    backup_dir = result["backup_dir"]
    assert backup_dir is not None
    backup = Path(backup_dir)
    bucket, timestamp, skill = backup.relative_to(state).parts
    assert (bucket, skill) == ("skill-backups", SKILL.name)
    assert timestamp.startswith("20261204T153005Z-")
    assert len(timestamp.rsplit("-", 1)[1]) == 8
    int(timestamp.rsplit("-", 1)[1], 16)
    assert {name: data for name, (data, _, _) in _snapshot(backup).items()} == backups
    for name in backups:
        assert _snapshot(backup)[name][2] == before[name][2]
    assert (dest / "SKILL.md").read_bytes() == (SKILL / "SKILL.md").read_bytes()
    assert (dest / "scripts/sem-refactor").is_file()
    assert (dest / RECORD).is_file()
    assert not (dest / "retired.txt").exists()


@pytest.mark.parametrize(
    "bad_key", [None, "../x", "absolute", "a//b", "a/./b", "a\\b", "a\x00b", RECORD]
)
def test_invalid_record_paths_are_never_used_to_read_or_back_up_files(
    bad_key: str | None, tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    outside = tmp_path / "x"
    outside.write_bytes(b"outside")
    dest = tmp_path / SKILL.name
    dest.mkdir()
    (dest / "SKILL.md").write_bytes(b"changed")
    key = str(outside) if bad_key == "absolute" else bad_key
    content = (
        "invalid json"
        if key is None
        else json.dumps({"version": "old", "files": {key: "sha256:" + "0" * 64}})
    )
    (dest / RECORD).write_text(content, encoding="utf-8")
    read_bytes = Path.read_bytes

    def guard_reads(path: Path) -> bytes:
        assert path.resolve() != outside.resolve(), "installer read outside the skill directory"
        return read_bytes(path)

    monkeypatch.setattr(Path, "read_bytes", guard_reads)
    result = installer.install_skill(str(tmp_path), dry_run=False, force=True)
    assert result["previous_version"] is None
    assert [warning["code"] for warning in result["warnings"]] == ["SKILL_RECORD_INVALID"]
    backup_dir = result["backup_dir"]
    assert backup_dir is not None
    assert list(_snapshot(Path(backup_dir))) == ["SKILL.md"]
    assert read_bytes(outside) == b"outside"
    state = Path(os.environ["SEM_REFACTOR_STATE_DIR"])
    assert list(_snapshot(state)) == [
        Path(backup_dir).relative_to(state.resolve()).joinpath("SKILL.md").as_posix()
    ]


@pytest.mark.parametrize("mode", ["conflict", "reinstall", "dry-run", "state-is-ancestor"])
def test_force_checks_state_nesting_without_writing(mode: str, tmp_path: Path) -> None:
    target = tmp_path / "target"
    installer.install_skill(str(target), dry_run=False, force=False)
    dest = target / SKILL.name
    if mode == "conflict":
        (dest / "SKILL.md").write_bytes(b"changed")
    before = _snapshot(target)
    state = target if mode == "state-is-ancestor" else dest / "state"
    with pytest.raises(SemRefactorError) as refused:
        installer.install_skill(
            str(target),
            dry_run=mode == "dry-run",
            force=True,
            env={"SEM_REFACTOR_STATE_DIR": str(state)},
        )
    assert refused.value.code == "STATE_DIR_INSIDE_TARGET"
    assert refused.value.exit_code == 3
    assert _snapshot(target) == before
    assert not (dest / "state").exists()


@pytest.mark.parametrize("mode", ["first-install", "conflict", "reinstall", "dry-run"])
@pytest.mark.parametrize("state_location", ["target-alias", "under-destination-alias"])
def test_force_rejects_case_alias_overlap_without_writing(
    mode: str, state_location: str, tmp_path: Path
) -> None:
    if not fsrules.is_case_insensitive(tmp_path):
        pytest.skip("The temporary filesystem distinguishes case")
    target = tmp_path / "target"
    dest = target / SKILL.name
    if mode != "first-install":
        installer.install_skill(str(target), dry_run=False, force=False)
    if mode == "conflict":
        (dest / "SKILL.md").write_bytes(b"user edits")
    state = (
        tmp_path / "TARGET"
        if state_location == "target-alias"
        else target / SKILL.name.upper() / "state"
    )
    before_files = _snapshot(tmp_path)
    before_paths = set(tmp_path.rglob("*"))

    with pytest.raises(SemRefactorError) as refused:
        installer.install_skill(
            str(target),
            dry_run=mode == "dry-run",
            force=True,
            env={"SEM_REFACTOR_STATE_DIR": str(state)},
        )

    assert refused.value.code == "STATE_DIR_INSIDE_TARGET"
    assert refused.value.exit_code == 3
    assert _snapshot(tmp_path) == before_files
    assert set(tmp_path.rglob("*")) == before_paths


@pytest.mark.parametrize("case_insensitive", [False, True])
@pytest.mark.parametrize(
    ("root_name", "path_name"), [("Skill", "skill"), ("caf\u00e9", "cafe\u0301")]
)
def test_paths_overlap_folds_missing_components_only_on_case_insensitive_fs(
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
    case_insensitive: bool,
    root_name: str,
    path_name: str,
) -> None:
    # Both aliases are absent, so samefile cannot hide whether the fallback folds them.
    root = tmp_path / "missing" / root_name
    path = tmp_path / "missing" / path_name / "state"

    def probe(anchor: Path) -> bool:
        assert anchor == tmp_path
        return case_insensitive

    monkeypatch.setattr(fsrules, "is_case_insensitive", probe)
    assert installer._paths_overlap(path, root) == case_insensitive  # pyright: ignore[reportPrivateUsage]
    assert not installer._paths_overlap(root, path)  # pyright: ignore[reportPrivateUsage]


@pytest.mark.parametrize(
    ("relative", "overlaps"),
    [("state", True), ("state/tmp", True), ("outside", False), ("state2", False)],
)
def test_paths_overlap_compares_whole_components(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, relative: str, overlaps: bool
) -> None:
    def probe(_anchor: Path) -> bool:
        return True

    monkeypatch.setattr(fsrules, "is_case_insensitive", probe)
    result = installer._paths_overlap(tmp_path / relative, tmp_path / "state")  # pyright: ignore[reportPrivateUsage]
    assert result is overlaps


def test_force_accepts_distinct_case_on_case_sensitive_fs(tmp_path: Path) -> None:
    if fsrules.is_case_insensitive(tmp_path):
        pytest.skip("The temporary filesystem aliases case variants")
    target = tmp_path / "Target"
    state = tmp_path / "target"
    dest = target / SKILL.name
    installer.install_skill(str(target), dry_run=False, force=False)
    (dest / "SKILL.md").write_bytes(b"user edits")

    result = installer.install_skill(
        str(target), dry_run=False, force=True, env={"SEM_REFACTOR_STATE_DIR": str(state)}
    )

    backup = result["backup_dir"]
    assert backup is not None
    assert Path(backup).is_relative_to(state.resolve())
    assert (Path(backup) / "SKILL.md").read_bytes() == b"user edits"
    assert (dest / "SKILL.md").read_bytes() == (SKILL / "SKILL.md").read_bytes()


def test_force_rejects_unknown_overlap_without_writing(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    target = tmp_path / "target"
    state = tmp_path / "state"

    def inaccessible(_anchor: Path) -> bool:
        raise PermissionError("Cannot inspect the filesystem")

    monkeypatch.setattr(fsrules, "is_case_insensitive", inaccessible)
    with pytest.raises(SemRefactorError) as refused:
        installer.install_skill(
            str(target), dry_run=False, force=True, env={"SEM_REFACTOR_STATE_DIR": str(state)}
        )

    assert refused.value.code == "STATE_DIR_INSIDE_TARGET"
    assert refused.value.exit_code == 3
    assert not target.exists()
    assert not state.exists()


def test_unwritable_state_refuses_force_without_writing_the_target(tmp_path: Path) -> None:
    target = tmp_path / "target"
    dest = target / SKILL.name
    dest.mkdir(parents=True)
    (dest / "SKILL.md").write_bytes(b"changed")
    state = tmp_path / "state"
    state.write_bytes(b"obstruction")
    before = _snapshot(target)
    with pytest.raises(SemRefactorError) as refused:
        installer.install_skill(
            str(target),
            dry_run=False,
            force=True,
            env={"SEM_REFACTOR_STATE_DIR": str(state / "nested")},
        )
    assert refused.value.code == "STATE_DIR_UNWRITABLE"
    assert refused.value.exit_code == 4
    assert _snapshot(target) == before
    assert state.read_bytes() == b"obstruction"


@pytest.mark.parametrize("existing", [False, True], ids=["first-install", "update"])
@pytest.mark.parametrize("failure", ["write", "rename", "interrupt", "published-interrupt"])
def test_install_restores_previous_tree_when_writing_or_renaming_fails(
    existing: bool, failure: str, tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    target = tmp_path / "target"
    dest = target / SKILL.name
    original = installer.bundled_skill()
    if existing:
        installer.install_skill(str(target), dry_run=False, force=False)
        (dest / "kept").mkdir()
        (dest / "notes.txt").write_bytes(b"notes")
    before = _snapshot(dest)
    entries_before = sorted(path.relative_to(dest) for path in dest.rglob("*"))
    updated = installer.SkillBundle(
        "new", {**original.files, "SKILL.md": installer.BundledFile(b"new content", False)}
    )
    monkeypatch.setattr(installer, "bundled_skill", lambda: updated)
    if failure == "write":

        def fail_writing_tree(stage: Path, bundle: installer.SkillBundle, _plan: object) -> None:
            for name, file in bundle.files.items():
                path = stage / name
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_bytes(file.data)
            raise OSError(errno.ENOSPC, "test write failure")

        monkeypatch.setattr(installer, "_write_tree", fail_writing_tree)
    else:
        rename = os.rename

        def fail_publish(source: Path, destination: Path) -> None:
            if source.name.startswith(".semantic-refactoring.tmp-") and destination == dest:
                if failure == "interrupt":
                    raise KeyboardInterrupt
                if failure == "published-interrupt":
                    rename(source, destination)
                    raise KeyboardInterrupt
                raise OSError(errno.EIO, "test rename failure")
            rename(source, destination)

        monkeypatch.setattr(os, "rename", fail_publish)

    if failure in {"interrupt", "published-interrupt"}:
        with pytest.raises(KeyboardInterrupt):
            installer.install_skill(str(target), dry_run=False, force=False)
    else:
        with pytest.raises(SemRefactorError) as failed:
            installer.install_skill(str(target), dry_run=False, force=False)
        assert failed.value.code == "SKILL_TARGET_UNSAFE"
        assert failed.value.details["reason"] == "write_failed"
        assert failed.value.details["errno"] == (errno.ENOSPC if failure == "write" else errno.EIO)

    assert not list(target.glob(".semantic-refactoring.*-*"))
    assert dest.exists() is existing
    assert _snapshot(dest) == before
    assert sorted(path.relative_to(dest) for path in dest.rglob("*")) == entries_before


def test_rollback_keeps_old_copy_and_concurrent_dest_when_restore_fails(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    dest = tmp_path / SKILL.name
    installer.install_skill(str(tmp_path), dry_run=False, force=False)
    before = _snapshot(dest)
    bundle = installer.bundled_skill()
    monkeypatch.setattr(
        installer, "bundled_skill", lambda: installer.SkillBundle("next", bundle.files)
    )
    rename = os.rename

    def concurrent_dest(source: Path, destination: Path) -> None:
        if source.name.startswith(".semantic-refactoring.tmp-") and destination == dest:
            dest.mkdir()
            (dest / "concurrent").write_bytes(b"keep me")
        rename(source, destination)

    monkeypatch.setattr(os, "rename", concurrent_dest)
    with pytest.raises(SemRefactorError) as failed:
        installer.install_skill(str(tmp_path), dry_run=False, force=False)
    assert failed.value.code == "SKILL_TARGET_UNSAFE"
    assert failed.value.details["reason"] == "restore_failed"
    assert failed.value.details["errno"] in {errno.ENOTEMPTY, errno.EEXIST}
    old_path = failed.value.details["old_path"]
    assert isinstance(old_path, str)
    (old,) = tmp_path.glob(".semantic-refactoring.old-*")
    assert Path(old_path) == old
    assert _snapshot(old) == before
    assert {name: data for name, (data, _, _) in _snapshot(dest).items()} == {
        "concurrent": b"keep me"
    }
    assert not list(tmp_path.glob(".semantic-refactoring.tmp-*"))


def test_failure_to_remove_old_copy_warns_after_success(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    installer.install_skill(str(tmp_path), dry_run=False, force=False)
    dest = tmp_path / SKILL.name
    before = _snapshot(dest)
    bundle = installer.bundled_skill()
    monkeypatch.setattr(
        installer, "bundled_skill", lambda: installer.SkillBundle("next", bundle.files)
    )

    def fail_removing_old(_path: Path) -> None:
        raise PermissionError(errno.EACCES, "test cleanup failure")

    with monkeypatch.context() as patch:
        patch.setattr("sem_refactor.skill_installer.shutil.rmtree", fail_removing_old)
        result = installer.install_skill(str(tmp_path), dry_run=False, force=False)
    assert result["version"] == "next"
    assert json.loads((dest / RECORD).read_bytes())["version"] == "next"
    (old,) = tmp_path.glob(".semantic-refactoring.old-*")
    assert [warning["code"] for warning in result["warnings"]] == ["SKILL_OLD_COPY_LEFT"]
    assert result["warnings"][0]["path"] == str(old)
    assert _snapshot(old) == before
    assert not list(tmp_path.glob(".semantic-refactoring.tmp-*"))


@pytest.mark.parametrize("alternate_name", ["skill.md", RECORD.upper()])
def test_case_insensitive_alias_of_installed_file_preserves_user_data(
    alternate_name: str, tmp_path: Path
) -> None:
    dest = tmp_path / SKILL.name
    dest.mkdir()
    (dest / alternate_name).write_bytes(b"user file")
    if not (dest / alternate_name.swapcase()).exists():
        pytest.skip("requires a case-insensitive filesystem")
    before = _snapshot(dest)

    with pytest.raises(SemRefactorError) as failed:
        installer.install_skill(str(tmp_path), dry_run=False, force=False)

    assert failed.value.code == "SKILL_TARGET_UNSAFE"
    assert failed.value.details["reason"] == "write_failed"
    assert _snapshot(dest) == before
    assert not list(tmp_path.glob(".semantic-refactoring.*-*"))

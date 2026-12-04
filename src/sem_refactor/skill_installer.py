import errno
import hashlib
import json
import os
import re
import secrets
import shutil
import stat
import tempfile
from collections.abc import Iterator, Mapping
from dataclasses import dataclass
from datetime import UTC, datetime
from importlib.resources import files
from importlib.resources.abc import Traversable
from pathlib import Path, PurePosixPath
from typing import NoReturn, TypedDict, cast

from . import __version__, fsrules
from .errors import SemRefactorError
from .state import resolve_state_dir, state_unwritable

_SKILL_NAME = "semantic-refactoring"
_RECORD_NAME = ".sem-refactor-skill.json"
_EXCLUDED_RESOURCES = {"__pycache__", ".DS_Store", _RECORD_NAME}


@dataclass(frozen=True)
class BundledFile:
    data: bytes
    executable: bool


@dataclass(frozen=True)
class SkillBundle:
    version: str
    files: Mapping[str, BundledFile]


class _SkillChanges(TypedDict):
    created: list[str]
    updated: list[str]
    unchanged: list[str]
    deleted: list[str]
    conflicts: list[str]
    preserved: list[str]


class _SkillWarning(TypedDict):
    code: str
    message: str
    path: str


class InstallResult(TypedDict):
    target: str
    version: str
    previous_version: str | None
    dry_run: bool
    changed: bool
    requires_force: bool
    files: _SkillChanges
    backup_dir: str | None
    warnings: list[_SkillWarning]


@dataclass(frozen=True)
class _SkillRecord:
    version: str
    files: dict[str, str]


@dataclass(frozen=True)
class _InstallPlan:
    dest: Path
    record: _SkillRecord
    previous: _SkillRecord | None
    changes: _SkillChanges
    directories: list[str]
    warnings: list[_SkillWarning]

    @property
    def changed(self) -> bool:
        changes = self.changes
        return self.previous != self.record or any(
            (changes["created"], changes["updated"], changes["deleted"], changes["conflicts"])
        )


def _read_resources(directory: Traversable, prefix: str = "") -> Iterator[tuple[str, BundledFile]]:
    for resource in directory.iterdir():
        if resource.name in _EXCLUDED_RESOURCES:
            continue
        name = f"{prefix}{resource.name}"
        if resource.is_dir():
            yield from _read_resources(resource, f"{name}/")
        elif resource.is_file():
            yield name, BundledFile(resource.read_bytes(), name.startswith("scripts/"))


def bundled_skill() -> SkillBundle:
    directory = files("sem_refactor").joinpath("_skill", _SKILL_NAME)
    if not directory.is_dir():
        directory = Path(__file__).resolve().parents[2] / "skills" / _SKILL_NAME
    if not directory.is_dir():
        raise SemRefactorError("INTERNAL_ERROR", "Bundled semantic-refactoring skill is missing")
    return SkillBundle(__version__, dict(sorted(_read_resources(directory))))


def _digest(data: bytes) -> str:
    return f"sha256:{hashlib.sha256(data).hexdigest()}"


def _decode_record(raw: object) -> _SkillRecord | None:
    if not isinstance(raw, dict):
        return None
    record = cast(Mapping[str, object], raw)
    version, files = record.get("version"), record.get("files")
    if (
        set(record) != {"version", "files"}
        or not isinstance(version, str)
        or not isinstance(files, dict)
    ):
        return None
    hashes: dict[str, str] = {}
    for name, digest in cast(Mapping[object, object], files).items():
        if (
            not isinstance(name, str)
            or name == _RECORD_NAME
            or "\\" in name
            or "\0" in name
            or any(part in {"", ".", ".."} for part in name.split("/"))
            or not isinstance(digest, str)
            or not re.fullmatch(r"sha256:[0-9a-fA-F]{64}", digest)
        ):
            return None
        hashes[name] = digest.lower()
    return _SkillRecord(version, hashes)


def _read_record(path: Path, warnings: list[_SkillWarning]) -> _SkillRecord | None:
    try:
        record = _decode_record(json.loads(path.read_bytes()))
        if record is not None:
            return record
    except FileNotFoundError:
        return None
    except (OSError, ValueError):
        pass
    warnings.append(
        {
            "code": "SKILL_RECORD_INVALID",
            "message": "Ignoring an invalid skill installation record.",
            "path": str(path),
        }
    )
    return None


def _unsafe(path: Path, reason: str, **details: object) -> SemRefactorError:
    return SemRefactorError(
        "SKILL_TARGET_UNSAFE",
        "Cannot safely install the skill at this path.",
        details={"path": str(path), "reason": reason, **details},
    )


def _raise_walk_error(exc: OSError) -> NoReturn:
    assert exc.filename is not None
    raise _unsafe(Path(exc.filename), "read_failed", errno=exc.errno) from exc


def _scan_target(dest: Path) -> tuple[dict[str, Path], list[str]]:
    ancestor = dest.parent
    while not os.path.lexists(ancestor):
        ancestor = ancestor.parent
    if not ancestor.is_dir():
        raise _unsafe(ancestor, "target_not_directory")

    present = os.path.lexists(dest)
    if present:
        if dest.is_symlink():
            raise _unsafe(dest, "symlink")
        if not dest.is_dir():
            raise _unsafe(dest, "not_directory")
    for path in (ancestor, dest) if present else (ancestor,):
        if not os.access(path, os.W_OK | os.X_OK):
            raise _unsafe(path, "not_writable")

    paths: dict[str, Path] = {}
    directories: list[str] = []
    if present:
        for directory, dirnames, filenames in os.walk(dest, onerror=_raise_walk_error):
            for filename in sorted(dirnames + filenames):
                path = Path(directory) / filename
                name = path.relative_to(dest).as_posix()
                try:
                    mode = path.lstat().st_mode
                except OSError as exc:
                    raise _unsafe(path, "read_failed", errno=exc.errno) from exc
                if stat.S_ISLNK(mode):
                    raise _unsafe(path, "symlink")
                if stat.S_ISDIR(mode):
                    directories.append(name)
                elif stat.S_ISREG(mode):
                    if name != _RECORD_NAME:
                        paths[name] = path
                else:
                    raise _unsafe(path, "special_file")
    return paths, directories


def plan_install(target: Path, bundle: SkillBundle) -> _InstallPlan:
    dest = Path(os.path.abspath(target)) / _SKILL_NAME
    paths, directories = _scan_target(dest)
    record = _SkillRecord(
        bundle.version, {name: _digest(file.data) for name, file in bundle.files.items()}
    )
    warnings: list[_SkillWarning] = []
    previous = _read_record(dest / _RECORD_NAME, warnings)
    prior_files = previous.files if previous else {}
    changes = _SkillChanges(
        created=[], updated=[], unchanged=[], deleted=[], conflicts=[], preserved=[]
    )

    # Treat an obstructing file or directory as one conflict, including its contents.
    blocked_dirs = {
        f"{name}/" for name in directories if name in record.files or name == _RECORD_NAME
    }
    blocked_files: set[str] = set()
    blocked_names: set[str] = set()
    for name in record.files:
        for parent in PurePosixPath(name).parents:
            if parent.as_posix() in paths:
                blocked_files.add(parent.as_posix())
                blocked_names.add(name)
                break
    changes["conflicts"].extend(blocked_dirs | blocked_files)

    for name in sorted(record.files.keys() | paths.keys()):
        if (
            name in blocked_names
            or name in blocked_files
            or any(f"{name}/".startswith(prefix) for prefix in blocked_dirs)
        ):
            continue
        current = paths.get(name)
        new = record.files.get(name)
        old = prior_files.get(name)
        if current is None:
            changes["created"].append(name)
        elif new is None and old is None:
            changes["preserved"].append(name)
        else:
            try:
                digest = _digest(current.read_bytes())
            except OSError as exc:
                raise _unsafe(current, "read_failed", errno=exc.errno) from exc
            if digest == new:
                changes["unchanged"].append(name)
            elif digest == old:
                changes["deleted" if new is None else "updated"].append(name)
            else:
                changes["conflicts"].append(name)
    changes["conflicts"].sort()
    preserved_dirs = sorted(
        name
        for name in directories
        if not any(f"{name}/".startswith(prefix) for prefix in blocked_dirs)
    )
    return _InstallPlan(dest, record, previous, changes, preserved_dirs, warnings)


def _backup_conflicts(state: Path, plan: _InstallPlan, now: datetime | None) -> Path:
    when = datetime.now(UTC) if now is None else now
    if when.tzinfo is None:
        when = when.replace(tzinfo=UTC)
    timestamp = when.astimezone(UTC).strftime("%Y%m%dT%H%M%SZ")
    base = state / "skill-backups"
    slot = base / f"{timestamp}-{secrets.token_hex(4)}"
    backup = slot / _SKILL_NAME
    try:
        base.mkdir(parents=True, exist_ok=True)
        if base.is_symlink():
            raise OSError(errno.ELOOP, "Backup directory is a symlink", base)
        slot.mkdir(mode=0o700)
        backup.mkdir()
        for conflict in plan.changes["conflicts"]:
            name = conflict.removesuffix("/")
            source, destination = plan.dest / name, backup / name
            destination.parent.mkdir(parents=True, exist_ok=True)
            if conflict.endswith("/"):
                shutil.copytree(source, destination, copy_function=_copy_new_file)
            else:
                _copy_new_file(source, destination)
    except OSError as exc:
        raise state_unwritable(state, exc) from exc
    return backup


def _copy_new_file(source: str | Path, destination: str | Path) -> None:
    if os.path.lexists(destination):
        raise FileExistsError(errno.EEXIST, "A file already occupies this path", destination)
    shutil.copy2(source, destination)


def _write_tree(tmp: Path, bundle: SkillBundle, plan: _InstallPlan) -> None:
    for name, file in bundle.files.items():
        path = tmp / name
        path.parent.mkdir(parents=True, exist_ok=True)
        with path.open("xb") as output:
            output.write(file.data)
        path.chmod(0o755 if file.executable else 0o644)
    record = {"version": plan.record.version, "files": plan.record.files}
    with (tmp / _RECORD_NAME).open("x", encoding="utf-8") as output:
        output.write(json.dumps(record, indent=2, sort_keys=True) + "\n")
    for name in plan.directories:
        (tmp / name).mkdir(parents=True, exist_ok=True)
    for name in plan.changes["preserved"]:
        _copy_new_file(plan.dest / name, tmp / name)
    for name in reversed(plan.directories):
        shutil.copystat(plan.dest / name, tmp / name)
    tmp.chmod(0o755)


def _replace_tree(bundle: SkillBundle, plan: _InstallPlan) -> None:
    dest = plan.dest
    tmp: Path | None = None
    old: Path | None = None
    publishing: os.stat_result | None = None
    try:
        dest.parent.mkdir(parents=True, exist_ok=True)
        tmp = Path(tempfile.mkdtemp(prefix=f".{_SKILL_NAME}.tmp-", dir=dest.parent))
        _write_tree(tmp, bundle, plan)
        if dest.exists():
            old = dest.parent / f".{_SKILL_NAME}.old-{secrets.token_hex(8)}"
            os.rename(dest, old)
        publishing = tmp.stat()
        os.rename(tmp, dest)
    except BaseException as exc:
        try:
            # An interruption can arrive after rename has already published the staged inode.
            if (
                tmp is not None
                and publishing is not None
                and os.path.lexists(dest)
                and os.path.samestat(dest.lstat(), publishing)
            ):
                os.rename(dest, tmp)
            if old is not None and old.exists():
                os.rename(old, dest)
        except OSError as restore_error:
            details = {"old_path": str(old)} if old is not None else {}
            raise _unsafe(
                dest, "restore_failed", errno=restore_error.errno, **details
            ) from restore_error
        finally:
            if tmp is not None and tmp.exists():
                _remove_staging_tree(tmp)
        if isinstance(exc, OSError):
            raise _unsafe(dest, "write_failed", errno=exc.errno) from exc
        raise
    if old is not None:
        try:
            shutil.rmtree(old)
        except OSError:
            plan.warnings.append(
                {
                    "code": "SKILL_OLD_COPY_LEFT",
                    "message": "Could not remove the previous skill directory after installation.",
                    "path": str(old),
                }
            )


def _remove_staging_tree(tmp: Path) -> None:
    try:
        shutil.rmtree(tmp)
    except PermissionError:
        # Copied directories in the staging tree can have read-only modes.
        for directory, names, _ in os.walk(tmp):
            for name in names:
                (Path(directory) / name).chmod(0o700)
        shutil.rmtree(tmp)


def _paths_overlap(path: Path, root: Path) -> bool:
    """Return whether the resolved path is equal to or below the resolved root."""
    if fsrules.relative_within(path, root) is not None:
        return True

    for anchor in (root, *root.parents):
        try:
            anchor.stat()
        except (FileNotFoundError, NotADirectoryError):
            continue
        try:
            if not fsrules.is_case_insensitive(anchor):
                return False
        except FileNotFoundError:
            continue
        root_parts = tuple(fsrules.fold_name(part, case_insensitive=True) for part in root.parts)
        path_prefix = tuple(
            fsrules.fold_name(part, case_insensitive=True) for part in path.parts[: len(root_parts)]
        )
        return path_prefix == root_parts
    return False


def install_skill(
    target: str | None,
    *,
    dry_run: bool,
    force: bool,
    env: Mapping[str, str] | None = None,
    now: datetime | None = None,
) -> InstallResult:
    variables = os.environ if env is None else env
    home = variables.get("HOME")
    root = (
        Path(target)
        if target is not None
        else (Path(home) if home else Path.home()) / ".agents/skills"
    )
    bundle = bundled_skill()
    plan = plan_install(root, bundle)
    conflicts = plan.changes["conflicts"]
    state = resolve_state_dir(env) if force else None
    if state is not None:
        real_dest = Path(os.path.realpath(plan.dest))
        details = {"state_dir": str(state), "target": str(real_dest)}
        try:
            overlaps = _paths_overlap(state, real_dest) or _paths_overlap(real_dest, state)
        except OSError:
            overlaps = True
            details["reason"] = "overlap_unknown"
        if overlaps:
            raise SemRefactorError(
                "STATE_DIR_INSIDE_TARGET",
                "The state directory and skill installation overlap.",
                hint="Set SEM_REFACTOR_STATE_DIR to a directory outside the installation.",
                details=details,
            )
    if conflicts and not (dry_run or force):
        raise SemRefactorError(
            "SKILL_CONFLICT",
            "Existing skill files conflict with the bundled skill.",
            hint="Use --force to back up the conflicting files and replace them.",
            details={"target": str(plan.dest), "conflicts": conflicts},
        )
    backup = None
    if plan.changed and not dry_run:
        if conflicts and state is not None:
            backup = _backup_conflicts(state, plan, now)
        _replace_tree(bundle, plan)
    return {
        "target": str(plan.dest),
        "version": plan.record.version,
        "previous_version": plan.previous.version if plan.previous else None,
        "dry_run": dry_run,
        "changed": plan.changed,
        "requires_force": bool(conflicts),
        "files": plan.changes,
        "backup_dir": str(backup) if backup is not None else None,
        "warnings": plan.warnings,
    }

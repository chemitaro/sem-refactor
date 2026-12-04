import json
import os
import re
import secrets
import shutil
import stat
import tempfile
from collections.abc import Mapping
from contextlib import suppress
from dataclasses import asdict, dataclass
from datetime import UTC, datetime
from pathlib import Path
from typing import cast

from .boundary import check_paths, git_worktree_tops, resolve_root
from .changeplan import (
    OPTIONAL_PLAN_FIELDS,
    PLAN_FIELDS,
    ChangePlan,
    check_destinations,
    check_sources,
    object_field,
    parse_change_plan,
    path_conflict,
    protocol_error,
    string_field,
)
from .errors import SemRefactorError
from .fileops import DIRECTORY_FLAGS, FileOps, PreContent, defer_interrupt, hash_bytes
from .fsrules import (
    destination_exists,
    fold_name,
    is_case_insensitive,
    relative_within,
)
from .leftover import find_leftovers
from .preview import render_diff

SCHEMA = "sem-refactor.changeplan/v1"
_PLAN_ID = re.compile(r"[0-9]{8}T[0-9]{6}Z-[0-9a-f]{8}")
_LANGUAGES = ("python", "typescript")
_OPERATIONS = ("move-file", "move-symbol", "rename-symbol")
_WARNING_LIMIT = 20
_METADATA = frozenset(
    {
        "schema",
        "plan_id",
        "created_at",
        "root",
        "language",
        "operation",
        "request",
        "status",
        "summary",
        "applied_at",
    }
)


@dataclass(frozen=True)
class SavedPlan:
    plan_id: str
    path: Path
    summary: Mapping[str, object]


@dataclass(frozen=True)
class LoadedPlan:
    path: Path
    root: Path
    plan: ChangePlan
    status: str
    request_paths: tuple[str, str] | None
    data: Mapping[str, object]


def resolve_state_dir(env: Mapping[str, str] | None = None) -> Path:
    variables = os.environ if env is None else env
    override = variables.get("SEM_REFACTOR_STATE_DIR")
    xdg = Path(variables.get("XDG_STATE_HOME", ""))
    if override:
        selected = Path(override)
    elif xdg.is_absolute():
        selected = xdg / "sem-refactor"
    else:
        home = variables.get("HOME")
        selected = (Path(home) if home else Path.home()) / ".local/state/sem-refactor"
    return Path(os.path.realpath(selected))


def check_state_dir(state_dir: Path, root_real: Path, git_tops: tuple[Path, ...]) -> Path:
    real = Path(os.path.realpath(state_dir))
    for target in (root_real, *git_tops):
        if relative_within(real, target) is not None:
            raise SemRefactorError(
                "STATE_DIR_INSIDE_TARGET",
                "State directory is inside the target",
                hint="Set SEM_REFACTOR_STATE_DIR to a path outside the target.",
                details={"state_dir": str(real), "root": str(root_real), "target": str(target)},
            )
    return real


def state_unwritable(path: Path, exc: OSError) -> SemRefactorError:
    return SemRefactorError(
        "STATE_DIR_UNWRITABLE",
        "Cannot write the state directory",
        details={"path": str(path), "errno": exc.errno},
    )


def make_state_directory(
    path: Path, root: Path, git_tops: tuple[Path, ...], *, exist_ok: bool = True
) -> None:
    checked_path = check_state_dir(path, root, git_tops)
    try:
        checked_path.mkdir(parents=True, mode=0o700, exist_ok=exist_ok)
    except FileExistsError as exc:
        if not exist_ok:
            raise
        raise state_unwritable(path, exc) from exc
    except OSError as exc:
        raise state_unwritable(path, exc) from exc


def state_directory_identity(path: Path) -> tuple[int, int]:
    try:
        info = os.lstat(path)
    except OSError as exc:
        raise state_unwritable(path, exc) from exc
    return info.st_dev, info.st_ino


def make_owned_state_directory(
    path: Path, root: Path, git_tops: tuple[Path, ...]
) -> tuple[int, int]:
    make_state_directory(path, root, git_tops, exist_ok=False)
    try:
        return state_directory_identity(path)
    except SemRefactorError:
        with suppress(OSError):
            os.rmdir(path)
        raise


def remove_owned_state_directory(
    path: Path, identity: tuple[int, int], root: Path, git_tops: tuple[Path, ...]
) -> None:
    with defer_interrupt(), suppress(OSError, SemRefactorError):
        check_state_dir(path, root, git_tops)
        current = os.lstat(path)
        if stat.S_ISDIR(current.st_mode) and (current.st_dev, current.st_ino) == identity:
            shutil.rmtree(path)


def _request_paths(
    language: object, operation: object, request: object
) -> tuple[dict[str, object], tuple[str, str] | None]:
    if not isinstance(language, str) or language not in _LANGUAGES:
        raise protocol_error("language")
    if not isinstance(operation, str) or operation not in _OPERATIONS:
        raise protocol_error("operation")
    data = object_field(request, "request")
    if data.get("operation") != operation:
        raise protocol_error("request.operation")
    args = object_field(data.get("args"), "request.args")
    if operation == "move-file":
        return data, (
            string_field(args.get("from"), "request.args.from"),
            string_field(args.get("to"), "request.args.to"),
        )
    return data, None


def validate_plan(
    root: Path,
    git_tops: tuple[Path, ...],
    plan: ChangePlan,
    request_paths: tuple[str, str] | None,
    *,
    stale_code: str,
    root_fd: int | None = None,
) -> dict[str, PreContent]:
    check_sources(root, plan, git_tops=git_tops)
    check_paths(
        root,
        git_tops,
        [move.destination for move in plan.moves] + [create.path for create in plan.creates],
        pre_paths=(),
    )
    if request_paths is not None:
        check_paths(root, git_tops, request_paths, pre_paths=request_paths[:1])

    fd = os.open(root, DIRECTORY_FLAGS) if root_fd is None else root_fd
    contents: dict[str, PreContent] = {}
    stale: list[str] = []
    try:
        ops = FileOps(root, git_tops, fd)
        for path in plan.pre_paths:
            content = ops.read_pre_path(path)
            if content is None or hash_bytes(content.data) != plan.base_hashes[path]:
                stale.append(path)
            else:
                contents[path] = content
    finally:
        if root_fd is None:
            os.close(fd)
    if stale:
        raise SemRefactorError(
            stale_code, "Source file contents differ from the plan", details={"paths": stale}
        )

    check_destinations(root, plan, git_tops=git_tops)
    if request_paths is not None:
        source, destination = request_paths
        check_paths(root, git_tops, request_paths, pre_paths=(source,))
        insensitive = is_case_insensitive(root)
        if (
            insensitive
            and source != destination
            and fold_name(source, case_insensitive=True)
            == fold_name(destination, case_insensitive=True)
        ):
            try:
                mode = (root / source).lstat().st_mode
            except (FileNotFoundError, NotADirectoryError):
                pass
            else:
                if stat.S_ISDIR(mode):
                    raise path_conflict(destination, "case_only_directory_rename")
        if destination_exists(root, destination, move_source=source):
            raise path_conflict(destination, "request_destination_exists")
    return contents


def _plan_fields(plan: ChangePlan) -> dict[str, object]:
    return {
        "edits": [asdict(edit) for edit in plan.edits],
        "moves": [{"from": move.source, "to": move.destination} for move in plan.moves],
        "creates": [asdict(create) for create in plan.creates],
        "deletes": [{"path": path} for path in plan.deletes],
        "base_hashes": dict(plan.base_hashes),
        "warnings": [dict(warning) for warning in plan.warnings],
        "conflicts": [dict(conflict) for conflict in plan.conflicts],
        "leftover_patterns": list(plan.leftover_patterns),
        "engine": dict(plan.engine) if plan.engine is not None else None,
    }


def _encode(data: Mapping[str, object]) -> bytes:
    try:
        return (json.dumps(dict(data), ensure_ascii=False, allow_nan=False) + "\n").encode("utf-8")
    except (TypeError, ValueError) as exc:
        raise protocol_error("plan") from exc


def _write_state_file(path: Path, data: bytes, root: Path, git_tops: tuple[Path, ...]) -> None:
    temporary: Path | None = None
    fd: int | None = None
    try:
        check_state_dir(path.parent, root, git_tops)
        try:
            with defer_interrupt():
                fd, name = tempfile.mkstemp(dir=path.parent, prefix=".plan-")
                temporary = Path(name)
            with os.fdopen(fd, "wb", closefd=False) as stream:
                stream.write(data)
        finally:
            if fd is not None:
                os.close(fd)
        check_state_dir(path, root, git_tops)
        os.replace(temporary, path)
        temporary = None
    except OSError as exc:
        raise state_unwritable(path, exc) from exc
    finally:
        if temporary is not None:
            with suppress(OSError, SemRefactorError):
                check_state_dir(temporary, root, git_tops)
                temporary.unlink(missing_ok=True)


def _timestamp(now: datetime | None) -> datetime:
    if now is None:
        return datetime.now(UTC)
    return now.replace(tzinfo=UTC) if now.tzinfo is None else now.astimezone(UTC)


def _as_iso(timestamp: datetime) -> str:
    return timestamp.isoformat().replace("+00:00", "Z")


def save_plan(
    *,
    root: str | os.PathLike[str],
    plan: object,
    language: object,
    operation: object,
    request: object,
    env: Mapping[str, str] | None = None,
    now: datetime | None = None,
    preview: bool = False,
) -> SavedPlan:
    root_real = resolve_root(root)
    root_text = str(root_real)
    request_fields = request
    if (
        isinstance(request_fields, Mapping)
        and cast(Mapping[object, object], request_fields).get("root", root_text) != root_text
    ):
        raise SemRefactorError(
            "BACKEND_RACE",
            "The target root changed while the plan was computed",
            hint="Files changed while the plan was computed; run the command again.",
        )
    git_tops = git_worktree_tops(root_real)
    state_dir = resolve_state_dir(env)
    plans = state_dir / "plans"
    for directory in (state_dir, plans):
        check_state_dir(directory, root_real, git_tops)

    request_data, request_paths = _request_paths(language, operation, request)
    parsed = parse_change_plan(plan)
    warnings = [dict(warning) for warning in parsed.warnings]
    root_fd = os.open(root_real, DIRECTORY_FLAGS)
    try:
        contents = validate_plan(
            root_real, git_tops, parsed, request_paths, stale_code="BACKEND_RACE", root_fd=root_fd
        )
        patch = render_diff(parsed, contents) if preview else None
        if preview:
            warnings.extend(find_leftovers(root_real, git_tops, root_fd, parsed, contents))
    finally:
        os.close(root_fd)

    timestamp = _timestamp(now)
    summary: dict[str, object] = {
        "files_changed": len(parsed.edits),
        "files_moved": len(parsed.moves),
        "files_created": len(parsed.creates),
        "files_deleted": len(parsed.deletes),
        "warnings": warnings[:_WARNING_LIMIT],
        "warnings_truncated": max(0, len(warnings) - _WARNING_LIMIT),
        "diff_path": None,
    }
    data = {
        **_plan_fields(parsed),
        "schema": SCHEMA,
        "created_at": _as_iso(timestamp),
        "root": root_text,
        "language": language,
        "operation": operation,
        "request": request_data,
        "status": "ready",
        "summary": summary,
    }
    _encode(data)
    for directory in (state_dir, plans):
        make_state_directory(directory, root_real, git_tops)

    directory: Path | None = None
    directory_identity: tuple[int, int] | None = None
    try:
        while True:
            plan_id = timestamp.strftime("%Y%m%dT%H%M%SZ") + "-" + secrets.token_hex(4)
            candidate = plans / plan_id
            try:
                with defer_interrupt():
                    directory_identity = make_owned_state_directory(candidate, root_real, git_tops)
                    directory = candidate
            except FileExistsError:
                continue
            break

        path = directory / "plan.json"
        diff_path = directory / "diff.patch"
        if patch is not None:
            _write_state_file(diff_path, patch, root_real, git_tops)
            summary["diff_path"] = str(diff_path)
        _write_state_file(path, _encode({**data, "plan_id": plan_id}), root_real, git_tops)
        return SavedPlan(plan_id, path, summary)
    except BaseException:
        if directory is not None and directory_identity is not None:
            remove_owned_state_directory(directory, directory_identity, root_real, git_tops)
        raise


def _check_timestamp(value: object, field: str) -> None:
    timestamp = string_field(value, field)
    try:
        if not timestamp.endswith("Z"):
            raise ValueError
        datetime.fromisoformat(timestamp)
    except ValueError as exc:
        raise protocol_error(field) from exc


def load_plan(
    state_dir: Path,
    plan_id: str,
    *,
    root: Path | None = None,
    git_tops: tuple[Path, ...] = (),
) -> LoadedPlan:
    if not _PLAN_ID.fullmatch(plan_id):
        raise SemRefactorError("INVALID_ARGUMENT", "Invalid plan identifier")
    plans = state_dir / "plans"
    directory = plans / plan_id
    path = directory / "plan.json"
    if root is not None:
        for location in (state_dir, plans, directory, path):
            check_state_dir(location, root, git_tops)

    try:
        fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
        try:
            if not stat.S_ISREG(os.fstat(fd).st_mode):
                raise protocol_error("plan")
            with os.fdopen(fd, encoding="utf-8", closefd=False) as stream:
                data = object_field(json.load(stream), "plan")
        finally:
            os.close(fd)
    except (FileNotFoundError, NotADirectoryError) as exc:
        raise SemRefactorError(
            "PLAN_NOT_FOUND", "Plan not found", details={"plan_id": plan_id}
        ) from exc
    except (OSError, ValueError) as exc:
        raise protocol_error("plan") from exc

    if data.keys() - PLAN_FIELDS - OPTIONAL_PLAN_FIELDS - _METADATA:
        raise protocol_error("plan")
    if data.get("schema") != SCHEMA:
        raise protocol_error("schema")
    if data.get("plan_id") != plan_id:
        raise protocol_error("plan_id")
    _check_timestamp(data.get("created_at"), "created_at")
    stored_root = Path(string_field(data.get("root"), "root"))
    if not stored_root.is_absolute() or "\x00" in os.fspath(stored_root):
        raise protocol_error("root")
    status = string_field(data.get("status"), "status")
    if status not in ("ready", "applied"):
        raise protocol_error("status")
    if status == "applied" or "applied_at" in data:
        _check_timestamp(data.get("applied_at"), "applied_at")
    summary = object_field(data.get("summary"), "summary")
    for key in ("files_changed", "files_moved", "files_created", "files_deleted"):
        count = summary.get(key)
        if type(count) is not int or count < 0:
            raise protocol_error(f"summary.{key}")
    if "warnings" in summary:
        warnings = summary["warnings"]
        if not isinstance(warnings, list):
            raise protocol_error("summary.warnings")
        for warning in cast(list[object], warnings):
            object_field(warning, "summary.warnings")
    if "warnings_truncated" in summary:
        truncated = summary["warnings_truncated"]
        if type(truncated) is not int or truncated < 0:
            raise protocol_error("summary.warnings_truncated")
    if summary.get("diff_path") is not None:
        string_field(summary["diff_path"], "summary.diff_path")
    _, request_paths = _request_paths(
        data.get("language"), data.get("operation"), data.get("request")
    )

    change_fields = {key: data[key] for key in PLAN_FIELDS | OPTIONAL_PLAN_FIELDS if key in data}
    if change_fields.get("engine") is None:
        change_fields.pop("engine", None)
    plan = parse_change_plan(change_fields)
    _encode(data)
    return LoadedPlan(path, stored_root, plan, status, request_paths, data)


def mark_applied(
    loaded: LoadedPlan,
    *,
    root: Path,
    git_tops: tuple[Path, ...],
    now: datetime | None = None,
) -> None:
    data = {**loaded.data, "status": "applied", "applied_at": _as_iso(_timestamp(now))}
    _write_state_file(loaded.path, _encode(data), root, git_tops)

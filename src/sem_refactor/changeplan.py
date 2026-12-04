import posixpath
import re
from collections.abc import Iterable, Mapping, Sequence
from dataclasses import dataclass
from pathlib import Path, PurePosixPath
from types import MappingProxyType
from typing import cast

from .boundary import check_paths
from .errors import SemRefactorError
from .fsrules import canonical_key, destination_exists, fold_name, is_case_insensitive

PLAN_FIELDS = frozenset(
    {"edits", "moves", "creates", "deletes", "base_hashes", "warnings", "conflicts"}
)
OPTIONAL_PLAN_FIELDS = frozenset({"leftover_patterns", "engine"})
_HASH = re.compile(r"sha256:[0-9a-f]{64}")


@dataclass(frozen=True)
class Edit:
    path: str
    new_content: str


@dataclass(frozen=True)
class Move:
    source: str
    destination: str


@dataclass(frozen=True)
class Create:
    path: str
    content: str


@dataclass(frozen=True)
class ChangePlan:
    edits: tuple[Edit, ...]
    moves: tuple[Move, ...]
    creates: tuple[Create, ...]
    deletes: tuple[str, ...]
    base_hashes: Mapping[str, str]
    warnings: tuple[Mapping[str, object], ...]
    conflicts: tuple[Mapping[str, object], ...]
    leftover_patterns: tuple[str, ...]
    engine: Mapping[str, str] | None

    @property
    def pre_paths(self) -> tuple[str, ...]:
        return tuple(
            dict.fromkeys(
                [edit.path for edit in self.edits]
                + [move.source for move in self.moves]
                + list(self.deletes)
            )
        )


def protocol_error(field: str) -> SemRefactorError:
    return SemRefactorError(
        "BACKEND_PROTOCOL_ERROR", f"Invalid plan field: {field}", details={"field": field}
    )


def object_field(value: object, field: str) -> dict[str, object]:
    if not isinstance(value, dict):
        raise protocol_error(field)
    data = cast(dict[object, object], value)
    for key in data:
        string_field(key, field)
    return cast(dict[str, object], data)


def string_field(value: object, field: str) -> str:
    if not isinstance(value, str):
        raise protocol_error(field)
    try:
        value.encode("utf-8")
    except UnicodeEncodeError as exc:
        raise protocol_error(field) from exc
    return value


def _list(value: object, field: str) -> list[object]:
    if not isinstance(value, list):
        raise protocol_error(field)
    return cast(list[object], value)


def _records(
    value: object, field: str, required: set[str], optional: set[str] | None = None
) -> list[tuple[str, dict[str, object]]]:
    records: list[tuple[str, dict[str, object]]] = []
    for index, item in enumerate(_list(value, field)):
        location = f"{field}[{index}]"
        data = object_field(item, location)
        if not required <= data.keys() <= required | (optional or set()):
            raise protocol_error(location)
        records.append((location, data))
    return records


def _text_fields(obj: object, field: str, *keys: str) -> list[dict[str, str]]:
    return [
        {key: string_field(data[key], f"{location}.{key}") for key in keys}
        for location, data in _records(obj, field, set(keys))
    ]


def parse_change_plan(obj: object) -> ChangePlan:
    data = object_field(obj, "plan")
    if not PLAN_FIELDS <= data.keys() <= PLAN_FIELDS | OPTIONAL_PLAN_FIELDS:
        raise protocol_error("plan")

    hashes = object_field(data["base_hashes"], "base_hashes")
    base_hashes: dict[str, str] = {}
    for path, value in hashes.items():
        hash_value = string_field(value, f"base_hashes.{path}")
        if not _HASH.fullmatch(hash_value):
            raise protocol_error(f"base_hashes.{path}")
        base_hashes[path] = hash_value

    warnings: list[Mapping[str, object]] = []
    for location, warning in _records(
        data["warnings"], "warnings", {"code", "message"}, {"path", "line"}
    ):
        for key in ("code", "message", "path"):
            if key in warning:
                string_field(warning[key], f"{location}.{key}")
        if "line" in warning:
            line = warning["line"]
            if type(line) is not int or line < 1:
                raise protocol_error(f"{location}.line")
        warnings.append(MappingProxyType(dict(warning)))

    conflicts = tuple(
        MappingProxyType(dict(object_field(value, f"conflicts[{index}]")))
        for index, value in enumerate(_list(data["conflicts"], "conflicts"))
    )
    leftover_patterns = tuple(
        string_field(value, f"leftover_patterns[{index}]")
        for index, value in enumerate(_list(data.get("leftover_patterns", []), "leftover_patterns"))
    )
    engine = None
    if "engine" in data:
        engine = MappingProxyType(_text_fields([data["engine"]], "engine", "name", "version")[0])

    return ChangePlan(
        edits=tuple(
            Edit(item["path"], item["new_content"])
            for item in _text_fields(data["edits"], "edits", "path", "new_content")
        ),
        moves=tuple(
            Move(item["from"], item["to"])
            for item in _text_fields(data["moves"], "moves", "from", "to")
        ),
        creates=tuple(
            Create(item["path"], item["content"])
            for item in _text_fields(data["creates"], "creates", "path", "content")
        ),
        deletes=tuple(item["path"] for item in _text_fields(data["deletes"], "deletes", "path")),
        base_hashes=MappingProxyType(base_hashes),
        warnings=tuple(warnings),
        conflicts=conflicts,
        leftover_patterns=leftover_patterns,
        engine=engine,
    )


def check_sources(root: Path, plan: ChangePlan, *, git_tops: Iterable[Path] = ()) -> None:
    edits = [edit.path for edit in plan.edits]
    move_sources = [move.source for move in plan.moves]
    groups = {
        "edits": edits,
        "moves.from": move_sources,
        "moves.to": [move.destination for move in plan.moves],
        "creates": [create.path for create in plan.creates],
        "deletes": plan.deletes,
    }
    for field, paths in groups.items():
        if len(paths) != len(set(paths)):
            raise protocol_error(field)

    if set(plan.deletes).intersection(edits + move_sources):
        raise protocol_error("deletes")

    check_paths(root, git_tops, plan.pre_paths, pre_paths=plan.pre_paths)
    insensitive = is_case_insensitive(root)
    keys = {canonical_key(root, path, case_insensitive=insensitive) for path in plan.pre_paths}
    if len(keys) != len(plan.pre_paths):
        raise protocol_error("pre_paths")

    if set(plan.base_hashes) != set(plan.pre_paths):
        raise protocol_error("base_hashes")


def path_conflict(path: str, reason: str) -> SemRefactorError:
    return SemRefactorError(
        "PLAN_CONFLICT",
        "Plan destinations conflict",
        details={"conflicts": [{"path": path, "reason": reason}]},
    )


def check_destinations(root: Path, plan: ChangePlan, *, git_tops: Iterable[Path] = ()) -> None:
    destinations: Sequence[tuple[str, str | None]] = [
        (move.destination, move.source) for move in plan.moves
    ] + [(create.path, None) for create in plan.creates]
    vacated = {move.source for move in plan.moves} | set(plan.deletes)
    retained = [path for path in plan.pre_paths if path not in vacated]
    post_paths = retained + [path for path, _ in destinations]
    check_paths(root, git_tops, post_paths, pre_paths=retained)

    insensitive = is_case_insensitive(root)
    keys: dict[str, str] = {}
    for path in post_paths:
        key = canonical_key(root, path, case_insensitive=insensitive)
        if key in keys:
            raise path_conflict(path, "duplicate_destination")
        keys[key] = path
    for key in keys:
        for parent in PurePosixPath(key).parents:
            if parent.as_posix() in keys:
                raise path_conflict(keys[parent.as_posix()], "destination_is_directory_of_other")

    for path, source in destinations:
        if source is not None:
            before, after = posixpath.dirname(source), posixpath.dirname(path)
            if before != after and fold_name(before, case_insensitive=insensitive) == fold_name(
                after, case_insensitive=insensitive
            ):
                raise path_conflict(path, "case_only_directory_rename")
        if destination_exists(root, path, move_source=source):
            raise path_conflict(path, "destination_exists")

    if plan.conflicts:
        conflicts: list[dict[str, object]] = []
        for conflict in plan.conflicts:
            path = conflict.get("path")
            conflicts.append(
                {
                    "path": path if isinstance(path, str) else None,
                    "reason": "backend_conflict",
                    "backend": dict(conflict),
                }
            )
        raise SemRefactorError(
            "PLAN_CONFLICT", "Backend reported conflicts", details={"conflicts": conflicts}
        )

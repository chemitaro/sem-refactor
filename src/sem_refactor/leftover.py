import re
from collections.abc import Callable, Mapping
from pathlib import Path

from .boundary import check_paths
from .changeplan import ChangePlan
from .errors import SemRefactorError
from .fileops import FileOps, PreContent
from .fsrules import canonical_key, is_case_insensitive
from .listing import ListingUnavailable, list_files

_MAX_BYTES = 1024 * 1024
_IDENTIFIER_CHAR = re.compile(r"[A-Za-z0-9_$]")


def _matcher(pattern: str) -> Callable[[str], bool]:
    if "/" in pattern:
        return lambda line: pattern in line

    character = _IDENTIFIER_CHAR.pattern
    start = rf"(?<!{character})" if _IDENTIFIER_CHAR.fullmatch(pattern[0]) else ""
    end = rf"(?!{character})" if _IDENTIFIER_CHAR.fullmatch(pattern[-1]) else ""
    dotted_pattern = r"(?:\.|\\+\.|\[\.\])".join(re.escape(part) for part in pattern.split("."))
    expression = re.compile(start + dotted_pattern + end)
    return lambda line: expression.search(line) is not None


def _read_current(ops: FileOps, rel: str) -> bytes | None:
    try:
        with ops.open_parent(rel) as (parent_fd, leaf):
            file = ops.read_file(parent_fd, leaf, rel, max_bytes=_MAX_BYTES + 1)
    except (OSError, SemRefactorError):
        return None
    return None if file is None else file[0]


def find_leftovers(
    root_real: Path,
    git_tops: tuple[Path, ...],
    root_fd: int,
    plan: ChangePlan,
    contents: Mapping[str, PreContent],
) -> list[dict[str, object]]:
    patterns = tuple(dict.fromkeys(pattern for pattern in plan.leftover_patterns if pattern))
    if not patterns:
        return []
    matchers = [(pattern, _matcher(pattern)) for pattern in patterns]

    try:
        listing = list_files(root_real, git_tops)
    except ListingUnavailable:
        return [
            {
                "code": "LEFTOVER_SCAN_UNAVAILABLE",
                "message": "Could not list target files; leftover references were not searched",
            }
        ]

    insensitive = is_case_insensitive(root_real)

    def key(rel: str) -> str:
        return canonical_key(root_real, rel, case_insensitive=insensitive)

    paths: dict[str, str] = {}
    for rel in listing:
        try:
            rel.encode("utf-8")
            check_paths(root_real, git_tops, [rel], pre_paths=[rel])
            paths.setdefault(key(rel), rel)
        except (SemRefactorError, ValueError, OSError):
            continue

    edits = {edit.path: edit.new_content.encode("utf-8") for edit in plan.edits}
    updates = {key(path): content for path, content in edits.items()}
    for path in plan.deletes:
        paths.pop(key(path), None)
    for move in plan.moves:
        original_key = key(move.source)
        paths.pop(original_key, None)
        updates.pop(original_key, None)
    for move in plan.moves:
        destination_key = key(move.destination)
        paths[destination_key] = move.destination
        updates[destination_key] = edits.get(move.source, contents[move.source].data)
    for create in plan.creates:
        destination_key = key(create.path)
        paths[destination_key] = create.path
        updates[destination_key] = create.content.encode("utf-8")

    ops = FileOps(root_real, git_tops, root_fd)
    warnings: list[dict[str, object]] = []
    for canonical, rel in sorted(paths.items(), key=lambda item: item[1]):
        data = updates[canonical] if canonical in updates else _read_current(ops, rel)
        if data is None or len(data) > _MAX_BYTES:
            continue
        try:
            text = data.decode("utf-8")
        except UnicodeDecodeError:
            continue
        for number, line in enumerate(text.split("\n"), start=1):
            line = line.removesuffix("\r")
            for pattern, matches in matchers:
                if matches(line):
                    warnings.append(
                        {
                            "code": "LEFTOVER_REFERENCE",
                            "message": f"Old reference '{pattern}' remains",
                            "path": rel,
                            "line": number,
                            "text": line.strip()[:200],
                            "pattern": pattern,
                        }
                    )
    return warnings

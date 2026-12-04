from collections.abc import Iterator, Mapping
from difflib import unified_diff
from itertools import islice
from os import PathLike

from .boundary import git_worktree_tops, resolve_root
from .changeplan import ChangePlan
from .errors import SemRefactorError
from .fileops import PreContent
from .language import backend_options, detect_language, normalize_args

_GIT_ESCAPES = {
    0x07: r"\a",
    0x08: r"\b",
    0x09: r"\t",
    0x0A: r"\n",
    0x0B: r"\v",
    0x0C: r"\f",
    0x0D: r"\r",
    0x22: r"\"",
    0x5C: r"\\",
}


def git_quote(name: str) -> str:
    encoded = name.encode("utf-8")
    if all(0x20 <= byte < 0x7F and byte not in _GIT_ESCAPES for byte in encoded):
        return name

    parts = ['"']
    for byte in encoded:
        if byte in _GIT_ESCAPES:
            parts.append(_GIT_ESCAPES[byte])
        elif 0x20 <= byte < 0x7F:
            parts.append(chr(byte))
        else:
            parts.append(f"\\{byte:03o}")
    parts.append('"')
    return "".join(parts)


def _lines(text: str) -> list[str]:
    *lines, last = text.split("\n")
    terminated = [line + "\n" for line in lines]
    if last:
        terminated.append(last)
    return terminated


def _patch_header(marker: str, name: str) -> str:
    delimiter = "\t" if " " in name else ""
    return f"{marker} {name}{delimiter}\n"


def _patch(
    before: str,
    after: str,
    previous: bytes,
    updated: str,
    *,
    added: bool = False,
    deleted: bool = False,
) -> Iterator[str]:
    source = git_quote(f"a/{before}")
    destination = git_quote(f"b/{after}")
    yield _patch_header("---", "/dev/null" if added else source)
    yield _patch_header("+++", "/dev/null" if deleted else destination)
    try:
        old = previous.decode("utf-8")
    except UnicodeDecodeError:
        yield f"Binary files {source} and {destination} differ\n"
        return

    diff = unified_diff(_lines(old), _lines(updated), n=3, lineterm="")
    for line in islice(diff, 2, None):
        if line.endswith("\n"):
            yield line
        else:
            yield line + "\n"
            if not line.startswith("@@"):
                yield "\\ No newline at end of file\n"


def _diff_header(before: str, after: str) -> str:
    return f"diff --git {git_quote(f'a/{before}')} {git_quote(f'b/{after}')}\n"


def render_diff(plan: ChangePlan, contents: Mapping[str, PreContent]) -> bytes:
    def sections() -> Iterator[str]:
        edits = {edit.path: edit.new_content for edit in plan.edits}
        moving = {move.source for move in plan.moves}
        for path in sorted(edits.keys() - moving):
            yield _diff_header(path, path)
            yield from _patch(path, path, contents[path].data, edits[path])
        for move in sorted(plan.moves, key=lambda item: item.source):
            before, after = move.source, move.destination
            yield _diff_header(before, after)
            yield f"rename from {git_quote(before)}\nrename to {git_quote(after)}\n"
            updated = edits.get(before)
            if updated is not None and updated.encode("utf-8") != contents[before].data:
                yield from _patch(before, after, contents[before].data, updated)
        for create in sorted(plan.creates, key=lambda item: item.path):
            path = create.path
            yield _diff_header(path, path)
            yield "new file mode 100644\n"
            yield from _patch(path, path, b"", create.content, added=True)
        for path in sorted(plan.deletes):
            previous = contents[path]
            yield _diff_header(path, path)
            yield f"deleted file mode 100{previous.mode & 0o777:03o}\n"
            yield from _patch(path, path, previous.data, "", deleted=True)

    return "".join(sections()).encode("utf-8")


def preview(
    *,
    operation: str,
    root: str | PathLike[str],
    args_raw: Mapping[str, str],
    language_explicit: str | None,
    options_raw: Mapping[str, object],
    timeout: float,
    env: Mapping[str, str] | None = None,
) -> dict[str, object]:
    # The state module also uses this module's pure renderer when saving a plan.
    from . import backend, state

    root_real = resolve_root(root)
    git_tops = git_worktree_tops(root_real)
    state_dir = state.check_state_dir(state.resolve_state_dir(env), root_real, git_tops)
    args = normalize_args(operation, root_real, git_tops, args_raw)
    source = args["file"] if operation == "rename-symbol" else args["from"]
    language = detect_language(root_real, git_tops, source, language_explicit)
    options = backend_options(language, options_raw)
    reply = backend.run_backend(
        language=language,
        operation=operation,
        root_real=root_real,
        git_tops=git_tops,
        args=args,
        options=options,
        state_dir=state_dir,
        timeout=timeout,
    )
    try:
        saved = state.save_plan(
            root=root_real,
            plan=reply.response["plan"],
            language=language,
            operation=operation,
            request=reply.request,
            env=env,
            preview=True,
        )
    except SemRefactorError as exc:
        if exc.code in ("BACKEND_PROTOCOL_ERROR", "BACKEND_RACE"):
            exc.details["backend"] = reply.backend_details()
        raise
    return {"plan_id": saved.plan_id, "operation": operation, "language": language, **saved.summary}

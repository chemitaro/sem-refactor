from collections.abc import Iterator, Mapping
from difflib import unified_diff
from itertools import islice
from os import PathLike

from .boundary import git_worktree_tops, resolve_root
from .changeplan import ChangePlan
from .errors import SemRefactorError
from .fileops import PreContent
from .language import backend_options, detect_language, normalize_args


def _lines(text: str) -> list[str]:
    *lines, last = text.split("\n")
    terminated = [line + "\n" for line in lines]
    if last:
        terminated.append(last)
    return terminated


def _patch(
    before: str,
    after: str,
    previous: bytes,
    updated: str,
    *,
    added: bool = False,
    deleted: bool = False,
) -> Iterator[str]:
    source = "/dev/null" if added else f"a/{before}"
    destination = "/dev/null" if deleted else f"b/{after}"
    yield f"--- {source}\n+++ {destination}\n"
    try:
        old = previous.decode("utf-8")
    except UnicodeDecodeError:
        yield f"Binary files a/{before} and b/{after} differ\n"
        return

    diff = unified_diff(_lines(old), _lines(updated), n=3, lineterm="")
    for line in islice(diff, 2, None):
        if line.endswith("\n"):
            yield line
        else:
            yield line + "\n"
            if not line.startswith("@@"):
                yield "\\ No newline at end of file\n"


def render_diff(plan: ChangePlan, contents: Mapping[str, PreContent]) -> bytes:
    def sections() -> Iterator[str]:
        edits = {edit.path: edit.new_content for edit in plan.edits}
        moving = {move.source for move in plan.moves}
        for path in sorted(edits.keys() - moving):
            yield f"diff --git a/{path} b/{path}\n"
            yield from _patch(path, path, contents[path].data, edits[path])
        for move in sorted(plan.moves, key=lambda item: item.source):
            before, after = move.source, move.destination
            yield f"diff --git a/{before} b/{after}\nrename from {before}\nrename to {after}\n"
            updated = edits.get(before)
            if updated is not None and updated.encode("utf-8") != contents[before].data:
                yield from _patch(before, after, contents[before].data, updated)
        for create in sorted(plan.creates, key=lambda item: item.path):
            path = create.path
            yield f"diff --git a/{path} b/{path}\nnew file mode 100644\n"
            yield from _patch(path, path, b"", create.content, added=True)
        for path in sorted(plan.deletes):
            previous = contents[path]
            yield f"diff --git a/{path} b/{path}\n"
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

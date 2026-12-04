import os
import tempfile
from collections.abc import Mapping, Sequence
from pathlib import Path
from typing import cast

from . import backend, state
from .boundary import git_worktree_tops, resolve_root
from .errors import SemRefactorError
from .language import backend_options

_ROOT_HINT = "Pass an existing directory with --root."
_STATE_HINT = "Make the state directory writable or set SEM_REFACTOR_STATE_DIR."
_OUTSIDE_HINT = "Set SEM_REFACTOR_STATE_DIR to a path outside the target."
_LISTING_HINT = "Leftover scanning will walk the directory, skipping known exclusions."


def _check(
    ident: str, status: str, message: str, *, language: str | None = None, hint: str | None = None
) -> dict[str, object]:
    return {"id": ident, "language": language, "status": status, "message": message, "hint": hint}


def _message(error: SemRefactorError) -> str:
    return f"{error.code}: {error.message}"


def _skipped_backends(languages: Sequence[str], hint: str) -> list[dict[str, object]]:
    return [
        _check(
            "backend",
            "error",
            "skipped: root or state directory is not usable",
            language=language,
            hint=hint,
        )
        for language in languages
    ]


def _probe_state_directory(
    root: Path, git_tops: tuple[Path, ...], env: Mapping[str, str] | None
) -> tuple[Path | None, dict[str, object]]:
    directory = state.resolve_state_dir(env)
    try:
        directory = state.check_state_dir(directory, root, git_tops)
        state.make_state_directory(directory, root, git_tops)
        fd, temporary = tempfile.mkstemp(prefix=".doctor-", dir=directory)
        try:
            os.close(fd)
        finally:
            os.unlink(temporary)
    except OSError as exc:
        error = state.state_unwritable(directory, exc)
        return None, _check("state_dir", "error", _message(error), hint=_STATE_HINT)
    except SemRefactorError as exc:
        hint = _OUTSIDE_HINT if exc.code == "STATE_DIR_INSIDE_TARGET" else _STATE_HINT
        return None, _check("state_dir", "error", _message(exc), hint=hint)
    return directory, _check("state_dir", "ok", str(directory))


def doctor(
    *,
    root: str | os.PathLike[str],
    language_explicit: str | None,
    options_raw: Mapping[str, object],
    timeout: float,
    env: Mapping[str, str] | None = None,
) -> dict[str, list[dict[str, object]]]:
    languages = (language_explicit,) if language_explicit is not None else tuple(backend.LAUNCHERS)
    options = {
        language: backend_options(
            language, options_raw, filter_other_languages=language_explicit is None
        )
        for language in languages
    }
    try:
        root_real = resolve_root(root)
    except SemRefactorError as exc:
        return {
            "checks": [
                _check("root", "error", _message(exc), hint=_ROOT_HINT),
                _check("state_dir", "error", "skipped: --root is not usable", hint=_ROOT_HINT),
                _check("git_worktree", "error", "skipped: --root is not usable", hint=_ROOT_HINT),
                *_skipped_backends(languages, _ROOT_HINT),
            ]
        }

    git_tops = git_worktree_tops(root_real)
    state_dir, state_check = _probe_state_directory(root_real, git_tops, env)
    if git_tops:
        top = min(git_tops, key=lambda path: len(path.parts))
        git_check = _check("git_worktree", "ok", str(top))
    else:
        git_check = _check("git_worktree", "warning", "No Git worktree found", hint=_LISTING_HINT)
    checks = [_check("root", "ok", str(root_real)), state_check, git_check]
    if state_dir is None:
        state_hint = cast(str, state_check["hint"])
        return {"checks": [*checks, *_skipped_backends(languages, state_hint)]}

    for language in languages:
        try:
            reply = backend.run_backend(
                language=language,
                operation="doctor",
                root_real=root_real,
                git_tops=git_tops,
                args={},
                options=options[language],
                state_dir=state_dir,
                timeout=timeout,
            )
        except SemRefactorError as exc:
            checks.append(
                _check(
                    "backend",
                    "error",
                    _message(exc),
                    language=language,
                    hint=exc.hint or backend.failure_hint(exc.code, language),
                )
            )
            continue
        reported = cast(list[dict[str, object]], reply.response["checks"])
        checks.extend({"hint": None, **check, "language": language} for check in reported)
    return {"checks": checks}

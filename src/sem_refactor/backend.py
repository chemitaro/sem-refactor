import importlib.util
import json
import math
import os
import secrets
import selectors
import shutil
import signal
import subprocess
import sys
import time
from collections.abc import Callable, Generator, Mapping
from contextlib import contextmanager, suppress
from dataclasses import dataclass
from datetime import UTC, datetime
from pathlib import Path
from types import FrameType
from typing import BinaryIO, NoReturn, cast

from . import state
from .changeplan import object_field, string_field
from .errors import SemRefactorError
from .fileops import defer_interrupt

PROTOCOL = "sem-refactor.backend/v1"
TYPESCRIPT_BACKEND: Path = Path(__file__).resolve().parent / "backends/typescript/backend.mjs"
GRACE = 2.0
_POLL_INTERVAL = 0.1
_TIMEOUT_HINT = "Increase --timeout."
_PROTOCOL_HINT = "The backend returned an invalid response; reinstall or update sem-refactor."
_ARGUMENT_HINT = "Check the command arguments against the target code."
HINTS = {
    "SYMBOL_NOT_FOUND": _ARGUMENT_HINT,
    "SYMBOL_AMBIGUOUS": _ARGUMENT_HINT,
    "DESTINATION_EXISTS": _ARGUMENT_HINT,
    "NAME_CONFLICT": _ARGUMENT_HINT,
    "MOVE_BREAKS_BARREL": (
        "Update the imports that use the moved name through a barrel, "
        "or re-export it from the destination, then preview again."
    ),
    "UNSUPPORTED_SYNTAX": _ARGUMENT_HINT,
    "UNSUPPORTED_TARGET": _ARGUMENT_HINT,
    "INVALID_REQUEST": _ARGUMENT_HINT,
    "UNSUPPORTED_ENGINE": "Run `sem-refactor doctor` and install a supported engine version.",
    "ENGINE_ERROR": "See details and stderr_tail; report the engine error if it persists.",
    "BACKEND_RACE": "Files changed while the plan was computed; run the command again.",
}

REASON_HINTS: dict[str, dict[str, str]] = {
    "move-file": {
        "engine_cannot_parse": (
            "Rope, the engine, cannot parse the files in details.files (a Rope limitation, for "
            "example a keyword argument with a string in a return annotation). Each line and "
            "column is where Rope's scan stopped, usually just after the construct it cannot "
            "read; message names the token. No plan was made. Rewrite those constructs so Rope "
            "can read them, or make this change by hand."
        ),
        "namespace_package": (
            "The source directory has no __init__.py, so it is a namespace package, which file "
            "moves do not support. sem-refactor does not create __init__.py for you: if the "
            "project should treat this directory as a regular package, add an empty __init__.py "
            "to it and preview again; if it is a namespace package on purpose, move it by hand."
        ),
        "destination_not_in_package": (
            "An existing directory on the destination path (details.path) has no __init__.py, or "
            "the destination is the top level of a source folder. sem-refactor does not create "
            "__init__.py in an existing directory: if details.path is a package directory that "
            "should be a regular package, add an empty __init__.py to it and preview again. If "
            "details.path is a source folder, do not add __init__.py there; choose a destination "
            "inside a package."
        ),
        "source_not_in_package": (
            "A directory between the source folder and the source (details.path) has no "
            "__init__.py. sem-refactor does not create it for you: if that directory should be a "
            "regular package, add an empty __init__.py to it and preview again."
        ),
        "source_folder_is_package": (
            "The source folder (details.path) itself contains __init__.py. Pass the directory "
            "above the top-level package with --source-root and preview again."
        ),
        "destination_inside_source": (
            "A package cannot move into itself. Move it in two steps: first to a free sibling "
            "path (for example pkg/a to pkg/b), then to the final destination (pkg/b to pkg/a/b). "
            "The second move creates the missing pkg/a/__init__.py. Preview and apply each step. "
            "The second move creates pkg/a/__init__.py only when pkg/a no longer exists; if pkg/a "
            "remains (for example with files sem-refactor does not read, such as __pycache__), "
            "add an empty __init__.py to it before the second move or remove the leftover files."
        ),
        "intermediate_exists": (
            "This move changes both the directory and the name, and both one-step intermediate "
            "paths already exist. Move in two steps through a free path: rename first, then move "
            "the directory, or the reverse."
        ),
        "outside_source_folders": (
            "The path is outside the Python source folders. Pass --source-root for the directory "
            "that contains the top-level package (repeat it for several) and preview again."
        ),
        "source_folder": (
            "A source folder itself cannot move. Move the packages or modules inside it."
        ),
        "init_module": (
            "Move the package directory instead of its __init__.py, and do not use __init__.py as "
            "a destination file name."
        ),
        "not_a_module": "Pass a .py module or a package directory that contains __init__.py.",
        "not_a_module_path": (
            "The destination must be a .py path for a module or a directory path for a package, "
            "and each part must be a Python identifier that is not a keyword."
        ),
        "not_in_listing": (
            "The source is excluded from the files sem-refactor reads (for example by "
            ".gitignore). Move it by hand, or stop excluding it and preview again."
        ),
        "import_not_rewritten": (
            "The engine left an import that still points at the old module (details.path, "
            "details.line), for example inside a function. Change that import to a module-level "
            "absolute import and preview again, or make the move by hand."
        ),
        "relative_import_not_rewritten": (
            "The engine left a relative import that would resolve differently after the move "
            "(details.path, details.line). Change it to an absolute import and preview again, or "
            "make the move by hand."
        ),
    },
    "rename-symbol": {
        "engine_cannot_parse": (
            "Rope, the engine, cannot parse the files in details.files (a Rope limitation, for "
            "example a keyword argument with a string in a return annotation). Each line and "
            "column is where Rope's scan stopped, usually just after the construct it cannot "
            "read; message names the token. No plan was made. Rewrite those constructs so Rope "
            "can read them, or make this change by hand."
        ),
    },
    "move-symbol": {
        "engine_cannot_parse": (
            "Rope, the engine, cannot parse the files in details.files (a Rope limitation, for "
            "example a keyword argument with a string in a return annotation). Each line and "
            "column is where Rope's scan stopped, usually just after the construct it cannot "
            "read; message names the token. No plan was made. Rewrite those constructs so Rope "
            "can read them, or make this change by hand."
        ),
        "source_not_in_package": (
            "A directory between the source folder and the source module (details.path) "
            "has no __init__.py, so the module's import name depends on how the code runs "
            "(for example pytest's rootdir and import mode, or sys.path), and sem-refactor "
            "cannot determine it safely. If the code imports the modules in "
            "details.import_root, the nearest such directory, by their names relative to "
            "it, as pytest's default prepend import mode does for test files, pass "
            "details.import_root with --source-root in addition to the source roots you "
            "already use (--source-root replaces the default source roots, so list them "
            "too) and preview again. If the directory should be a regular package, add an "
            "empty __init__.py to it instead."
        ),
        "destination_not_in_package": (
            "A directory between the source folder and the destination (details.path) has "
            "no __init__.py. sem-refactor does not create it for you: if that directory "
            "should be a regular package, add an empty __init__.py to it and preview "
            "again; otherwise choose a destination inside a package."
        ),
        "class_attribute_not_supported": (
            "The symbol is an attribute of a class (details.classes, details.line), and "
            "move-symbol moves only top-level classes, functions, and assignments. Move class "
            "attributes and update their references by hand, then verify."
        ),
    },
}


def failure_hint(code: str, language: str) -> str:
    hints = {
        "BACKEND_START_FAILED": f"Install the {language} backend (and Node.js for typescript).",
        "BACKEND_TIMEOUT": _TIMEOUT_HINT,
        "BACKEND_PROTOCOL_ERROR": _PROTOCOL_HINT,
        "STATE_DIR_UNWRITABLE": "Make the state directory writable or set SEM_REFACTOR_STATE_DIR.",
    }
    return hints.get(code, HINTS.get(code, "See message and details."))


def _start_error(language: str, reason: str, **details: object) -> SemRefactorError:
    return SemRefactorError(
        "BACKEND_START_FAILED",
        "Cannot start the backend",
        hint=failure_hint("BACKEND_START_FAILED", language),
        details={
            "reason": reason,
            **details,
            "backend": _backend_details(language, "", None),
        },
    )


def _launch_python() -> list[str]:
    module = "sem_refactor.backends.python"
    try:
        installed = importlib.util.find_spec(module) is not None
    except (ImportError, ValueError):
        installed = False
    if not installed:
        raise _start_error("python", "not_installed")
    return [sys.executable, "-I", "-B", "-m", module]


def _launch_typescript() -> list[str]:
    node = shutil.which("node")
    if node is None:
        raise _start_error("typescript", "node_not_found")
    if not TYPESCRIPT_BACKEND.is_file():
        raise _start_error("typescript", "not_installed")
    return [node, str(TYPESCRIPT_BACKEND)]


LAUNCHERS: dict[str, Callable[[], list[str]]] = {
    "python": _launch_python,
    "typescript": _launch_typescript,
}


def _backend_details(language: str, stderr_tail: str, returncode: int | None) -> dict[str, object]:
    return {"language": language, "stderr_tail": stderr_tail, "returncode": returncode}


@dataclass(frozen=True)
class BackendReply:
    request: dict[str, object]
    response: dict[str, object]
    language: str
    stderr_tail: str
    returncode: int

    def backend_details(self) -> dict[str, object]:
        return _backend_details(self.language, self.stderr_tail, self.returncode)


def _make_work_directory(
    state_dir: Path, root: Path, git_tops: tuple[Path, ...]
) -> tuple[Path, tuple[int, int]]:
    state_dir = state.check_state_dir(state_dir, root, git_tops)
    state.make_state_directory(state_dir, root, git_tops)
    temporary = state_dir / "tmp"
    state.make_state_directory(temporary, root, git_tops)
    timestamp = datetime.now(UTC).strftime("%Y%m%dT%H%M%SZ")
    while True:
        path = temporary / f"{timestamp}-{secrets.token_hex(4)}"
        try:
            identity = state.make_owned_state_directory(path, root, git_tops)
        except FileExistsError:
            continue
        return path, identity


@contextmanager
def _defer_sigint() -> Generator[None, None, None]:
    """Defer SIGINT until the caller has received the child process handle."""
    previous_handler = signal.getsignal(signal.SIGINT)
    if previous_handler is None or previous_handler == signal.SIG_IGN:
        # Preserve native handlers and let the child inherit SIG_IGN as usual.
        yield
        return

    pending: tuple[int, FrameType | None] | None = None

    def remember(signum: int, frame: FrameType | None) -> None:
        nonlocal pending
        pending = (signum, frame)

    try:
        signal.signal(signal.SIGINT, remember)
    except ValueError:
        # Only the main thread can change signal handlers.
        yield
        return

    try:
        yield
    finally:
        signal.signal(signal.SIGINT, previous_handler)
        if pending is not None and callable(previous_handler):
            previous_handler(*pending)


def _kill_group(process: subprocess.Popen[bytes]) -> None:
    with suppress(ProcessLookupError, PermissionError):
        os.killpg(process.pid, signal.SIGKILL)


@dataclass(frozen=True)
class _ProcessOutput:
    returncode: int | None
    stdout: bytes
    stderr_tail: str
    pipes_open: bool


def _exchange(
    process: subprocess.Popen[bytes], request: Mapping[str, object], deadline: float
) -> _ProcessOutput:
    stdin, stdout, stderr = process.stdin, process.stdout, process.stderr
    assert stdin is not None and stdout is not None and stderr is not None
    buffers = {stdout: bytearray(), stderr: bytearray()}
    drain_deadline: float | None = None
    returncode: int | None = None
    try:
        remaining = memoryview(json.dumps(dict(request), allow_nan=False).encode("utf-8"))
        with selectors.DefaultSelector() as selector:
            for stream in (stdin, stdout, stderr):
                os.set_blocking(stream.fileno(), False)
                event = selectors.EVENT_WRITE if stream is stdin else selectors.EVENT_READ
                selector.register(stream, event)

            while True:
                now = time.monotonic()
                if drain_deadline is None:
                    returncode = process.poll()
                    if returncode is not None or now >= deadline:
                        _kill_group(process)
                        process.wait()
                        drain_deadline = time.monotonic() + GRACE
                        if not stdin.closed:
                            selector.unregister(stdin)
                            stdin.close()
                if drain_deadline is None:
                    wait = max(0.0, min(_POLL_INTERVAL, deadline - now))
                else:
                    wait = drain_deadline - time.monotonic()
                    if not selector.get_map() or wait <= 0:
                        break
                for key, _ in selector.select(wait):
                    stream = cast(BinaryIO, key.fileobj)
                    try:
                        if stream is stdin:
                            remaining = remaining[os.write(key.fd, remaining) :]
                            if remaining:
                                continue
                        else:
                            chunk = os.read(key.fd, 65536)
                            if chunk:
                                buffers[stream].extend(chunk)
                                continue
                    except BlockingIOError:
                        continue
                    except BrokenPipeError:
                        if stream is not stdin:
                            raise
                    selector.unregister(stream)
                    stream.close()
            pipes_open = bool(selector.get_map())
        return _ProcessOutput(
            returncode,
            bytes(buffers[stdout]),
            buffers[stderr].decode("utf-8", errors="replace")[-4000:],
            pipes_open,
        )
    finally:
        if drain_deadline is None:
            _kill_group(process)
        for stream in (stdin, stdout, stderr):
            stream.close()
        process.wait()


def _invalid_response(field: str, **details: object) -> SemRefactorError:
    return SemRefactorError(
        "BACKEND_PROTOCOL_ERROR",
        f"Invalid backend response field: {field}",
        details={"field": field, **details},
    )


def _reject_constant(value: str) -> NoReturn:
    raise ValueError(f"Invalid JSON constant: {value}")


def _check_doctor_checks(value: object) -> None:
    if not isinstance(value, list):
        raise _invalid_response("checks")
    required = {"id", "status", "message"}
    for index, item in enumerate(cast(list[object], value)):
        field = f"checks[{index}]"
        check = object_field(item, field)
        if not required <= check.keys() <= required | {"hint"}:
            raise _invalid_response(field)
        string_field(check["id"], f"{field}.id")
        string_field(check["message"], f"{field}.message")
        if check["status"] not in ("ok", "warning", "error"):
            raise _invalid_response(f"{field}.status")
        hint = check.get("hint")
        if hint is not None:
            string_field(hint, f"{field}.hint")


def _decode_response(stdout: bytes, operation: str, returncode: int) -> dict[str, object]:
    try:
        decoded: object = json.loads(stdout.decode("utf-8"), parse_constant=_reject_constant)
        # Ensure all nested values can round-trip through the UTF-8 CLI envelope.
        json.dumps(decoded, ensure_ascii=False, allow_nan=False).encode("utf-8")
    except (ValueError, RecursionError) as exc:
        raise _invalid_response("stdout") from exc
    response = object_field(decoded, "stdout")
    if response.get("protocol") != PROTOCOL:
        raise _invalid_response("protocol")
    ok = response.get("ok")
    if type(ok) is not bool:
        raise _invalid_response("ok")
    success_field = "checks" if operation == "doctor" else "plan"
    if response.keys() != {"protocol", "ok", success_field if ok else "error"}:
        raise _invalid_response("response")
    if ok:
        if returncode != 0:
            raise _invalid_response("returncode")
        if operation == "doctor":
            _check_doctor_checks(response["checks"])
        return response

    error = object_field(response["error"], "error")
    required = {"code", "message"}
    if not required <= error.keys() <= required | {"details"}:
        raise _invalid_response("error")
    code = string_field(error["code"], "error.code")
    message = string_field(error["message"], "error.message")
    details = object_field(error.get("details", {}), "error.details")
    if code not in HINTS:
        raise _invalid_response("error.code", backend_code=code)
    hint = HINTS[code]
    reason = details.get("reason")
    if isinstance(reason, str):
        hint = REASON_HINTS.get(operation, {}).get(reason, hint)
    raise SemRefactorError(code, message, hint=hint, details=details)


def run_backend(
    *,
    language: str,
    operation: str,
    root_real: Path,
    git_tops: tuple[Path, ...],
    args: Mapping[str, str],
    options: Mapping[str, object],
    state_dir: Path,
    timeout: float,
) -> BackendReply:
    work_dir: Path | None = None
    work_dir_identity: tuple[int, int] | None = None
    try:
        with defer_interrupt():
            work_dir, work_dir_identity = _make_work_directory(state_dir, root_real, git_tops)
        command = LAUNCHERS[language]()
        request: dict[str, object] = {
            "protocol": PROTOCOL,
            "operation": operation,
            "root": str(root_real),
            "args": dict(args),
            "options": dict(options),
        }
        deadline = time.monotonic() + timeout
        request["started_at_ns"] = time.time_ns()
        process: subprocess.Popen[bytes] | None = None
        try:
            with _defer_sigint():
                try:
                    remaining = deadline - time.monotonic()
                    milliseconds = remaining * 1000
                    # The CLI accepts finite timeouts even if conversion to milliseconds overflows.
                    rounded = (
                        math.ceil(milliseconds)
                        if math.isfinite(milliseconds)
                        else int(remaining) * 1000
                    )
                    process = subprocess.Popen(
                        command,
                        stdin=subprocess.PIPE,
                        stdout=subprocess.PIPE,
                        stderr=subprocess.PIPE,
                        cwd=work_dir,
                        env={
                            **os.environ,
                            "TMPDIR": str(work_dir),
                            "SEM_REFACTOR_BACKEND_TIMEOUT_MS": str(max(1, rounded)),
                        },
                        start_new_session=True,
                    )
                except OSError as exc:
                    raise _start_error(language, "exec_failed", errno=exc.errno) from exc
            output = _exchange(process, request, deadline)
        except BaseException:
            if process is not None:
                # _exchange may have been interrupted before its own cleanup.
                if process.returncode is None:
                    _kill_group(process)
                for stream in (process.stdin, process.stdout, process.stderr):
                    if stream is not None:
                        with suppress(OSError):
                            stream.close()
                process.wait()
            raise
        diagnostics = _backend_details(language, output.stderr_tail, output.returncode)
        if output.returncode is None:
            raise SemRefactorError(
                "BACKEND_TIMEOUT",
                "The backend timed out",
                hint=_TIMEOUT_HINT,
                details={"timeout": timeout, "backend": diagnostics},
            )
        if output.pipes_open:
            raise SemRefactorError(
                "BACKEND_PROTOCOL_ERROR",
                "The backend left output pipes open",
                hint=_PROTOCOL_HINT,
                details={"field": "stdout", "reason": "pipe_not_closed", "backend": diagnostics},
            )
        try:
            response = _decode_response(output.stdout, operation, output.returncode)
        except SemRefactorError as exc:
            if exc.code == "BACKEND_PROTOCOL_ERROR":
                exc.hint = _PROTOCOL_HINT
            exc.details["backend"] = diagnostics
            raise
        return BackendReply(
            request,
            response,
            language,
            output.stderr_tail,
            output.returncode,
        )
    finally:
        if work_dir is not None and work_dir_identity is not None:
            state.remove_owned_state_directory(work_dir, work_dir_identity, root_real, git_tops)

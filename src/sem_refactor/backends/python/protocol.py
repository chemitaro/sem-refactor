import json
import os
import sys
import traceback
from contextlib import redirect_stdout
from dataclasses import dataclass
from pathlib import Path
from typing import BinaryIO, NoReturn, cast

PROTOCOL = "sem-refactor.backend/v1"
ERROR_CODES = frozenset(
    {
        "SYMBOL_NOT_FOUND",
        "SYMBOL_AMBIGUOUS",
        "DESTINATION_EXISTS",
        "NAME_CONFLICT",
        "UNSUPPORTED_SYNTAX",
        "UNSUPPORTED_TARGET",
        "INVALID_REQUEST",
        "UNSUPPORTED_ENGINE",
        "ENGINE_ERROR",
        "BACKEND_RACE",
    }
)


class BackendError(Exception):
    def __init__(self, code: str, message: str, details: dict[str, object]) -> None:
        if code not in ERROR_CODES:
            raise ValueError(f"Unknown backend error code: {code}")
        super().__init__(message)
        self.code = code
        self.details = details


@dataclass(frozen=True)
class Options:
    source_roots: tuple[str, ...] | None = None
    python_venv: str | None = None


@dataclass(frozen=True)
class Request:
    operation: str
    root: Path
    args: dict[str, str]
    options: Options
    started_at_ns: int


def _invalid(field: str) -> BackendError:
    return BackendError("INVALID_REQUEST", f"Invalid request field: {field}", {"field": field})


def _reject_constant(value: str) -> NoReturn:
    raise ValueError(f"Invalid JSON constant: {value}")


def _object(value: object, field: str) -> dict[str, object]:
    if not isinstance(value, dict):
        raise _invalid(field)
    return cast(dict[str, object], value)


def _options(value: object) -> Options:
    options = _object(value, "options")
    if options.keys() - {"source_roots", "python_venv"}:
        raise _invalid("options")
    source_roots = options.get("source_roots")
    python_venv = options.get("python_venv")
    roots: tuple[str, ...] | None = None
    if "source_roots" in options:
        if not isinstance(source_roots, list) or not all(
            isinstance(item, str) for item in cast(list[object], source_roots)
        ):
            raise _invalid("options.source_roots")
        roots = tuple(cast(list[str], source_roots))
    if "python_venv" in options and not isinstance(python_venv, str):
        raise _invalid("options.python_venv")
    return Options(roots, cast(str | None, python_venv))


def read_request(stream: BinaryIO, cwd: Path) -> Request:
    try:
        decoded: object = json.loads(stream.read().decode("utf-8"), parse_constant=_reject_constant)
        json.dumps(decoded, ensure_ascii=False, allow_nan=False).encode("utf-8")
    except (ValueError, RecursionError) as error:
        raise _invalid("stdin") from error
    request = _object(decoded, "request")
    if request.keys() != {"protocol", "operation", "root", "args", "options", "started_at_ns"}:
        raise _invalid("request")
    if request["protocol"] != PROTOCOL:
        raise _invalid("protocol")
    operation = request["operation"]
    if operation == "move-symbol":
        raise BackendError(
            "INVALID_REQUEST",
            "Operation is not implemented",
            {
                "field": "operation",
                "reason": "operation_not_implemented",
            },
        )
    if not isinstance(operation, str) or operation not in ("doctor", "rename-symbol", "move-file"):
        raise _invalid("operation")
    root_value = request["root"]
    if (
        not isinstance(root_value, str)
        or "\x00" in root_value
        or not Path(root_value).is_absolute()
    ):
        raise _invalid("root")
    root = Path(os.path.realpath(root_value))
    if not root.is_dir():
        raise _invalid("root")
    started = request["started_at_ns"]
    if not isinstance(started, int) or isinstance(started, bool):
        raise _invalid("started_at_ns")
    args = _object(request["args"], "args")
    expected_args: dict[str, set[str]] = {
        "doctor": set(),
        "rename-symbol": {"file", "symbol", "new_name"},
        "move-file": {"from", "to"},
    }
    if args.keys() != expected_args[operation] or any(
        not isinstance(arg, str) or not arg for arg in args.values()
    ):
        raise _invalid("args")
    options = _options(request["options"])
    if cwd.resolve().is_relative_to(root):
        raise BackendError(
            "INVALID_REQUEST",
            "Backend cwd must be outside root",
            {
                "reason": "cwd_inside_root",
            },
        )
    return Request(operation, root, cast(dict[str, str], args), options, started)


def _execute(request: Request) -> dict[str, object]:
    if request.operation == "doctor":
        from .doctor import checks

        return {"checks": checks(request.root, request.options)}

    from .operations import move_file, rename_symbol

    operate = move_file if request.operation == "move-file" else rename_symbol
    return {"plan": operate(request, Path.cwd())}


def _run() -> dict[str, object]:
    try:
        payload = _execute(read_request(sys.stdin.buffer, Path.cwd()))
        return {"protocol": PROTOCOL, "ok": True, **payload}
    except BackendError as error:
        failure: dict[str, object] = {
            "code": error.code,
            "message": str(error),
            "details": error.details,
        }
    except Exception as error:
        traceback.print_exc()
        message = str(error).encode("utf-8", errors="backslashreplace").decode("utf-8")
        failure = {
            "code": "ENGINE_ERROR",
            "message": "Backend operation failed",
            "details": {"exception": type(error).__name__, "message": message},
        }
    return {"protocol": PROTOCOL, "ok": False, "error": failure}


def main() -> int:
    stdout_fd = sys.stdout.fileno()
    sys.stdout.flush()
    with os.fdopen(os.dup(stdout_fd), "wb") as reply:
        os.dup2(sys.stderr.fileno(), stdout_fd)
        try:
            with redirect_stdout(sys.stderr):
                response = _run()
            reply.write(json.dumps(response, ensure_ascii=False, allow_nan=False).encode("utf-8"))
        finally:
            os.dup2(reply.fileno(), stdout_fd)
    return 0 if response["ok"] else 1

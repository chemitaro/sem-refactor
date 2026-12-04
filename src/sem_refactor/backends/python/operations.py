import errno
import stat
from pathlib import Path, PurePosixPath

from .environment import Environment, resolve_environment
from .protocol import BackendError, Request
from .symbols import qualified_name, resolve_symbol
from .workspace import OperationResult, build_plan, source_lstat


def _target_file(root: Path, path: str) -> None:
    try:
        info = source_lstat(root, path)
    except FileNotFoundError as error:
        raise BackendError(
            "INVALID_REQUEST",
            "Source file does not exist",
            {"path": path, "reason": "file_not_found"},
        ) from error
    except ValueError:
        pass
    except OSError as error:
        if error.errno not in {errno.ELOOP, errno.ENOTDIR}:
            raise
    else:
        if stat.S_ISREG(info.st_mode) and PurePosixPath(path).suffix in {".py", ".pyi"}:
            return
    raise BackendError(
        "UNSUPPORTED_TARGET", "Expected a regular Python file within root", {"path": path}
    )


def rename_symbol(request: Request, cwd: Path) -> dict[str, object]:
    environment = resolve_environment(request.root, request.options)
    path = request.args["file"]
    symbol = request.args["symbol"]
    new_name = request.args["new_name"]
    _target_file(request.root, path)

    def operate(shadow: Path, env: Environment) -> OperationResult:
        from .engine import open_project

        source = shadow / path
        if not source.is_file():
            raise BackendError(
                "UNSUPPORTED_TARGET",
                "Target file is excluded from the shadow workspace",
                {"path": path, "reason": "not_in_listing"},
            )
        location = resolve_symbol(source.read_bytes(), path, symbol, new_name)
        with open_project(shadow, env) as project:
            return project.rename(path, location, new_name)

    result = build_plan(request.root, cwd, request.started_at_ns, environment, operate)
    return {
        **result.changes,
        "warnings": list(result.warnings),
        "conflicts": [],
        "leftover_patterns": [qualified_name(path, environment.source_folders, symbol)],
        "engine": {"name": "rope", "version": environment.rope_version},
    }

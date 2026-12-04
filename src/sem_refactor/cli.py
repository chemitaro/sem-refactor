import argparse
import json
import sys
import traceback
from collections.abc import Sequence
from typing import NoReturn

from .errors import SemRefactorError


class ArgumentParser(argparse.ArgumentParser):
    def error(self, message: str) -> NoReturn:
        raise SemRefactorError("INVALID_ARGUMENT", message)


def main(argv: Sequence[str] | None = None) -> int:
    args = list(sys.argv[1:] if argv is None else argv)
    command = "apply" if args[:1] == ["apply"] else None
    try:
        parser = ArgumentParser(prog="sem-refactor", allow_abbrev=False)
        commands = parser.add_subparsers(dest="command", required=True)
        apply = commands.add_parser("apply", help="Apply a saved plan", allow_abbrev=False)
        apply.add_argument("--root", required=True)
        apply.add_argument("--plan", required=True)
        apply.add_argument("--json", action="store_true")
        parser.parse_args(args)
        raise NotImplementedError("Plan application is not implemented yet")
    except SystemExit as exc:
        if exc.code == 0:
            return 0
        raise
    except SemRefactorError as exc:
        error = exc
    except BaseException as exc:
        traceback.print_exc()
        error = SemRefactorError(
            "INTERNAL_ERROR",
            "Unexpected internal error",
            details={"exception": type(exc).__name__},
        )

    envelope = {
        "schema": "sem-refactor.cli/v1",
        "command": command,
        "ok": False,
        "result": None,
        "error": {
            "code": error.code,
            "message": error.message,
            "hint": error.hint,
            "details": error.details,
        },
    }
    print(json.dumps(envelope, ensure_ascii=False, sort_keys=False))
    return error.exit_code


def entrypoint() -> None:
    sys.exit(main())

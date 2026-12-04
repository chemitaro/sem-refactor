import argparse
import json
import math
import sys
import traceback
from collections.abc import Sequence
from importlib import metadata
from typing import NoReturn, cast

from . import __version__
from .apply import apply_plan
from .doctor import doctor
from .errors import SemRefactorError
from .preview import preview
from .skill_installer import install_skill

_PREVIEW_ARGUMENTS = {
    "move-file": {"--from": "from", "--to": "to"},
    "move-symbol": {"--from": "from", "--symbol": "symbol", "--to": "to"},
    "rename-symbol": {"--file": "file", "--symbol": "symbol", "--to": "new_name"},
}


class ArgumentParser(argparse.ArgumentParser):
    def error(self, message: str) -> NoReturn:
        raise SemRefactorError("INVALID_ARGUMENT", message)


def _package_version() -> str:
    try:
        return metadata.version("sem-refactor")
    except metadata.PackageNotFoundError:
        return __version__


def _timeout(value: str) -> float:
    try:
        seconds = float(value)
    except ValueError as exc:
        raise argparse.ArgumentTypeError("expected a positive, finite number of seconds") from exc
    if not math.isfinite(seconds) or seconds <= 0:
        raise argparse.ArgumentTypeError("expected a positive, finite number of seconds")
    return seconds


def _add_backend_arguments(parser: argparse.ArgumentParser) -> None:
    parser.add_argument("--root", required=True)
    parser.add_argument("--language", choices=("python", "typescript"))
    parser.add_argument("--timeout", type=_timeout, default=120.0)
    parser.add_argument("--json", action="store_true")
    parser.add_argument("--source-root", dest="source_roots", action="append")
    parser.add_argument("--python-venv")
    parser.add_argument("--tsconfig", dest="tsconfigs", action="append")


def main(argv: Sequence[str] | None = None) -> int:
    args = list(sys.argv[1:] if argv is None else argv)
    command = (
        args[0]
        if args and args[0] in ("apply", "doctor", "install-skill", *_PREVIEW_ARGUMENTS)
        else None
    )
    result: object = None
    error: SemRefactorError | None = None
    try:
        parser = ArgumentParser(prog="sem-refactor", allow_abbrev=False)
        parser.add_argument(
            "--version", action="version", version=f"sem-refactor {_package_version()}"
        )
        commands = parser.add_subparsers(dest="command", required=True)
        apply = commands.add_parser("apply", help="Apply a saved plan", allow_abbrev=False)
        apply.add_argument("--root", required=True)
        apply.add_argument("--plan", required=True)
        apply.add_argument("--json", action="store_true")
        _add_backend_arguments(
            commands.add_parser("doctor", help="Check the target and backends", allow_abbrev=False)
        )
        install = commands.add_parser(
            "install-skill", help="Install the bundled agent skill", allow_abbrev=False
        )
        install.add_argument("--target")
        install.add_argument("--dry-run", action="store_true")
        install.add_argument("--force", action="store_true")
        install.add_argument("--json", action="store_true")
        for operation, arguments in _PREVIEW_ARGUMENTS.items():
            subparser = commands.add_parser(operation, allow_abbrev=False)
            _add_backend_arguments(subparser)
            for flag, name in arguments.items():
                subparser.add_argument(flag, dest=name, required=True)
        namespace = parser.parse_args(args)
        operation = cast(str, namespace.command)
        if operation == "install-skill":
            result = install_skill(
                cast(str | None, namespace.target),
                dry_run=cast(bool, namespace.dry_run),
                force=cast(bool, namespace.force),
            )
        elif operation == "apply":
            result = apply_plan(cast(str, namespace.root), cast(str, namespace.plan))
        else:
            root = cast(str, namespace.root)
            language = cast(str | None, namespace.language)
            options = {
                "source_roots": namespace.source_roots,
                "python_venv": namespace.python_venv,
                "tsconfigs": namespace.tsconfigs,
            }
            timeout = cast(float, namespace.timeout)
            if operation == "doctor":
                result = doctor(
                    root=root, language_explicit=language, options_raw=options, timeout=timeout
                )
            else:
                result = preview(
                    operation=operation,
                    root=root,
                    args_raw={
                        name: cast(str, getattr(namespace, name))
                        for name in _PREVIEW_ARGUMENTS[operation].values()
                    },
                    language_explicit=language,
                    options_raw=options,
                    timeout=timeout,
                )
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
        "ok": error is None,
        "result": result,
        "error": None
        if error is None
        else {
            "code": error.code,
            "message": error.message,
            "hint": error.hint,
            "details": error.details,
        },
    }
    print(json.dumps(envelope, ensure_ascii=False, allow_nan=False))
    return 0 if error is None else error.exit_code


def entrypoint() -> None:
    sys.exit(main())

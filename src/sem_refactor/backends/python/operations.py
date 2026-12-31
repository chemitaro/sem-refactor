import errno
import stat
from pathlib import Path, PurePosixPath

from .comments import removed_comments
from .environment import Environment, resolve_environment
from .evaluation import place_after_dependencies
from .layout import order_future_imports, tidy_module
from .lazy_imports import rewrite_imports
from .movefile import ImportChange, check_imports, file_package, validate_move
from .protocol import BackendError, Request
from .source import decode_source
from .symbols import qualified_name, resolve_symbol
from .workspace import (
    OperationResult,
    ResourceEvent,
    Warning,
    build_plan,
    final_paths,
    source_lstat,
)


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
        from .engine import annotated_arguments, open_project

        source = shadow / path
        if not source.is_file():
            raise BackendError(
                "UNSUPPORTED_TARGET",
                "Target file is excluded from the shadow workspace",
                {"path": path, "reason": "not_in_listing"},
            )
        location = resolve_symbol(source.read_bytes(), path, symbol, new_name)
        # Rope analyzes before it writes the shadow, so the shadow still holds the originals.
        with (
            annotated_arguments(lambda: _python_sources(shadow)),
            open_project(shadow, env) as project,
        ):
            return project.rename(path, location, new_name)

    result = build_plan(request.root, cwd, request.started_at_ns, environment, operate)
    return {
        **result.changes,
        "warnings": list(result.warnings),
        "conflicts": [],
        "leftover_patterns": [qualified_name(path, environment.source_folders, symbol)],
        "engine": {"name": "rope", "version": environment.rope_version},
    }


def move_file(request: Request, cwd: Path) -> dict[str, object]:
    environment = resolve_environment(request.root, request.options)
    move = validate_move(
        request.root, request.args["from"], request.args["to"], environment.source_folders
    )

    def operate(shadow: Path, env: Environment) -> OperationResult:
        from .engine import annotated_arguments, open_project

        move.check_listing(shadow)
        originals = {
            file.relative_to(shadow).as_posix(): (
                file.read_bytes() if file.suffix in {".py", ".pyi"} else None
            )
            for file in shadow.rglob("*")
            if file.is_file()
        }
        events: list[ResourceEvent] = []
        warnings: list[Warning] = []
        sources = {path: content for path, content in originals.items() if content is not None}
        with annotated_arguments(lambda: sources), open_project(shadow, env) as project:
            for directory in move.new_directories:
                if not (shadow / directory).is_dir():
                    project.create_folder(directory.as_posix())
                if directory != move.destination_folder and directory.is_relative_to(
                    move.destination_folder
                ):
                    events.extend(project.create_file((directory / "__init__.py").as_posix()))
            if move.is_package and move.source.parent != move.steps[-1].parent:
                events.extend(project.preserve_package_imports(move.source.as_posix()))
            if not move.is_package:
                old, new = move.module_names()
                for path, content in sources.items():
                    if old.split(".")[-1].encode() not in content:
                        continue
                    source = project.read_source(path)
                    rewritten = rewrite_imports(source, old, new)
                    if rewritten != source:
                        changeset = project.changes()
                        changeset.edit(path, rewritten)
                        events.extend(project.apply_changes(changeset))
            current = move.source
            for destination in move.steps:
                if current.parent != destination.parent:
                    events.extend(
                        project.move_module(current.as_posix(), destination.parent.as_posix())
                    )
                else:
                    name = destination.name if move.is_package else destination.stem
                    renamed = project.rename_module(current.as_posix(), name)
                    events.extend(renamed.events)
                    warnings.extend(renamed.warnings)
                current = destination
        paths = final_paths(originals, tuple(events))
        changes = [
            ImportChange(original, content, path, (shadow / path).read_bytes())
            for path, original in paths.items()
            if original is not None and (content := originals[original]) is not None
        ]
        check_imports(changes, env.source_folders, *move.module_names())
        warnings.extend(
            removed_comments(
                ([(change.original_path, change.original)], [change.content])
                for change in changes
                if change.content != change.original
            )
        )
        return OperationResult(tuple(events), tuple(warnings))

    result = build_plan(
        request.root,
        cwd,
        request.started_at_ns,
        environment,
        operate,
        include_tree=move.source.as_posix() if move.is_package else None,
    )
    return {
        **result.changes,
        "warnings": list(result.warnings),
        "conflicts": [],
        "leftover_patterns": move.leftover_patterns(),
        "engine": {"name": "rope", "version": environment.rope_version},
    }


def _python_sources(shadow: Path) -> dict[str, bytes]:
    return {
        file.relative_to(shadow).as_posix(): file.read_bytes()
        for file in sorted(shadow.rglob("*"))
        if file.is_file() and file.suffix in {".py", ".pyi"}
    }


def move_symbol(request: Request, cwd: Path) -> dict[str, object]:
    from .movesymbol import validate_move_symbol

    environment = resolve_environment(request.root, request.options)
    move = validate_move_symbol(
        request.root,
        request.args["from"],
        request.args["symbol"],
        request.args["to"],
        environment.source_folders,
    )

    def operate(shadow: Path, env: Environment) -> OperationResult:
        from .engine import annotated_arguments, open_project

        originals = _python_sources(shadow)
        move.check_listing(shadow, originals)
        move.check_star_imports(originals)
        events: list[ResourceEvent] = []
        with annotated_arguments(lambda: originals), open_project(shadow, env) as project:
            if not move.destination_exists:
                parent = PurePosixPath(move.destination).parent
                if not (shadow / parent).is_dir():
                    project.create_folder(parent.as_posix())
                events.extend(project.create_file(move.destination))
            rewritten = move.rewrite_imports(originals)
            if rewritten:
                changes = project.changes()
                for path, content in rewritten.items():
                    changes.edit(path, content)
                events.extend(project.apply_changes(changes))
            before_rope = originals | {path: (shadow / path).read_bytes() for path in rewritten}
            offset = move.location.offset(project.read_source(move.source))
            events.extend(
                project.move_global(move.source, offset, move.destination, set(move.types.imports))
            )

            tidied_sources: dict[str, str] = {}
            for path, data in _python_sources(shadow).items():
                original_bytes = originals.get(path)
                if data == original_bytes:
                    continue
                final = project.read_source(path)
                tidied = final
                original = None
                if path in (move.source, move.destination):
                    original = decode_source(original_bytes) if original_bytes is not None else None
                    ordered = (
                        place_after_dependencies(
                            final, move.symbol, move.destination_dependencies, original or ""
                        )
                        if path == move.destination
                        else final
                    )
                    tidied = tidy_module(original, ordered, keep_header=True)
                if path == move.destination:
                    tidied = move.merge_imports(original, tidied)
                    tidied = move.types.add_to(
                        tidied,
                        file_package(path, move.source_folders),
                        path,
                        move.destination_module,
                    )
                tidied = order_future_imports(tidied)
                if tidied != final:
                    tidied_sources[path] = tidied
            if tidied_sources:
                changes = project.changes()
                for path, content in tidied_sources.items():
                    changes.edit(path, content)
                events.extend(project.apply_changes(changes))
        final = _python_sources(shadow)
        warnings = move.check_result(originals, before_rope, final)
        pooled = sorted({move.source, move.destination})
        groups = [
            ([(path, originals[path])], [content])
            for path, content in sorted(final.items())
            if path not in pooled and path in originals and content != originals[path]
        ]
        groups.append(
            (
                [(path, originals[path]) for path in pooled if path in originals],
                [final[path] for path in pooled if path in final],
            )
        )
        return OperationResult(tuple(events), warnings + removed_comments(groups))

    result = build_plan(request.root, cwd, request.started_at_ns, environment, operate)
    return {
        **result.changes,
        "warnings": list(result.warnings),
        "conflicts": [],
        "leftover_patterns": [
            qualified_name(move.source, environment.source_folders, request.args["symbol"])
        ],
        "engine": {"name": "rope", "version": environment.rope_version},
    }

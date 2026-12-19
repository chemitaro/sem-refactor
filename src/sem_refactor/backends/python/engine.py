# pyright: reportMissingTypeStubs=false, reportUnknownArgumentType=false, reportUnknownMemberType=false, reportUnknownParameterType=false, reportUnknownVariableType=false
import ast
import re
from collections.abc import Callable, Generator, Iterator, Mapping
from contextlib import contextmanager
from dataclasses import dataclass
from pathlib import Path, PurePosixPath
from typing import Any
from unittest.mock import patch

from rope.base import pynamesdef, pyobjectsdef, pyscopes
from rope.base.change import (
    Change,
    ChangeContents,
    ChangeSet,
    CreateFile,
    CreateFolder,
    MoveResource,
    RemoveResource,
)
from rope.base.exceptions import ModuleSyntaxError
from rope.base.project import Project
from rope.base.pyobjectsdef import PyModule
from rope.refactor import patchedast
from rope.refactor.importutils import ImportTools
from rope.refactor.importutils.importinfo import FromImport, ImportContext, ImportStatement
from rope.refactor.move import MoveGlobal, MoveModule
from rope.refactor.occurrences import Occurrence
from rope.refactor.rename import Rename

from .environment import Environment
from .protocol import BackendError
from .source import decode_source, try_parse_module
from .symbols import SymbolLocation
from .workspace import OperationResult, ResourceEvent, Warning


def _resource_path(path: str) -> PurePosixPath:
    relative = PurePosixPath(path)
    if relative.is_absolute() or ".." in relative.parts or not relative.name:
        raise ValueError(f"Invalid shadow resource: {path!r}")
    return relative


class _SymbolMove(MoveGlobal):
    type_only: set[str]

    def _get_moving_element_with_imports(self) -> Any:
        # Rope 1.16 seeds the extracted fragment with all source globals. Its
        # unused-import pass always keeps __all__ and everything exported by it.
        # Only suppress that seed, never the exports of either real module.
        original = ImportTools.get_from_import

        def from_import(tools: ImportTools, resource: Any, name: Any) -> FromImport:
            if resource != self.source or not isinstance(name, list):
                return original(tools, resource, name)
            # A guarded import is not available from the source at runtime.
            name = [item for item in name if item not in self.type_only]
            if "__all__" in name:
                fragment = try_parse_module(self._get_moving_element())
                if fragment is not None and not any(
                    isinstance(n, ast.Name) and n.id == "__all__" for n in ast.walk(fragment)
                ):
                    name = [item for item in name if item != "__all__"]
            return original(tools, resource, name)

        with patch.object(ImportTools, "get_from_import", from_import):
            return super()._get_moving_element_with_imports()


@dataclass(frozen=True)
class ShadowChanges:
    _project: Project
    _changes: ChangeSet

    def edit(self, path: str, content: str) -> None:
        resource = self._project.get_file(_resource_path(path).as_posix())
        self._changes.add_change(ChangeContents(resource, content))

    def move(self, path: str, destination: str) -> None:
        resource = self._project.get_resource(_resource_path(path).as_posix())
        self._changes.add_change(
            MoveResource(resource, _resource_path(destination).as_posix(), exact=True)
        )

    def remove(self, path: str) -> None:
        resource = self._project.get_resource(_resource_path(path).as_posix())
        self._changes.add_change(RemoveResource(resource))


@dataclass(frozen=True)
class ProjectSession:
    _project: Project
    _root: Path

    @contextmanager
    def _imports_in_place(self) -> Generator[None]:
        preferences = self._project.prefs
        previous = preferences.pull_imports_to_top
        preferences.pull_imports_to_top = False
        try:
            yield
        finally:
            preferences.pull_imports_to_top = previous

    def read_source(self, path: str) -> str:
        content: str = self._project.get_file(_resource_path(path).as_posix()).read()
        return content

    def create_file(self, path: str) -> tuple[ResourceEvent, ...]:
        relative = _resource_path(path)
        parent = relative.parent.as_posix()
        folder = self._project.get_folder("" if parent == "." else parent)
        changes = ChangeSet(f"Create {path}")
        changes.add_change(CreateFile(folder, relative.name))
        return self.apply_changes(ShadowChanges(self._project, changes))

    def create_folder(self, path: str) -> None:
        relative = _resource_path(path)
        parent = self._project.get_folder(
            "" if relative.parent == PurePosixPath(".") else relative.parent.as_posix()
        )
        changes = ChangeSet(f"Create folder {path}")
        changes.add_change(CreateFolder(parent, relative.name))
        self._project.do(changes)

    def move_module(self, path: str, parent: str) -> tuple[ResourceEvent, ...]:
        resource = self._project.get_resource(_resource_path(path).as_posix())
        destination = self._project.get_folder(_resource_path(parent).as_posix())
        with self._imports_in_place():
            changes = MoveModule(self._project, resource).get_changes(destination)
            return self.apply_changes(ShadowChanges(self._project, changes))

    def move_global(
        self, path: str, offset: int, destination: str, type_only: set[str]
    ) -> tuple[ResourceEvent, ...]:
        resource = self._project.get_file(_resource_path(path).as_posix())
        target = self._project.get_file(_resource_path(destination).as_posix())
        preferences = self._project.prefs.imports
        previous_style = preferences.preferred_import_style
        preferences.preferred_import_style = "from-global"
        try:
            move = _SymbolMove(self._project, resource, offset)
            move.type_only = type_only
            changes = move.get_changes(target)
        finally:
            preferences.preferred_import_style = previous_style
        return self.apply_changes(ShadowChanges(self._project, changes))

    def preserve_package_imports(self, path: str) -> tuple[ResourceEvent, ...]:
        package = _resource_path(path)
        tools = ImportTools(self._project)
        changes = ChangeSet(f"Preserve imports from {path}")
        with self._imports_in_place():
            for resource in sorted(self._project.get_python_files(), key=lambda item: item.path):
                if not PurePosixPath(resource.path).is_relative_to(package):
                    continue
                context = ImportContext(self._project, resource.parent)

                def external_relative(
                    statement: ImportStatement, context: ImportContext = context
                ) -> bool:
                    imported = statement.import_info
                    if not isinstance(imported, FromImport) or not imported.level:
                        return False
                    resolved = imported.get_imported_resource(context)
                    return resolved is not None and (
                        resolved.project != self._project
                        or not PurePosixPath(resolved.path).is_relative_to(package)
                    )

                module = self._project.get_pymodule(resource)
                assert isinstance(module, PyModule)
                content = tools.relatives_to_absolutes(module, import_filter=external_relative)
                if content != module.source_code:
                    changes.add_change(ChangeContents(resource, content))
            return self.apply_changes(ShadowChanges(self._project, changes))

    def changes(self) -> ShadowChanges:
        return ShadowChanges(self._project, ChangeSet("Update shadow files"))

    def rename(self, path: str, location: SymbolLocation, new_name: str) -> OperationResult:
        return self._rename(path, new_name, location)

    def rename_module(self, path: str, new_name: str) -> OperationResult:
        with self._imports_in_place():
            return self._rename(path, new_name, None)

    def _rename(self, path: str, new_name: str, location: SymbolLocation | None) -> OperationResult:
        if location is None:
            resource = self._project.get_resource(_resource_path(path).as_posix())
            offset = None
            sources: dict[str, str] = {}
        else:
            resource = self._project.get_file(_resource_path(path).as_posix())
            source: str = resource.read()
            offset = location.offset(source)
            sources = {path: source}
        warnings: dict[tuple[str, int], Warning] = {}

        def unsure(occurrence: Occurrence) -> bool:
            file: str = occurrence.resource.path
            offset: int = occurrence.offset
            key = (file, offset)
            if key not in warnings:
                if file not in sources:
                    sources[file] = self.read_source(file)
                warnings[key] = {
                    "code": "UNSURE_REFERENCE",
                    "message": "Rope could not confirm this reference and left it unchanged",
                    "path": file,
                    "line": sources[file].count("\n", 0, offset) + 1,
                }
            return False

        rename = Rename(self._project, resource, offset)
        changes = rename.get_changes(new_name, unsure=unsure)
        # Rope also proposes a module move when the selected binding holds a module.
        # Symbol rename changes that binding and its references, keeping the module in place.
        if location is not None:
            changes.changes = [
                change for change in changes.changes if not isinstance(change, MoveResource)
            ]
        events = self.apply_changes(ShadowChanges(self._project, changes))
        return OperationResult(events, tuple(warnings[key] for key in sorted(warnings)))

    def apply_changes(self, changes: ShadowChanges) -> tuple[ResourceEvent, ...]:
        if changes._project is not self._project:  # pyright: ignore[reportPrivateUsage]
            raise ValueError("Changes belong to a different shadow project")
        files = {
            path.relative_to(self._root).as_posix()
            for path in self._root.rglob("*")
            if path.is_file()
        }
        change_set = changes._changes  # pyright: ignore[reportPrivateUsage]
        events = tuple(_resource_events(change_set, files))
        self._project.do(change_set)
        return events


def _affected_files(path: str, *, folder: bool, files: set[str]) -> tuple[str, ...]:
    if folder:
        return tuple(sorted(file for file in files if file.startswith(path + "/")))
    return (path,)


def _resource_events(change: Change, files: set[str]) -> Iterator[ResourceEvent]:
    if isinstance(change, ChangeSet):
        for child in change.changes:
            yield from _resource_events(child, files)
    elif isinstance(change, CreateFile):
        path: str = change.resource.path
        files.add(path)
        yield ResourceEvent("create", path)
    elif isinstance(change, MoveResource):
        source: str = change.resource.path
        destination: str = change.new_resource.path
        for original in _affected_files(source, folder=change.resource.is_folder(), files=files):
            after = destination + original[len(source) :]
            files.remove(original)
            files.add(after)
            yield ResourceEvent("move", original, after)
    elif isinstance(change, RemoveResource):
        for path in _affected_files(
            change.resource.path, folder=change.resource.is_folder(), files=files
        ):
            files.remove(path)
            yield ResourceEvent("remove", path)


@contextmanager
def open_project(shadow: Path, environment: Environment) -> Generator[ProjectSession]:
    try:
        for folder in environment.source_folders:
            (shadow / folder).mkdir(parents=True, exist_ok=True)
        project = _project(shadow, environment)
        try:
            yield ProjectSession(project, shadow)
        finally:
            project.close()
    except ModuleSyntaxError as error:
        details: dict[str, object] = {"path": error.filename}
        if isinstance(error.lineno, int):
            details["line"] = error.lineno
        raise BackendError("UNSUPPORTED_SYNTAX", str(error), details) from error


def _project(shadow: Path, environment: Environment) -> Project:
    return Project(
        str(shadow),
        ropefolder=None,  # pyright: ignore[reportArgumentType] documented by Rope
        python_files=["*.py", "*.pyi"],
        source_folders=["" if path == "." else path for path in environment.source_folders],
        python_path=[str(path) for path in environment.site_packages],
        ignored_resources=[
            "*.pyc",
            "*~",
            ".ropeproject",
            ".git",
            "__pycache__",
            ".venv",
            "venv",
            "node_modules",
        ],
        perform_doa=False,
        save_objectdb=False,
        automatic_soa=False,
        soa_followed_calls=0,
        validate_objectdb=False,
        save_history=False,
    )


def _arguments(walker: Any, node: ast.arguments) -> None:
    # Rope omits positional-only and keyword-only arguments, and consumes
    # variadics as bare names. Pair defaults with the correct AST arguments.
    positional = [*node.posonlyargs, *node.args]
    defaults = [None] * (len(positional) - len(node.defaults)) + node.defaults
    children: list[ast.AST | str] = []
    for arg, default in zip(positional, defaults, strict=True):
        walker._add_args_to_children(children, arg, default)
    if node.vararg:
        children.extend(["*", node.vararg])
    for arg, default in zip(node.kwonlyargs, node.kw_defaults, strict=True):
        walker._add_args_to_children(children, arg, default)
    if node.kwarg:
        children.extend(["**", node.kwarg])
    walker._handle(node, children)


def _position(path: str, content: bytes) -> dict[str, object] | None:
    """Return where Rope's patched walker stops on one file, or None when it does not."""
    source = decode_source(content)
    tree = try_parse_module(source)
    if tree is None:
        return None
    try:
        patchedast.patch_ast(tree, source)
    except patchedast.MismatchedTokenError as error:
        match = re.search(r" at \((\d+), (\d+)\) cannot be matched$", str(error))
        if match is None:
            return None
        return {"path": path, "line": int(match[1]), "column": int(match[2]), "message": str(error)}
    return None


def _unparsable_files(originals: Mapping[str, bytes]) -> list[dict[str, object]]:
    """List every original Python file Rope's patched walker cannot match, in path order.

    A file that fails in any other way (it cannot be decoded, or Rope raises another error)
    has no scan position to report and is skipped.
    """
    failures: list[dict[str, object]] = []
    for path in sorted(originals):
        if not path.endswith((".py", ".pyi")):
            continue
        try:
            failure = _position(path, originals[path])
        except Exception:
            continue
        if failure is not None:
            failures.append(failure)
    return failures


@contextmanager
def annotated_arguments(originals: Callable[[], Mapping[str, bytes]]) -> Generator[None]:
    """Patch Rope's AST walker for one operation in a single-request backend subprocess.

    Rope 1.16 consumes an annotated parameter by its name and then searches for the "=" of
    its default, which can land inside the annotation (for example `Header(alias="X")`).
    When Rope still cannot match a file, every file of `originals()` (the Python sources before
    the operation changed the shadow, read only on this failure) that it cannot match is
    reported.
    """
    walker = getattr(patchedast, "_PatchingASTWalker", None)
    global_visitor = getattr(pyobjectsdef, "_GlobalVisitor", None)
    scope = getattr(pyscopes, "GlobalScope", None)
    calculate = getattr(scope, "_calculate_scope_regions", None)
    methods = ("_arg", "_arguments", "_handle", "_add_args_to_children")
    if (
        walker is None
        or not callable(calculate)
        or not callable(getattr(getattr(patchedast, "_Source", None), "consume_node", None))
        or not hasattr(walker, "AtomicNode")
        or not all(callable(getattr(walker, name, None)) for name in methods)
    ):
        raise BackendError("UNSUPPORTED_ENGINE", "Incompatible Rope AST walker", {})

    original_arg = walker._arg
    original_arguments = walker._arguments

    def visit_arg(self: Any, node: ast.arg) -> None:
        if node.annotation is None:
            original_arg(self, node)
            return
        # AtomicNode uses Rope's UTF-8-aware ASTLinesAdapter. Searching for
        # "=" after just the name can land inside the annotation.
        self._handle(node, [self.AtomicNode])

    def visit_arguments(self: Any, node: ast.arguments) -> None:
        # Keep Rope's original traversal for ordinary parameter lists.
        if not (node.posonlyargs or node.kwonlyargs or node.vararg or node.kwarg):
            original_arguments(self, node)
            return
        args = [*node.posonlyargs, *node.args, node.vararg, *node.kwonlyargs, node.kwarg]
        if any(arg is not None and arg.annotation is not None for arg in args):
            _arguments(self, node)
        else:
            original_arguments(self, node)

    def calculate_regions(module_scope: Any) -> None:
        try:
            calculate(module_scope)
        except patchedast.MismatchedTokenError as error:
            # Only this boundary has both the resource and the scan failure.
            match = re.search(r" at \((\d+), (\d+)\) cannot be matched$", str(error))
            resource = module_scope.pyobject.resource
            if match is None or resource is None:
                raise
            failures = _unparsable_files(originals())
            if failures:
                first = failures[0]
                raise BackendError(
                    "UNSUPPORTED_TARGET",
                    f"Rope cannot parse {len(failures)} file(s)",
                    {
                        "reason": "engine_cannot_parse",
                        "path": first["path"],
                        "line": first["line"],
                        "column": first["column"],
                        "files": failures,
                    },
                ) from error
            raise BackendError(
                "ENGINE_ERROR",
                "Rope could not match a token at the reported scan position",
                {
                    "exception": type(error).__name__,
                    "message": str(error),
                    "path": resource.path,
                    "line": int(match[1]),
                    "column": int(match[2]),
                },
            ) from error

    def visit_type_alias(visitor: Any, node: Any) -> None:
        # Rope 1.16 parses PEP 695 but omits the binding from module scope.
        # Record its location without inferring an eager assignment from the lazy RHS.
        if isinstance(node.name, ast.Name):
            visitor.names[node.name.id] = pynamesdef.AssignedName(
                lineno=node.lineno, module=visitor.get_module()
            )

    with (
        patch.object(global_visitor, "_TypeAlias", visit_type_alias, create=True),
        patch.object(walker, "_arg", visit_arg),
        patch.object(walker, "_arguments", visit_arguments),
        patch.object(scope, "_calculate_scope_regions", calculate_regions),
    ):
        yield

# pyright: reportMissingTypeStubs=false, reportUnknownArgumentType=false, reportUnknownMemberType=false, reportUnknownParameterType=false, reportUnknownVariableType=false
from collections.abc import Generator, Iterator
from contextlib import contextmanager
from dataclasses import dataclass
from pathlib import Path, PurePosixPath

from rope.base.change import Change, ChangeSet, CreateFile, MoveResource, RemoveResource
from rope.base.project import Project

from .environment import Environment
from .workspace import ResourceEvent


@dataclass(frozen=True)
class ProjectSession:
    _project: Project
    _root: Path

    def read_source(self, path: str) -> str:
        content: str = self._project.get_file(path).read()
        return content

    def create_file(self, path: str) -> tuple[ResourceEvent, ...]:
        relative = PurePosixPath(path)
        if relative.is_absolute() or ".." in relative.parts or not relative.name:
            raise ValueError(f"Invalid shadow resource: {path!r}")
        parent = relative.parent.as_posix()
        folder = self._project.get_folder("" if parent == "." else parent)
        changes = ChangeSet(f"Create {path}")
        changes.add_change(CreateFile(folder, relative.name))
        return self._apply(changes)

    def _apply(self, changes: ChangeSet) -> tuple[ResourceEvent, ...]:
        files = {
            path.relative_to(self._root).as_posix()
            for path in self._root.rglob("*")
            if path.is_file()
        }
        events = tuple(_resource_events(changes, files))
        self._project.do(changes)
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
    for folder in environment.source_folders:
        (shadow / folder).mkdir(parents=True, exist_ok=True)
    project = Project(
        str(shadow),
        ropefolder=None,  # pyright: ignore[reportArgumentType] documented by Rope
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
    try:
        yield ProjectSession(project, shadow)
    finally:
        project.close()

import json
import subprocess
import time
from pathlib import Path

import pytest
from test_python_backend import request_for, run_python_backend

from sem_refactor import backend
from sem_refactor.changeplan import (
    ChangePlan,
    Move,
    check_destinations,
    check_sources,
    parse_change_plan,
)


@pytest.fixture
def target(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> Path:
    root = (tmp_path / "target").resolve()
    root.mkdir()
    monkeypatch.setenv("SEM_REFACTOR_STATE_DIR", str(tmp_path / "state"))
    return root


@pytest.mark.parametrize(
    "args",
    [
        {},
        {"from": "a.py"},
        {"from": "a.py", "to": "b.py", "extra": True},
        {"from": "", "to": "b.py"},
        {"from": "a.py", "to": 42},
    ],
)
def test_move_file_requires_exact_nonempty_string_args(
    target: Path, args: dict[str, object]
) -> None:
    reply = run_python_backend(target.parent, request_for(target, "move-file") | {"args": args})
    assert reply.returncode == 1
    assert json.loads(reply.stdout)["error"]["details"] == {"field": "args"}
    assert json.loads(reply.stdout)["error"]["code"] == "INVALID_REQUEST"


def move_request(root: Path, source: str, destination: str, **options: object) -> dict[str, object]:
    return request_for(root, "move-file") | {
        "args": {"from": source, "to": destination},
        "options": options,
        "started_at_ns": time.time_ns(),
    }


def put(root: Path, path: str, content: str = "") -> None:
    file = root / path
    file.parent.mkdir(parents=True, exist_ok=True)
    file.write_text(content, encoding="utf-8")


def move_plan(root: Path, source: str, destination: str, **options: object) -> ChangePlan:
    reply = run_python_backend(root.parent, move_request(root, source, destination, **options))
    assert reply.returncode == 0, (reply.stdout, reply.stderr)
    decoded = backend._decode_response(reply.stdout, "move-file", reply.returncode)  # pyright: ignore[reportPrivateUsage]
    plan = parse_change_plan(decoded["plan"])
    check_sources(root, plan)
    check_destinations(root, plan)
    assert not list(root.parent.glob("shadow-*"))
    return plan


def test_move_file_renames_a_module_and_its_imports(target: Path) -> None:
    put(target, "src/pkg/__init__.py")
    put(target, "src/pkg/a.py", "def f():\n    return 1\n")
    put(target, "src/pkg/consumer.py", "from . import a\nprint(a.f())\n")

    plan = move_plan(target, "src/pkg/a.py", "src/pkg/alpha.py")

    assert plan.moves == (Move("src/pkg/a.py", "src/pkg/alpha.py"),)
    assert [(edit.path, edit.new_content) for edit in plan.edits] == [
        ("src/pkg/consumer.py", "from . import alpha\nprint(alpha.f())\n")
    ]
    assert plan.leftover_patterns == ("pkg.a", "pkg/a")
    assert not plan.creates


@pytest.mark.parametrize("name", ["a", "b"])
def test_move_module_to_new_nested_packages(target: Path, name: str) -> None:
    put(target, "src/pkg/__init__.py")
    put(target, "src/pkg/helper.py", "value = 1\n")
    put(target, "src/pkg/a.py", "from .helper import value\n\ndef f():\n    return value\n")
    callers = {
        "absolute": "import pkg.a\nprint(pkg.a.f())\n",
        "alias": "import pkg.a as x\nprint(x.f())\n",
        "from_package": "from pkg import a\nprint(a.f())\n",
        "from_module": "from pkg.a import f\nprint(f())\n",
        "relative": "from . import a\nprint(a.f())\n",
        "old_sibling/relative": "from ..a import f\nprint(f())\n",
    }
    put(target, "src/pkg/old_sibling/__init__.py")
    for caller, original in callers.items():
        put(target, f"src/pkg/{caller}.py", original)

    destination = f"src/pkg/new_parent/sub/{name}.py"
    plan = move_plan(target, "src/pkg/a.py", destination)

    assert plan.moves == (Move("src/pkg/a.py", destination),)
    assert [(create.path, create.content) for create in plan.creates] == [
        ("src/pkg/new_parent/__init__.py", ""),
        ("src/pkg/new_parent/sub/__init__.py", ""),
    ]
    edits = {edit.path: edit.new_content for edit in plan.edits}
    assert "from pkg.helper import value" in edits["src/pkg/a.py"]
    assert f"import pkg.new_parent.sub.{name}" in edits["src/pkg/absolute.py"]
    assert f"pkg.new_parent.sub.{name}.f()" in edits["src/pkg/absolute.py"]
    assert f"import pkg.new_parent.sub.{name} as x" in edits["src/pkg/alias.py"]
    assert "x.f()" in edits["src/pkg/alias.py"]
    for caller in ("from_module", "old_sibling/relative"):
        assert f"from pkg.new_parent.sub.{name} import f" in edits[f"src/pkg/{caller}.py"]
    assert edits["src/pkg/from_package.py"] == (
        f"from pkg.new_parent.sub import {name}\nprint({name}.f())\n"
    )
    assert edits["src/pkg/relative.py"] == (
        f"import pkg.new_parent.sub.{name}\nprint(pkg.new_parent.sub.{name}.f())\n"
    )
    assert not (target / "src/pkg/new_parent").exists()


def move_error(
    root: Path, source: str, destination: str, *, script: str | None = None, **options: object
) -> tuple[str, dict[str, object]]:
    reply = run_python_backend(
        root.parent, move_request(root, source, destination, **options), script=script
    )
    assert reply.returncode == 1, reply.stdout
    response = json.loads(reply.stdout)
    assert "plan" not in response
    assert not list(root.parent.glob("shadow-*"))
    return response["error"]["code"], response["error"]["details"]


@pytest.mark.parametrize(
    ("source", "destination", "code", "reason", "path"),
    [
        ("src/missing.py", "src/b.py", "INVALID_REQUEST", "source_not_found", "src/missing.py"),
        ("src/pkg/a.py", "src/pkg/a.py", "INVALID_REQUEST", "same_path", None),
        ("src/pkg", "src/pkg/inner", "INVALID_REQUEST", "destination_inside_source", None),
        ("src/pkg/a.py", "src/pkg/b.pyi", "INVALID_REQUEST", "not_a_module_path", None),
        ("src/pkg/a.py", "src/pkg/bad-name/b.py", "INVALID_REQUEST", "not_a_module_path", None),
        ("src/pkg/a.py", "src/pkg/class.py", "INVALID_REQUEST", "not_a_module_path", None),
        (
            "src/pkg/link.py",
            "src/pkg/b.py",
            "UNSUPPORTED_TARGET",
            "not_a_module",
            "src/pkg/link.py",
        ),
        (
            "src/pkg/stub.pyi",
            "src/pkg/b.py",
            "UNSUPPORTED_TARGET",
            "not_a_module",
            "src/pkg/stub.pyi",
        ),
        (
            "src/pkg/data.txt",
            "src/pkg/b.py",
            "UNSUPPORTED_TARGET",
            "not_a_module",
            "src/pkg/data.txt",
        ),
        (
            "src/pkg/__init__.py",
            "src/pkg/b.py",
            "UNSUPPORTED_TARGET",
            "init_module",
            "src/pkg/__init__.py",
        ),
        (
            "src/pkg/a.py",
            "src/pkg/__init__.py",
            "UNSUPPORTED_TARGET",
            "init_module",
            "src/pkg/__init__.py",
        ),
        ("src/ns", "src/pkg/ns", "UNSUPPORTED_TARGET", "namespace_package", "src/ns"),
        ("src", "new_src", "UNSUPPORTED_TARGET", "source_folder", "src"),
        (
            "src/pkg/ignored.py",
            "src/pkg/b.py",
            "UNSUPPORTED_TARGET",
            "not_in_listing",
            "src/pkg/ignored.py",
        ),
        (
            "outside.py",
            "src/pkg/b.py",
            "UNSUPPORTED_TARGET",
            "outside_source_folders",
            "outside.py",
        ),
        (
            "src/pkg/a.py",
            "outside.py",
            "UNSUPPORTED_TARGET",
            "outside_source_folders",
            "outside.py",
        ),
        ("src/pkg/a.py", "src/b.py", "UNSUPPORTED_TARGET", "destination_not_in_package", "src"),
        ("src/pkg", "src/renamed", "DESTINATION_EXISTS", None, "src/renamed"),
        ("src/other/sub", "src/renamed", "UNSUPPORTED_TARGET", "destination_not_in_package", "src"),
        (
            "src/pkg/a.py",
            "src/ns/deeper/b.py",
            "UNSUPPORTED_TARGET",
            "destination_not_in_package",
            "src/ns",
        ),
        (
            "src/pkg/a.py",
            "src/ignored_pkg/b.py",
            "UNSUPPORTED_TARGET",
            "destination_not_in_package",
            "src/ignored_pkg",
        ),
        ("src/ns/a.py", "src/pkg/b.py", "UNSUPPORTED_TARGET", "source_not_in_package", "src/ns"),
    ],
)
def test_move_file_rejects_invalid_paths(
    target: Path, source: str, destination: str, code: str, reason: str | None, path: str | None
) -> None:
    subprocess.run(["git", "init", "-q", str(target)], check=True)
    put(target, ".gitignore", "ignored.py\nsrc/ignored_pkg/__init__.py\n")
    for file in (
        "src/pkg/__init__.py",
        "src/pkg/a.py",
        "src/pkg/stub.pyi",
        "src/pkg/data.txt",
        "src/pkg/ignored.py",
        "src/ns/a.py",
        "src/ignored_pkg/__init__.py",
        "src/other/__init__.py",
        "src/other/sub/__init__.py",
        "outside.py",
    ):
        put(target, file)
    (target / "src/pkg/link.py").symlink_to("a.py")
    if source == "src/pkg" and destination == "src/renamed":
        (target / destination).mkdir()

    actual, details = move_error(target, source, destination, source_roots=["src"])
    assert actual == code
    assert details.get("reason") == reason
    if path is not None:
        assert details["path"] == path
    if reason == "not_a_module_path":
        assert details["field"] == "to"


@pytest.mark.parametrize("source_has_parent_package", [False, True])
def test_move_checks_source_folder_initializer_in_design_scope(
    target: Path, source_has_parent_package: bool
) -> None:
    put(target, "src/__init__.py")
    put(target, "src/pkg/__init__.py")
    put(target, "other/dest/__init__.py")
    source = "src/pkg/a.py" if source_has_parent_package else "src/a.py"
    put(target, source)

    if source_has_parent_package:
        assert move_error(target, source, "other/dest/b.py", source_roots=["src", "other"]) == (
            "UNSUPPORTED_TARGET",
            {"path": "src", "reason": "source_folder_is_package"},
        )
    else:
        plan = move_plan(target, source, "other/dest/b.py", source_roots=["src", "other"])
        assert plan.moves == (Move(source, "other/dest/b.py"),)

    if source_has_parent_package:
        plan = move_plan(target, source, "src/pkg/b.py", source_roots=["src", "other"])
        assert plan.moves == (Move(source, "src/pkg/b.py"),)
    else:
        assert move_error(target, source, "src/pkg/b.py", source_roots=["src", "other"]) == (
            "UNSUPPORTED_TARGET",
            {"path": "src", "reason": "source_folder_is_package"},
        )


@pytest.mark.parametrize("occupant", ["file", "directory", "parent_file", "parent_link"])
def test_move_file_rejects_occupied_destination(target: Path, occupant: str) -> None:
    put(target, "src/pkg/a.py")
    destination = "src/pkg/b.py"
    if occupant == "file":
        put(target, destination)
    elif occupant == "directory":
        (target / destination).mkdir()
    else:
        destination = "src/pkg/item/b.py"
        if occupant == "parent_file":
            put(target, "src/pkg/item")
        else:
            (target / "src/pkg/item").symlink_to("a.py")

    assert move_error(target, "src/pkg/a.py", destination) == (
        "DESTINATION_EXISTS",
        {"path": destination},
    )


def test_move_file_renames_first_when_the_move_intermediate_exists(target: Path) -> None:
    put(target, "src/pkg/__init__.py")
    put(target, "src/pkg/sub/__init__.py")
    put(target, "src/pkg/sub/a.py")
    put(target, "src/pkg/a.py", "value = 1\n")
    put(target, "src/pkg/use.py", "import pkg.a\nprint(pkg.a.value)\n")

    plan = move_plan(target, "src/pkg/a.py", "src/pkg/sub/b.py")
    assert plan.moves == (Move("src/pkg/a.py", "src/pkg/sub/b.py"),)
    assert not plan.creates
    assert [(edit.path, edit.new_content) for edit in plan.edits] == [
        ("src/pkg/use.py", "import pkg.sub.b\nprint(pkg.sub.b.value)\n")
    ]

    put(target, "src/pkg/b.py")
    assert move_error(target, "src/pkg/a.py", "src/pkg/sub/b.py") == (
        "DESTINATION_EXISTS",
        {"path": "src/pkg/sub/a.py", "reason": "intermediate_exists"},
    )


@pytest.mark.parametrize("roots", [None, ["src", "src/pkg"]])
def test_move_file_rename_directly_in_source_folder(target: Path, roots: list[str] | None) -> None:
    folder = "src" if roots is None else "src/pkg"
    source = f"{folder}/a.py"
    destination = f"{folder}/b.py"
    put(target, f"{folder}/client.py", "from a import f\nprint(f())\n")
    put(target, source, "def f():\n    return 1\n")

    plan = move_plan(target, source, destination, **({"source_roots": roots} if roots else {}))
    assert plan.moves == (Move(source, destination),)
    assert plan.leftover_patterns == ("a",)
    assert [(edit.path, edit.new_content) for edit in plan.edits] == [
        (f"{folder}/client.py", "from b import f\nprint(f())\n")
    ]


def test_move_file_case_only_destination_uses_file_identity(
    target: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    from pathlib import PurePosixPath

    from sem_refactor.backends.python import movefile

    put(target, "a.py")
    source = PurePosixPath("a.py")
    destination = PurePosixPath("A.py")
    if not (target / destination).exists():
        (target / destination).hardlink_to(target / source)

    def is_case_insensitive(_root: Path) -> bool:
        return True

    monkeypatch.setattr(movefile, "_is_case_insensitive", is_case_insensitive)

    assert not movefile.destination_exists(target, destination, source)
    (target / destination).unlink()
    put(target, "A.py")
    other_name = PurePosixPath("different.py")
    (target / other_name).hardlink_to(target / destination)
    assert movefile.destination_exists(target, destination, other_name)


def test_rename_package_moves_binary_data_and_updates_imports(target: Path) -> None:
    put(target, "src/pkg/__init__.py")
    put(target, "src/pkg/a.py", "value = 1\n")
    put(target, "src/pkg/sub/__init__.py", "from .x import f\n")
    put(target, "src/pkg/sub/x.py", "from ..a import value\n\ndef f():\n    return value\n")
    put(target, "src/pkg/sub/local.py", "import pkg.sub.x\nprint(pkg.sub.x.f())\n")
    put(target, "src/pkg/sub/py.typed")
    (target / "src/pkg/sub/data.bin").write_bytes(b"\x00\xff")
    put(target, "src/pkg/use.py", "from .sub import x\nprint(x.f())\n")
    put(target, "src/caller.py", "import pkg.sub.x\nprint(pkg.sub.x.f())\n")

    plan = move_plan(target, "src/pkg/sub", "src/pkg/subpkg")

    assert plan.moves == tuple(
        Move(f"src/pkg/sub/{name}", f"src/pkg/subpkg/{name}")
        for name in ("__init__.py", "data.bin", "local.py", "py.typed", "x.py")
    )
    assert plan.leftover_patterns == ("pkg.sub", "pkg/sub")
    assert {"src/pkg/sub/data.bin", "src/pkg/sub/py.typed"} <= plan.base_hashes.keys()
    assert {edit.path: edit.new_content for edit in plan.edits} == {
        "src/caller.py": "import pkg.subpkg.x\nprint(pkg.subpkg.x.f())\n",
        "src/pkg/sub/local.py": "import pkg.subpkg.x\nprint(pkg.subpkg.x.f())\n",
        "src/pkg/use.py": "from .subpkg import x\nprint(x.f())\n",
    }
    assert not plan.warnings


@pytest.mark.parametrize("name", ["sub", "renamed"])
def test_move_package_preserves_relative_import_meaning(target: Path, name: str) -> None:
    put(target, "src/pkg/__init__.py")
    put(target, "src/pkg/a.py", "value = 1\n")
    put(target, "src/pkg/sub/__init__.py", "from .x import f\n")
    put(
        target,
        "src/pkg/sub/x.py",
        "from ..a import value\nfrom .local import offset\n\ndef f():\n    return value + offset\n",
    )
    put(target, "src/pkg/sub/local.py", "offset = 5\n")
    put(target, "src/pkg/sub/absolute.py", "import pkg.sub.x\nprint(pkg.sub.x.f())\n")
    put(target, "src/pkg/use.py", "from .sub import x\nprint(x.f())\n")
    put(target, "src/caller.py", "import pkg.sub.x\nprint(pkg.sub.x.f())\n")
    put(target, "src/other/__init__.py")

    plan = move_plan(target, "src/pkg/sub", f"src/other/{name}")

    assert plan.moves == tuple(
        Move(f"src/pkg/sub/{file}", f"src/other/{name}/{file}")
        for file in ("__init__.py", "absolute.py", "local.py", "x.py")
    )
    edits = {edit.path: edit.new_content for edit in plan.edits}
    assert edits["src/pkg/sub/x.py"] == (
        "from pkg.a import value\nfrom .local import offset\n"
        "\ndef f():\n    return value + offset\n"
    )
    assert "src/pkg/sub/__init__.py" not in edits
    for file in ["src/caller.py", "src/pkg/sub/absolute.py", "src/pkg/use.py"]:
        assert f"other.{name}" in edits[file]
        assert "pkg.sub" not in edits[file]
    assert not plan.creates


@pytest.mark.parametrize("with_git", [False, True])
@pytest.mark.parametrize("directory", [False, True])
def test_package_rejects_listed_symlinks(target: Path, with_git: bool, directory: bool) -> None:
    put(target, "src/pkg/sub/__init__.py")
    put(target, "src/other/file.txt", "content")
    if with_git:
        subprocess.run(["git", "init", "-q", str(target)], check=True)
    linked = "../../other" if directory else "../../other/file.txt"
    link = "src/pkg/sub/link"
    (target / link).symlink_to(linked, target_is_directory=directory)

    assert move_error(target, "src/pkg/sub", "src/pkg/renamed") == (
        "UNSUPPORTED_TARGET",
        {"path": link, "reason": "symlink_in_package"},
    )


@pytest.mark.parametrize("with_git", [False, True])
def test_package_warns_once_about_excluded_files_without_following_links(
    target: Path, with_git: bool
) -> None:
    put(target, "src/pkg/sub/__init__.py")
    put(target, "src/pkg/sub/__pycache__/x.pyc")
    put(target, "src/outside/should_not_be_counted.txt")
    (target / "src/pkg/sub/__pycache__/link").symlink_to(
        "../../../outside", target_is_directory=True
    )
    if with_git:
        subprocess.run(["git", "init", "-q", str(target)], check=True)
        put(target, ".gitignore", "__pycache__/\n*.tmp\n")
        put(target, "src/pkg/sub/cache.tmp")

    plan = move_plan(target, "src/pkg/sub", "src/pkg/renamed")
    assert plan.moves == (Move("src/pkg/sub/__init__.py", "src/pkg/renamed/__init__.py"),)
    assert len(plan.warnings) == 1
    warning = plan.warnings[0]
    assert warning["code"] == "IGNORED_FILES_NOT_MOVED"
    assert warning["path"] == "src/pkg/sub"
    message = warning["message"]
    assert isinstance(message, str)
    assert message.startswith(f"{3 if with_git else 2} file(s) under src/pkg/sub")
    assert "src/pkg/sub/__pycache__/link" in message
    assert "should_not_be_counted.txt" not in message


def test_move_file_reports_syntax_error_in_another_module(target: Path) -> None:
    put(target, "src/pkg/__init__.py")
    put(target, "src/pkg/a.py")
    put(target, "src/pkg/client.py", "import pkg.a\nif:\n")

    code, details = move_error(target, "src/pkg/a.py", "src/pkg/b.py")

    assert code == "UNSUPPORTED_SYNTAX"
    assert details["path"] == "src/pkg/client.py"
    assert details["line"] == 2


def test_move_file_checks_target_python_before_planning(target: Path) -> None:
    put(target, "pyproject.toml", '[project]\nrequires-python = ">=99.1"\n')

    code, details = move_error(target, "missing.py", "b.py")

    assert code == "UNSUPPORTED_ENGINE"
    assert details["target_python"] == "99.1"


@pytest.mark.parametrize("exception", ["RefactoringError", "RuntimeError"])
def test_move_file_reports_engine_failures_without_a_partial_plan(
    target: Path, exception: str
) -> None:
    put(target, "src/pkg/__init__.py")
    put(target, "src/pkg/a.py")
    put(target, "src/pkg/namespace/file.py")
    put(target, "src/other/__init__.py")
    statement = (
        'return original(project, project.get_folder("src/pkg/namespace"))'
        if exception == "RefactoringError"
        else 'raise RuntimeError("unexpected")'
    )
    script = f"""
from sem_refactor.backends.python import engine, protocol
original = engine.MoveModule
def fail(project, resource):
    {statement}
engine.MoveModule = fail
raise SystemExit(protocol.main())
"""

    code, details = move_error(target, "src/pkg/a.py", "src/other/a.py", script=script)

    assert code == "ENGINE_ERROR"
    assert details["exception"] == exception


def test_package_move_reports_race_on_binary_resource(target: Path) -> None:
    put(target, "src/pkg/__init__.py")
    put(target, "src/pkg/sub/__init__.py")
    put(target, "src/other/__init__.py")
    (target / "src/pkg/sub/data.bin").write_bytes(b"\x00\xff")
    script = """
from pathlib import Path
from sem_refactor.backends.python import engine, protocol
original = engine.ProjectSession.move_module
def move_and_mutate(self, path, parent):
    changes = original(self, path, parent)
    Path("target/src/pkg/sub/data.bin").write_bytes(b"changed")
    return changes
engine.ProjectSession.move_module = move_and_mutate
raise SystemExit(protocol.main())
"""

    assert move_error(target, "src/pkg/sub", "src/other/sub", script=script) == (
        "BACKEND_RACE",
        {"paths": ["src/pkg/sub/data.bin"]},
    )

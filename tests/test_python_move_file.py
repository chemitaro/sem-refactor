import ast
import json
import subprocess
import time
from pathlib import Path

import pytest
from rope.base.exceptions import RefactoringError  # pyright: ignore[reportMissingTypeStubs]
from test_preview import invoke
from test_python_backend import request_for, run_python_backend

from sem_refactor import backend
from sem_refactor.backends.python.engine import annotated_arguments, open_project
from sem_refactor.backends.python.environment import Environment
from sem_refactor.backends.python.movefile import ImportChange, check_imports
from sem_refactor.backends.python.protocol import BackendError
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


@pytest.fixture
def import_move_target(target: Path) -> Path:
    put(target, "pkg/__init__.py")
    put(target, "pkg/old/__init__.py")
    put(target, "pkg/new/__init__.py")
    put(target, "pkg/old/rec.py", "X = 1\nZ = 2\n")
    put(target, "pkg/keep.py", "Y = 3\n")
    return target


@pytest.mark.parametrize(
    ("source", "destination", "new_module"),
    [
        pytest.param("pkg/old/rec.py", "pkg/new/rec.py", "pkg.new.rec", id="module-move"),
        pytest.param("pkg/old", "pkg/new/old", "pkg.new.old.rec", id="package-move"),
        pytest.param("pkg/old/rec.py", "pkg/old/renamed.py", "pkg.old.renamed", id="module-rename"),
    ],
)
def test_move_file_rewrites_import_paths_in_place(
    import_move_target: Path, source: str, destination: str, new_module: str
) -> None:
    original = (
        "import sys\n"
        "from os import path\n\n"
        "sys.path.insert(0, path.dirname(__file__))\n"
        "FLAG = 1\n\n"
        "from pkg.old.rec import X  # noqa\n"
        "from pkg.old.rec import (  # keep\n"
        "    Z,\n"
        ")\n"
        "import pkg.old.rec  # noqa: E402\n"
        "from pkg.keep import Y\n\n"
        "print(X, Y, Z, pkg.old.rec)\n"
    )
    put(import_move_target, "env.py", original)

    plan = move_plan(import_move_target, source, destination)

    edits = {edit.path: edit.new_content for edit in plan.edits}
    assert edits["env.py"].encode("utf-8") == original.replace("pkg.old.rec", new_module).encode(
        "utf-8"
    )


def test_move_package_preserves_newline_only_initializers(import_move_target: Path) -> None:
    initializers = ("__init__.py", "inner/__init__.py")
    for path in initializers:
        put(import_move_target, f"pkg/old/{path}", "\n")

    plan = move_plan(import_move_target, "pkg/old", "pkg/new/old")

    edits = {edit.path: edit.new_content for edit in plan.edits}
    for path in initializers:
        original = f"pkg/old/{path}"
        assert Move(original, f"pkg/new/old/{path}") in plan.moves
        assert edits.get(original, "\n") == "\n"


def test_move_module_rebuilds_parent_import_after_path_setup(import_move_target: Path) -> None:
    path_setup = 'sys.path.insert(0, ".")'
    original = f"import sys\n\n{path_setup}\n\nfrom pkg.old import rec  # noqa\n\nprint(rec)\n"
    put(import_move_target, "env2.py", original)

    plan = move_plan(import_move_target, "pkg/old/rec.py", "pkg/new/rec.py")

    edits = {edit.path: edit.new_content for edit in plan.edits}
    rewritten = edits["env2.py"]
    lines = rewritten.splitlines()
    imports = [
        statement
        for statement in ast.parse(rewritten).body
        if isinstance(statement, (ast.Import, ast.ImportFrom))
    ]
    import_line = next(
        statement.lineno
        for statement in imports
        if isinstance(statement, ast.ImportFrom)
        and statement.level == 0
        and statement.module == "pkg.new"
        and any(alias.name == "rec" for alias in statement.names)
    )
    assert lines.index(path_setup) + 1 < import_line
    import_lines = {
        number
        for statement in imports
        for number in range(statement.lineno, (statement.end_lineno or statement.lineno) + 1)
    }
    non_import_lines = [
        line
        for number, line in enumerate(lines, start=1)
        if line.strip() and number not in import_lines
    ]
    assert non_import_lines == [path_setup, "print(rec)"]


@pytest.mark.parametrize("raises", [False, True], ids=["success", "rope-error"])
def test_move_module_restores_import_preference(import_move_target: Path, raises: bool) -> None:
    with open_project(import_move_target, Environment((".",), (), "1.16")) as project:
        prefs = project._project.prefs  # pyright: ignore[reportPrivateUsage]
        assert prefs.pull_imports_to_top is True

        if raises:
            put(import_move_target, "nonpackage/member.py")
            with pytest.raises(RefactoringError, match="Cannot move non-package folder"):
                project.move_module("nonpackage", "pkg/new")
        else:
            project.move_module("pkg/old/rec.py", "pkg/new")
            assert (import_move_target / "pkg/new/rec.py").is_file()

        assert prefs.pull_imports_to_top is True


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
    ("source", "destination", "code", "reason", "path", "message"),
    [
        pytest.param(
            "pkg/ns",
            "pkg/a/ns",
            "UNSUPPORTED_TARGET",
            "namespace_package",
            "pkg/ns",
            "Source directory has no __init__.py (namespace package)",
            id="namespace",
        ),
        pytest.param(
            "pkg/a/x.py",
            "pkg/plain/x.py",
            "UNSUPPORTED_TARGET",
            "destination_not_in_package",
            "pkg/plain",
            "Destination directory has no __init__.py or is the top level of a source folder",
            id="destination-without-initializer",
        ),
        pytest.param(
            "pkg/a",
            "pkg/a/b",
            "INVALID_REQUEST",
            "destination_inside_source",
            None,
            "Cannot move a package into itself",
            id="inside-source",
        ),
        pytest.param(
            "pkg/ns/x.py",
            "pkg/a/y.py",
            "UNSUPPORTED_TARGET",
            "source_not_in_package",
            "pkg/ns",
            "Source parent directory has no __init__.py",
            id="source-parent-without-initializer",
        ),
        pytest.param(
            "pkg/a/x.py",
            "x.py",
            "UNSUPPORTED_TARGET",
            "destination_not_in_package",
            ".",
            "Destination directory has no __init__.py or is the top level of a source folder",
            id="destination-at-source-root",
        ),
    ],
)
def test_move_file_cli_explains_package_layout_refusals(
    target: Path,
    capsys: pytest.CaptureFixture[str],
    source: str,
    destination: str,
    code: str,
    reason: str,
    path: str | None,
    message: str,
) -> None:
    put(target, "pkg/__init__.py")
    put(target, "pkg/a/__init__.py")
    put(target, "pkg/a/x.py", "W = 1\n")
    put(target, "pkg/ns/x.py", "W = 2\n")
    put(target, "pkg/plain/keep.py", "W = 3\n")

    def snapshot() -> dict[Path, bytes | None]:
        return {
            entry.relative_to(target): entry.read_bytes() if entry.is_file() else None
            for entry in target.rglob("*")
        }

    before = snapshot()
    status, envelope = invoke(
        capsys,
        "move-file",
        "--root",
        str(target),
        "--language",
        "python",
        "--from",
        source,
        "--to",
        destination,
    )

    assert status == 3
    assert envelope["ok"] is False
    assert envelope["result"] is None
    error = envelope["error"]
    assert error["code"] == code
    assert error["details"]["reason"] == reason
    if path is None:
        assert "path" not in error["details"]
    else:
        assert error["details"]["path"] == path
    assert snapshot() == before
    assert not list((target.parent / "state" / "plans").glob("*"))
    assert error["message"] == message
    assert error["hint"] == backend.REASON_HINTS["move-file"][reason]


def test_move_package_cli_can_move_into_old_location_in_two_steps(
    target: Path, capsys: pytest.CaptureFixture[str]
) -> None:
    put(target, "pkg/__init__.py")
    put(target, "pkg/a/__init__.py")
    put(target, "pkg/a/x.py", "W = 1\n")
    put(target, "main.py", "from pkg.a.x import W\n")

    for source, destination in [("pkg/a", "pkg/b"), ("pkg/b", "pkg/a/b")]:
        status, preview = invoke(
            capsys,
            "move-file",
            "--root",
            str(target),
            "--language",
            "python",
            "--from",
            source,
            "--to",
            destination,
        )
        assert status == 0, preview
        assert preview["ok"] is True
        plan_id = preview["result"]["plan_id"]
        status, applied = invoke(capsys, "apply", "--root", str(target), "--plan", plan_id)
        assert status == 0, applied
        assert applied["ok"] is True
        assert not (target / source).exists()

    assert (target / "pkg/a/__init__.py").read_bytes() == b""
    assert (target / "pkg/a/b/x.py").read_bytes() == b"W = 1\n"
    assert (target / "main.py").read_bytes() == b"from pkg.a.b.x import W\n"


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


def test_package_move_rejects_changed_nested_relative_import(target: Path) -> None:
    put(target, "src/pkg/__init__.py")
    put(target, "src/pkg/shared.py", "value = 42\n")
    put(target, "src/pkg/sub/__init__.py")
    put(
        target,
        "src/pkg/sub/item.py",
        "def f():\n    from ..shared import value\n    return value\n",
    )
    put(target, "src/other/__init__.py")

    assert move_error(target, "src/pkg/sub", "src/other/sub") == (
        "UNSUPPORTED_TARGET",
        {
            "reason": "relative_import_not_rewritten",
            "path": "src/other/sub/item.py",
            "line": 2,
            "count": 0,
        },
    )


def test_move_rejects_relative_import_masked_by_another_import(
    target: Path, capsys: pytest.CaptureFixture[str]
) -> None:
    put(target, "pkg/__init__.py", "token = object()\n")
    put(target, "pkg/sub/__init__.py", "token = object()\nmarker = object()\n")
    put(
        target,
        "pkg/sub/item.py",
        "from pkg.sub import marker\n"
        "def get(enabled):\n"
        "    if enabled:\n"
        "        from .. import token\n"
        "        return token\n",
    )
    before = _snapshot(target)
    destination = "pkg/sub/deeper/item.py"
    status, response = invoke(
        capsys, "move-file", "--root", str(target), "--from", "pkg/sub/item.py", "--to", destination
    )

    assert status == 3, response
    assert response["result"] is None
    assert response["error"]["code"] == "UNSUPPORTED_TARGET"
    details = response["error"]["details"]
    assert details["reason"] == "relative_import_not_rewritten"
    assert details["path"] == destination
    assert details["line"] == 4
    assert details["count"] == 0
    assert _snapshot(target) == before
    assert not (target / "pkg/sub/deeper").exists()
    assert not list((target.parent / "state" / "plans").glob("*"))


def test_move_rejects_relative_import_masked_by_same_alias_in_another_function(
    target: Path,
) -> None:
    put(target, "pkg/__init__.py")
    put(target, "pkg/sub/__init__.py")
    put(target, "pkg/shared.py", "token = object()\n")
    put(target, "pkg/sub/shared.py", "token = object()\n")
    put(
        target,
        "pkg/sub/item.py",
        "def get():\n"
        "    from ..shared import token as chosen\n"
        "    return chosen\n"
        "def other():\n"
        "    from pkg.sub.shared import token as chosen\n"
        "    return chosen\n",
    )
    destination = "pkg/sub/deeper/item.py"
    assert move_error(target, "pkg/sub/item.py", destination) == (
        "UNSUPPORTED_TARGET",
        {"reason": "relative_import_not_rewritten", "path": destination, "line": 2, "count": 0},
    )


def test_move_preserves_relative_import_after_multiline_rewrite(
    import_move_target: Path, capsys: pytest.CaptureFixture[str]
) -> None:
    root = import_move_target
    put(root, "pkg/old/__init__.py", "marker = object()\n")
    put(root, "pkg/new/__init__.py", "marker = object()\n")
    body = "\ndef get():\n    from ..keep import Y as value\n    return marker, value\n"
    put(root, "pkg/old/rec.py", "from . import (\n    marker,\n)\n" + body)
    before = _snapshot(root)

    status, preview = _preview_rec(root, capsys)

    assert status == 0, preview
    assert _snapshot(root) == before
    status, applied = invoke(
        capsys, "apply", "--root", str(root), "--plan", preview["result"]["plan_id"]
    )
    assert status == 0, applied
    expected = before.copy()
    del expected["pkg/old/rec.py"]
    expected["pkg/new/rec.py"] = ("from pkg.old import marker\n" + body).encode()
    assert _snapshot(root) == expected


@pytest.mark.parametrize(
    ("statement", "reference", "expected", "updated"),
    [
        ("from pkg import a", "a", "from pkg.sub import b as a", "a"),
        ("from pkg import a as x", "x", "from pkg.sub import b as x", "x"),
        ("import pkg.a as a", "a", "import pkg.sub.b as a", "a"),
        ("import pkg.a as x", "x", "import pkg.sub.b as x", "x"),
        ("import pkg.a", "pkg.a", "import pkg.sub.b", "pkg.sub.b"),
    ],
)
def test_module_move_preserves_lazy_import(
    target: Path, statement: str, reference: str, expected: str, updated: str
) -> None:
    put(target, "src/pkg/__init__.py")
    put(target, "src/pkg/a.py", "value = 42\n")
    put(target, "src/pkg/sub/__init__.py")
    put(target, "src/pkg/use.py", f"def f():\n    {statement}\n    return {reference}.value\n")
    plan = move_plan(target, "src/pkg/a.py", "src/pkg/sub/b.py")
    assert plan.edits[0].new_content == f"def f():\n    {expected}\n    return {updated}.value\n"


def test_package_move_preserves_internal_nested_relative_import(target: Path) -> None:
    put(target, "src/pkg/__init__.py")
    put(target, "src/pkg/sub/__init__.py")
    put(target, "src/pkg/sub/inner.py", "value = 42\n")
    put(
        target, "src/pkg/sub/item.py", "def f():\n    from . import inner\n    return inner.value\n"
    )
    put(target, "src/other/__init__.py")

    plan = move_plan(target, "src/pkg/sub", "src/other/renamed")

    assert Move("src/pkg/sub/item.py", "src/other/renamed/item.py") in plan.moves
    assert not plan.edits


def test_import_check_maps_package_references_and_uses_init_as_package() -> None:
    content = b"def load():\n    from .inner import value\n    return value\n"
    change = ImportChange(
        "src/pkg/sub/__init__.py",
        content,
        "src/other/renamed/__init__.py",
        content,
    )
    check_imports([change], (".", "src"), "pkg.sub", "other.renamed")


@pytest.mark.parametrize(
    "rewritten",
    [
        "from pkg.sub.shared import token as chosen",
        "from ...shared import other as chosen",
    ],
)
def test_import_check_rejects_a_rewrite_that_changes_the_relative_target(rewritten: str) -> None:
    change = ImportChange(
        "pkg/sub/item.py",
        b"from ..shared import token as chosen\n",
        "pkg/sub/deeper/item.py",
        (rewritten + "\n").encode(),
    )

    with pytest.raises(BackendError) as error:
        check_imports([change], (".",), "pkg.sub.item", "pkg.sub.deeper.item")

    assert error.value.details["reason"] == "relative_import_not_rewritten"


def test_import_check_keeps_each_relative_import_in_its_branch() -> None:
    source = b"if flag:\n    from .left import token\nelse:\n    from .right import token\n"
    swapped = b"if flag:\n    from .right import token\nelse:\n    from .left import token\n"
    change = ImportChange("pkg/sub/item.py", source, "other/sub/item.py", swapped)

    with pytest.raises(BackendError) as error:
        check_imports([change], (".",), "pkg.sub", "other.sub")

    assert error.value.details == {
        "reason": "relative_import_not_rewritten",
        "path": "other/sub/item.py",
        "line": 2,
        "count": 1,
    }


def test_import_check_rejects_relative_import_that_climbs_past_new_package() -> None:
    content = b"def load():\n    from ...x import y\n    return y\n"
    change = ImportChange("src/pkg/sub/deep/m.py", content, "src/pkg/m.py", content)

    with pytest.raises(BackendError) as error:
        check_imports([change], ("src",), "pkg.sub.deep.m", "pkg.m")

    assert error.value.code == "UNSUPPORTED_TARGET"
    assert error.value.details == {
        "reason": "relative_import_not_rewritten",
        "path": "src/pkg/m.py",
        "line": 2,
        "count": 0,
    }


def test_import_check_keeps_an_already_unresolved_relative_import() -> None:
    content = b"def load():\n    from ...x import y\n    return y\n"
    change = ImportChange("src/pkg/sub/m.py", content, "src/pkg/m.py", content)
    check_imports([change], ("src",), "pkg.sub.m", "pkg.m")


def test_import_check_reports_first_file_and_line_and_counts_other_issues() -> None:
    first = b"def load():\n    from pkg import a\n\nimport pkg.a\n"
    second = b"class C:\n    import pkg.a\n"
    ignored_syntax = b"import pkg.a\nif :\n"
    changes = [
        ImportChange("src/z.pyi", second, "src/z.pyi", second),
        ImportChange("src/b.py", first, "src/b.py", first),
        ImportChange("src/a.py", ignored_syntax, "src/a.py", ignored_syntax),
    ]

    with pytest.raises(BackendError) as error:
        check_imports(changes, ("src",), "pkg.a", "pkg.a.b")

    assert error.value.details == {
        "reason": "import_not_rewritten",
        "path": "src/b.py",
        "line": 2,
        "count": 2,
    }


@pytest.mark.parametrize(
    ("old", "new", "reference"),
    [("pkg.a", "pkg.a.b", "pkg.a.b"), ("pkg.a", "pkg.alpha", "pkg.aardvark")],
)
def test_import_check_accepts_new_name_and_dotted_prefix_boundaries(
    old: str, new: str, reference: str
) -> None:
    content = f"import {reference}\n".encode()
    change = ImportChange("src/client.py", content, "src/client.py", content)
    check_imports([change], ("src",), old, new)


@pytest.mark.parametrize(
    "parameters",
    [
        'x: H("y") = None',
        'x: H(k="y")',
        'x: H(k="y") = None',
        'x: H(k="y") = None, /, y: int = 2, *, z: H(k="z") = 3',
        'x: (H(\n        k="日本語 # ) = (",  # ) =\n    )) = None, *args: H(k=1), '
        'z: H(k="z") = 3, **kw: H(k=2)',
    ],
)
def test_move_argument_regions(parameters: str) -> None:
    from rope.refactor import patchedast  # pyright: ignore[reportMissingTypeStubs]

    source = f"async def outer():\n    async def f({parameters}): pass\n    return f\n"
    tree = ast.parse(source)
    outer = tree.body[0]
    assert isinstance(outer, ast.AsyncFunctionDef)
    inner = outer.body[0]
    assert isinstance(inner, ast.AsyncFunctionDef)
    args = inner.args
    with annotated_arguments(dict):
        patchedast.patch_ast(tree, source, sorted_children=True)  # pyright: ignore[reportUnknownMemberType]
    assert patchedast.write_ast(tree) == source  # pyright: ignore[reportUnknownMemberType]
    for node in [
        *args.posonlyargs,
        *args.args,
        args.vararg,
        *args.kwonlyargs,
        args.kwarg,
        *args.defaults,
        *args.kw_defaults,
        inner.body[0],
        outer.body[1],
    ]:
        if node is not None:
            start, end = getattr(node, "region", (-1, -1))
            assert source[start:end] == ast.get_source_segment(source, node)


def _snapshot(root: Path) -> dict[str, bytes]:
    return {p.relative_to(root).as_posix(): p.read_bytes() for p in root.rglob("*") if p.is_file()}


def _preview_rec(root: Path, capsys: pytest.CaptureFixture[str]):
    return invoke(
        capsys,
        "move-file",
        "--root",
        str(root),
        "--language",
        "python",
        "--from",
        "pkg/old/rec.py",
        "--to",
        "pkg/new/rec.py",
    )


@pytest.mark.parametrize(
    "consumer",
    [
        "from pkg.old.rec import X\n"
        'async def f(authorization: Annotated[str | None, Header(alias="Authorization")] = None):\n'
        "    return X\n",
        """from typing import Annotated
from fastapi import Header
from pkg.old.rec import X

async def outer():
    async def endpoint(
        authorization: Annotated[str | None, Header(alias="Authorization")] = None,
        *,
        other: (Annotated[str, Header(
            alias="日本語 # (=)",  # ) =
        )]) = "x",
    ):
        return X, authorization, other
    return endpoint
""",
    ],
)
def test_move_annotated_consumer(
    import_move_target: Path, capsys: pytest.CaptureFixture[str], consumer: str
) -> None:
    root = import_move_target
    put(root, "app.py", consumer)
    before = _snapshot(root)
    status, preview = _preview_rec(root, capsys)
    assert status == 0, preview
    assert _snapshot(root) == before
    status, applied = invoke(
        capsys, "apply", "--root", str(root), "--plan", preview["result"]["plan_id"]
    )
    assert status == 0, applied
    expected = before.copy()
    expected["pkg/new/rec.py"] = expected.pop("pkg/old/rec.py")
    expected["app.py"] = before["app.py"].replace(b"from pkg.old.rec", b"from pkg.new.rec")
    assert _snapshot(root) == expected


def test_move_reports_unmatched_token_without_plan(
    import_move_target: Path, capsys: pytest.CaptureFixture[str]
) -> None:
    root = import_move_target
    # A separate Rope mismatch in a return annotation, outside the argument fix.
    put(root, "app.py", 'from pkg.old.rec import X\nasync def f(x) -> H(k=":"):\n    return X\n')
    before = _snapshot(root)
    status, response = _preview_rec(root, capsys)
    assert status != 0
    assert response["error"]["code"] == "UNSUPPORTED_TARGET"
    details = response["error"]["details"]
    assert details["reason"] == "engine_cannot_parse"
    assert (details["path"], details["line"], details["column"]) == ("app.py", 3, 12)
    assert [item["path"] for item in details["files"]] == ["app.py"]
    assert response["result"] is None
    assert not list((root.parent / "state").rglob("*.json"))
    assert _snapshot(root) == before


@pytest.mark.parametrize(
    "drift",
    [
        "import importlib.metadata; importlib.metadata.version = lambda name: '1.16.1'",
        "from rope.refactor import patchedast; del patchedast._PatchingASTWalker.AtomicNode",
    ],
)
def test_move_rejects_incompatible_rope(import_move_target: Path, drift: str) -> None:
    root = import_move_target
    before = _snapshot(root)
    reply = run_python_backend(
        root.parent,
        move_request(root, "pkg/old/rec.py", "pkg/new/rec.py"),
        script=(
            f"{drift}\nfrom sem_refactor.backends.python.protocol import main\n"
            "raise SystemExit(main())"
        ),
    )
    response = json.loads(reply.stdout)
    assert response["ok"] is False
    assert response["error"]["code"] == "UNSUPPORTED_ENGINE"
    assert "plan" not in response
    assert _snapshot(root) == before


@pytest.mark.parametrize("interrupt", [False, True])
def test_move_restores_rope_after_analysis(interrupt: bool) -> None:
    from rope.refactor import patchedast  # pyright: ignore[reportMissingTypeStubs]

    source = 'def f(x: H(k="y") = None): pass\n'
    try:
        with annotated_arguments(dict):
            patchedast.get_patched_ast(source)  # pyright: ignore[reportUnknownMemberType]
            if interrupt:
                raise RuntimeError("interrupted")
    except RuntimeError as error:
        assert interrupt and str(error) == "interrupted"
    with pytest.raises(patchedast.MismatchedTokenError):
        patchedast.get_patched_ast(source)  # pyright: ignore[reportUnknownMemberType]


@pytest.mark.parametrize(
    "scope", ["", "class C:\n    ", "async def load():\n    if True:\n        "]
)
def test_dotted_alias_matching_module_name(target: Path, scope: str) -> None:
    put(target, "pkg/__init__.py")
    put(target, "pkg/sub/__init__.py")
    put(target, "pkg/sub/item.py", "value = 1\n")
    source = f"{scope}import pkg.sub.item as item  # keep\n"
    put(target, "caller.py", source)
    plan = move_plan(target, "pkg/sub/item.py", "pkg/renamed.py")
    assert plan.edits[0].new_content == source.replace("pkg.sub.item", "pkg.renamed")

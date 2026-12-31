import json
import os
import shutil
import subprocess
import sys
from pathlib import Path, PurePosixPath
from typing import Any

import pytest
from test_preview import invoke

FIXTURES = Path(__file__).parent / "fixtures" / "python"
SOURCE_FILE = "src/pkg/core.py"


def _fixture(tmp_path: Path, name: str) -> tuple[Path, Path]:
    fixture = FIXTURES / name
    target = tmp_path / "target"
    shutil.copytree(fixture / "src", target / "src")
    shutil.copyfile(fixture / "pyproject.toml", target / "pyproject.toml")
    if (fixture / "venv_template").is_dir():
        shutil.copytree(fixture / "venv_template", target / ".venv")
    ignore = fixture / ".gitignore"
    if ignore.is_file():
        shutil.copyfile(ignore, target / ".gitignore")
    else:
        (target / ".gitignore").write_text(".venv/\n", encoding="utf-8")
    subprocess.run(["git", "init", "-q", str(target)], check=True)
    subprocess.run(["git", "-C", str(target), "add", "--", "."], check=True)
    subprocess.run(
        [
            "git",
            "-C",
            str(target),
            "-c",
            "user.name=Sem Refactor Test",
            "-c",
            "user.email=fixture@example.invalid",
            "commit",
            "-qm",
            "Add fixture",
        ],
        check=True,
    )
    return target, fixture / "expected"


def _files(root: Path) -> dict[str, bytes]:
    return {
        relative.as_posix(): path.read_bytes()
        for path in root.rglob("*")
        if ".git" not in (relative := path.relative_to(root)).parts and path.is_file()
    }


def _assert_applied(target: Path, before: dict[str, bytes], expected: Path) -> None:
    changes = _files(expected)
    assert changes
    assert _files(target) == before | changes
    result = subprocess.run(
        ["git", "-C", str(target), "status", "--porcelain", "--ignored"],
        capture_output=True,
        text=True,
        check=True,
    )
    expected_status = {f" M {path}" for path in changes}
    if (target / ".venv").is_dir():
        expected_status.add("!! .venv/")
    assert set(result.stdout.splitlines()) == expected_status


def test_function_rename_through_cli_and_apply(
    tmp_path: Path, capsys: pytest.CaptureFixture[str]
) -> None:
    target, expected = _fixture(tmp_path, "function")
    before = _files(target)
    status, envelope = invoke(
        capsys,
        "rename-symbol",
        "--root",
        str(target),
        "--language",
        "python",
        "--file",
        SOURCE_FILE,
        "--symbol",
        "compute",
        "--to",
        "calculate",
        "--source-root",
        "src",
        "--python-venv",
        ".venv",
        "--json",
    )
    assert status == 0, envelope
    assert _files(target) == before
    result = envelope["result"]
    assert result["files_changed"] == 2
    assert any(
        warning["code"] == "LEFTOVER_REFERENCE"
        and warning["path"] == "src/pkg/consumer.py"
        and warning["line"] == 9
        and warning["pattern"] == "pkg.core.compute"
        for warning in result["warnings"]
    )
    status, applied = invoke(
        capsys, "apply", "--root", str(target), "--plan", result["plan_id"], "--json"
    )
    assert status == 0 and applied["ok"] is True, applied
    _assert_applied(target, before, expected)


def test_member_rename_through_cli_and_apply(
    tmp_path: Path, capsys: pytest.CaptureFixture[str]
) -> None:
    target, expected = _fixture(tmp_path, "member")
    before = _files(target)
    status, envelope = invoke(
        capsys,
        "rename-symbol",
        "--root",
        str(target),
        "--language",
        "python",
        "--file",
        SOURCE_FILE,
        "--symbol",
        "A.run",
        "--to",
        "execute",
        "--json",
    )
    assert status == 0, envelope
    assert _files(target) == before
    result = envelope["result"]
    assert result["files_changed"] == 1
    assert any(
        warning["code"] == "UNSURE_REFERENCE"
        and warning["path"] == SOURCE_FILE
        and warning["line"] == 21
        for warning in result["warnings"]
    )
    status, applied = invoke(
        capsys, "apply", "--root", str(target), "--plan", result["plan_id"], "--json"
    )
    assert status == 0 and applied["ok"] is True, applied
    _assert_applied(target, before, expected)


def test_target_pth_has_no_effect_on_the_plan(
    tmp_path: Path, capsys: pytest.CaptureFixture[str]
) -> None:
    target, _ = _fixture(tmp_path, "function")

    def preview() -> dict[str, object]:
        status, envelope = invoke(
            capsys,
            "rename-symbol",
            "--root",
            str(target),
            "--language",
            "python",
            "--file",
            SOURCE_FILE,
            "--symbol",
            "compute",
            "--to",
            "calculate",
            "--json",
        )
        assert status == 0, envelope
        plan_id = envelope["result"]["plan_id"]
        stored = json.loads((tmp_path / "state" / "plans" / plan_id / "plan.json").read_bytes())
        assert (
            {edit["path"] for edit in stored["edits"]}
            == set(stored["base_hashes"])
            == {
                SOURCE_FILE,
                "src/pkg/consumer.py",
            }
        )
        for path in stored["base_hashes"]:
            assert not PurePosixPath(path).is_absolute()
        return {
            key: stored[key]
            for key in (
                "edits",
                "moves",
                "creates",
                "deletes",
                "base_hashes",
                "warnings",
                "conflicts",
                "leftover_patterns",
                "engine",
            )
        }

    before = preview()
    pth = target / ".venv/lib/python3.11/site-packages/editable.pth"
    pth.write_text(f"{target}\n{target / 'src'}\n", encoding="utf-8")
    assert preview() == before


def _move_file_through_cli(
    capsys: pytest.CaptureFixture[str],
    target: Path,
    expected: Path,
    source: str,
    destination: str,
    expected_status: set[str],
    *,
    ignored: tuple[str, ...] = (),
) -> list[dict[str, object]]:
    before = _files(target)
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
        "--source-root",
        "src",
        "--python-venv",
        ".venv",
        "--json",
    )
    assert status == 0, envelope
    assert _files(target) == before
    result = envelope["result"]

    status, applied = invoke(
        capsys, "apply", "--root", str(target), "--plan", result["plan_id"], "--json"
    )
    assert status == 0 and applied["ok"] is True, applied
    after = _files(target)
    assert {path: after[path] for path in ignored} == {path: before[path] for path in ignored}
    assert {path: data for path, data in after.items() if path.startswith(".venv/")} == {
        path: data for path, data in before.items() if path.startswith(".venv/")
    }
    assert {
        path: data
        for path, data in after.items()
        if not path.startswith(".venv/") and path not in ignored
    } == _files(expected)
    git = subprocess.run(
        ["git", "-C", str(target), "status", "--porcelain", "--ignored"],
        capture_output=True,
        text=True,
        check=True,
    )
    assert set(git.stdout.splitlines()) == expected_status
    assert not list(target.rglob(".ropeproject"))
    assert not list(target.rglob("__pycache__"))
    return result["warnings"]


def test_module_move_through_cli_and_apply(
    tmp_path: Path, capsys: pytest.CaptureFixture[str]
) -> None:
    target, expected = _fixture(tmp_path, "move_module")
    warnings = _move_file_through_cli(
        capsys,
        target,
        expected,
        "src/pkg/old.py",
        "src/pkg/dest/new.py",
        {
            " M src/pkg/absolute.py",
            " M src/pkg/alias.py",
            " M src/pkg/from_module.py",
            " M src/pkg/from_package.py",
            " M src/pkg/relative.py",
            " D src/pkg/old.py",
            "?? src/pkg/dest/",
            "!! .venv/",
        },
    )

    assert [
        (warning["path"], warning["line"], warning["pattern"], warning["text"])
        for warning in warnings
        if warning["code"] == "LEFTOVER_REFERENCE"
    ] == [
        (
            "src/pkg/dynamic_refs.py",
            6,
            "pkg.old",
            'return importlib.import_module("pkg.old")',
        ),
        ("src/pkg/dynamic_refs.py", 10, "pkg.old", 'return mock.patch("pkg.old.Widget")'),
    ]


def test_package_move_through_cli_and_apply(
    tmp_path: Path, capsys: pytest.CaptureFixture[str]
) -> None:
    target, expected = _fixture(tmp_path, "move_package")
    ignored = "src/pkg/sub/cache.tmp"
    (target / ignored).write_bytes(b"ignored and left in place\x00")

    warnings = _move_file_through_cli(
        capsys,
        target,
        expected,
        "src/pkg/sub",
        "src/destination/renamed",
        {
            " M src/caller.py",
            " M src/pkg/relative.py",
            " D src/pkg/sub/__init__.py",
            " D src/pkg/sub/absolute.py",
            " D src/pkg/sub/data.bin",
            " D src/pkg/sub/py.typed",
            " D src/pkg/sub/values.py",
            " D src/pkg/sub/x.py",
            "?? src/destination/",
            "!! .venv/",
            "!! src/pkg/sub/cache.tmp",
        },
        ignored=(ignored,),
    )

    assert [
        (warning["path"], warning["message"])
        for warning in warnings
        if warning["code"] == "IGNORED_FILES_NOT_MOVED"
    ] == [("src/pkg/sub", f"1 file(s) under src/pkg/sub are not moved (e.g. {ignored})")]


@pytest.mark.parametrize(
    ("case", "symbol", "module"),
    [
        ("class_existing", "Widget", "helpers"),
        ("class_new", "Widget", "widgets"),
        ("function_new", "build", "builders"),
        ("variable_existing", "LIMIT", "helpers"),
        ("variable_new", "LIMIT", "settings"),
    ],
)
def test_move_symbol_through_cli_and_apply(
    tmp_path: Path, capsys: pytest.CaptureFixture[str], case: str, symbol: str, module: str
) -> None:
    target, _ = _fixture(tmp_path, "move_symbol")
    before = _files(target)
    status, envelope = invoke(
        capsys,
        "move-symbol",
        "--root",
        str(target),
        "--language",
        "python",
        "--from",
        "src/pkg/models.py",
        "--symbol",
        symbol,
        "--to",
        f"src/pkg/{module}.py",
        "--source-root",
        "src",
        "--python-venv",
        ".venv",
        "--json",
    )
    assert status == 0 and envelope["ok"], envelope
    assert _files(target) == before
    result = envelope["result"]
    assert [
        (warning["path"], warning["line"], warning["pattern"])
        for warning in result["warnings"]
        if warning["code"] == "LEFTOVER_REFERENCE"
    ] == ([("src/pkg/dynamic_refs.py", 5, "pkg.models.Widget")] if symbol == "Widget" else [])
    assert [
        (warning["path"], warning["message"])
        for warning in result["warnings"]
        if warning["code"] == "IMPORT_REMOVED"
    ] == [("src/pkg/models.py", "Rope removed the unused import of math from src/pkg/models.py")]

    status, applied = invoke(
        capsys, "apply", "--root", str(target), "--plan", result["plan_id"], "--json"
    )
    assert status == 0 and applied["ok"], applied
    after = _files(target)
    venv = {path: data for path, data in before.items() if path.startswith(".venv/")}
    expected_path = FIXTURES / "move_symbol" / f"expected_{case}"
    assert expected_path.is_dir()
    expected = _files(expected_path)
    assert after == expected | venv
    expected_status = {
        f" M {path}" if path in before else f"?? {path}"
        for path, data in expected.items()
        if before.get(path) != data
    }
    assert _git_status(target) == expected_status | {"!! .venv/"}

    _assert_move_symbol_imports(target, symbol, module)
    assert _files(target) == after
    assert _git_status(target) == expected_status | {"!! .venv/"}
    assert not list(target.rglob(".ropeproject"))
    assert not list(target.rglob("__pycache__"))


def _git_status(target: Path) -> set[str]:
    return set(
        subprocess.run(
            ["git", "-C", str(target), "status", "--porcelain", "--ignored"],
            capture_output=True,
            text=True,
            check=True,
        ).stdout.splitlines()
    )


def _assert_move_symbol_imports(target: Path, symbol: str, module: str) -> None:
    script = """
import importlib
import os
import sys

sys.path[:0] = os.environ["PYTHONPATH"].split(os.pathsep)
from pkg import Widget
from pkg.api import Widget as ApiWidget
from pkg.attributes import load as load_attributes
from pkg.named import load as load_named

symbol, module = sys.argv[1:]
moved = getattr(importlib.import_module("pkg." + module), symbol)
named, limit = load_named()
assert ApiWidget is Widget
assert limit == 10
assert all(type(item) is Widget and item.score() == 42 for item in named + load_attributes())
assert all(item.label == "fixture" and item.marked for item in named)
if symbol == "Widget":
    assert moved is Widget
    from pkg.models import build
    assert type(build()) is moved
elif symbol == "build":
    assert type(moved()) is Widget
else:
    assert moved == limit
"""
    paths = [target / "src", target / ".venv/lib/python3.11/site-packages"]
    runtime = subprocess.run(
        [sys.executable, "-I", "-B", "-c", script, symbol, module],
        cwd=target.parent,
        env=os.environ | {"PYTHONPATH": os.pathsep.join(map(str, paths))},
        capture_output=True,
        text=True,
        timeout=10,
    )
    assert runtime.returncode == 0, runtime.stderr


@pytest.mark.parametrize(
    ("case", "symbol", "module"),
    [
        ("first", "first", "moved"),
        ("second", "second", "moved"),
        ("third", "third", "moved"),
        ("notes", "second", "notes"),
    ],
)
def test_move_symbol_formats_python_through_cli_and_apply(
    tmp_path: Path, capsys: pytest.CaptureFixture[str], case: str, symbol: str, module: str
) -> None:
    target, _ = _fixture(tmp_path, "move_symbol_layout")
    before = _files(target)

    status, preview = invoke(
        capsys,
        "move-symbol",
        "--root",
        str(target),
        "--language",
        "python",
        "--from",
        "src/app/util.py",
        "--symbol",
        symbol,
        "--to",
        f"src/app/{module}.py",
        "--source-root",
        "src",
        "--json",
    )

    assert status == 0 and preview["ok"], preview
    assert _files(target) == before
    status, applied = invoke(
        capsys, "apply", "--root", str(target), "--plan", preview["result"]["plan_id"], "--json"
    )
    assert status == 0 and applied["ok"], applied
    expected = _files(FIXTURES / "move_symbol_layout" / f"expected_{case}")
    assert expected
    assert _files(target) == expected | {".gitignore": before[".gitignore"]}

    subprocess.run(
        [sys.executable, "-m", "compileall", "-q", "src"],
        cwd=target,
        env=os.environ | {"PYTHONPYCACHEPREFIX": str(tmp_path / "pycache")},
        capture_output=True,
        text=True,
        check=True,
        timeout=10,
    )
    assert _files(target) == expected | {".gitignore": before[".gitignore"]}


@pytest.mark.parametrize("exports", ["", '__all__ = ["OtherError"]\n'], ids=["plain", "exports"])
def test_move_symbol_to_base_module(
    tmp_path: Path, capsys: pytest.CaptureFixture[str], exports: str
) -> None:
    target = tmp_path / "target"
    pkg = target / "pkg"
    pkg.mkdir(parents=True)
    (pkg / "__init__.py").touch()
    base = "class SemanticError(Exception):\n    pass\n"
    child = "class InternalDataInconsistencyError(SemanticError):\n    pass\n"
    (pkg / "base_exceptions.py").write_text(base)
    other = "class OtherError(SemanticError):\n    pass\n" if exports else ""
    (pkg / "internal_exceptions.py").write_text(
        "from pkg.base_exceptions import SemanticError\n"
        + exports
        + "\n\n"
        + child
        + "\n\n"
        + other
    )
    (pkg / "user.py").write_text(
        "from pkg.internal_exceptions import InternalDataInconsistencyError\n"
        "error = InternalDataInconsistencyError()\n"
    )
    subprocess.run(["git", "init", "-q", str(target)], check=True)
    subprocess.run(["git", "-C", str(target), "add", "."], check=True)
    before = _files(target)
    status, preview = invoke(
        capsys,
        "move-symbol",
        "--root",
        str(target),
        "--language",
        "python",
        "--from",
        "pkg/internal_exceptions.py",
        "--symbol",
        "InternalDataInconsistencyError",
        "--to",
        "pkg/base_exceptions.py",
        "--json",
    )
    assert _files(target) == before
    assert status == 0 and preview["ok"], preview
    status, applied = invoke(
        capsys, "apply", "--root", str(target), "--plan", preview["result"]["plan_id"], "--json"
    )
    assert status == 0 and applied["ok"], applied
    assert (pkg / "base_exceptions.py").read_text() == base + "\n\n" + child
    source = (pkg / "internal_exceptions.py").read_text()
    assert "InternalDataInconsistencyError" not in source
    assert exports in source and other in source
    assert (pkg / "user.py").read_text() == (
        "from pkg.base_exceptions import InternalDataInconsistencyError\n"
        "error = InternalDataInconsistencyError()\n"
    )

    subprocess.run(
        [
            sys.executable,
            "-B",
            "-c",
            "from pkg.user import error; from pkg.base_exceptions import SemanticError; "
            "assert type(error).__bases__ == (SemanticError,); import pkg.internal_exceptions",
        ],
        cwd=target,
        check=True,
    )


def _move_item(target: Path, capsys: pytest.CaptureFixture[str], symbol: str = "Item") -> None:
    subprocess.run(["git", "init", "-q", str(target)], check=True)
    subprocess.run(["git", "-C", str(target), "add", "."], check=True)
    before = _files(target)
    status, preview = invoke(
        capsys,
        "move-symbol",
        "--root",
        str(target),
        "--source-root",
        ".",
        "--from",
        "pkg/a.py",
        "--symbol",
        symbol,
        "--to",
        "pkg/b.py",
        "--json",
    )
    assert _files(target) == before
    assert status == 0 and preview["ok"], preview
    status, applied = invoke(
        capsys, "apply", "--root", str(target), "--plan", preview["result"]["plan_id"], "--json"
    )
    assert status == 0 and applied["ok"], applied


@pytest.mark.parametrize("existing", ["", "from __future__ import (\n    annotations,\n)\n"])
def test_move_symbol_keeps_future_first(
    tmp_path: Path, capsys: pytest.CaptureFixture[str], existing: str
) -> None:
    pkg = tmp_path / "target/pkg"
    pkg.mkdir(parents=True)
    (pkg / "__init__.py").touch()
    header = '# License\n"""Example."""\n'
    future = "from __future__ import annotations\n"
    (pkg / "a.py").write_text(
        header
        + future
        + "from datetime import date\n\nclass Item:\n    key: date\n\nkeep = Item()\n"
    )
    (pkg / "b.py").write_text(header + existing + "import os\n")
    (pkg / "user.py").write_text(header + future + "import pkg.a\nitem = pkg.a.Item()\n")

    _move_item(pkg.parent, capsys)

    for name in ("a", "b", "user"):
        text = (pkg / f"{name}.py").read_text()
        compile(text, name, "exec", dont_inherit=True)
        assert text.startswith(header + "from __future__ import ")
    assert "from datetime import date" in (pkg / "b.py").read_text()


@pytest.mark.parametrize(
    ("guard", "destination"),
    [
        ("TYPE_CHECKING", None),
        ("typing.TYPE_CHECKING", "import os\n"),
        (
            "TYPE_CHECKING",
            "from typing import TYPE_CHECKING\n"
            "if TYPE_CHECKING:\n    from pkg.ids import Key as Id\n",
        ),
    ],
)
def test_move_symbol_keeps_type_only_imports(
    tmp_path: Path, capsys: pytest.CaptureFixture[str], guard: str, destination: str | None
) -> None:
    pkg = tmp_path / "target/pkg"
    pkg.mkdir(parents=True)
    (pkg / "__init__.py").touch()
    (pkg / "ids.py").write_text("class Key: pass\n")
    (pkg / "a.py").write_text(
        "from __future__ import annotations\n"
        + ("import typing\n" if "." in guard else "from typing import TYPE_CHECKING\n")
        + f"if {guard}:\n    from .ids import Key as Id\n\n"
        "class Item:\n    key: Id\n"
    )
    if destination is not None:
        (pkg / "b.py").write_text(destination)
    _move_item(pkg.parent, capsys)
    text = (pkg / "b.py").read_text()
    assert text.startswith("from __future__ import annotations\n")
    assert text.count("    from pkg.ids import Key as Id") == 1
    assert "from pkg.a import" not in text
    subprocess.run(
        [
            sys.executable,
            "-B",
            "-c",
            "import pkg.b, sys; assert pkg.b.Item and 'pkg.ids' not in sys.modules",
        ],
        cwd=pkg.parent,
        check=True,
    )


@pytest.mark.parametrize("runtime", [False, True])
def test_move_function_merges_date_import_without_a_reverse_edge(
    tmp_path: Path, capsys: pytest.CaptureFixture[str], runtime: bool
) -> None:
    pkg = tmp_path / "target/pkg"
    pkg.mkdir(parents=True)
    (pkg / "__init__.py").touch()
    guard = "from typing import TYPE_CHECKING\nif TYPE_CHECKING:\n    "
    dependency = "from datetime import date\n"
    (pkg / "a.py").write_text(
        "from __future__ import annotations\nfrom pkg.b import LIMIT\n"
        + ("" if runtime else guard)
        + dependency
        + "\ndef _date_relation(start: date, end: date) -> bool:\n"
        + ("    assert isinstance(start, date)\n" if runtime else "")
        + "    return start <= end\n\ndef allowed(value): return value < LIMIT\n"
    )
    (pkg / "b.py").write_text((guard + dependency if runtime else "") + "LIMIT = 3\n")

    _move_item(pkg.parent, capsys, "_date_relation")

    text = (pkg / "b.py").read_text()
    assert "from pkg.a import" not in text
    assert text.count(dependency) == 1
    assert ("    " + dependency in text) == (not runtime)
    subprocess.run(
        [
            sys.executable,
            "-B",
            "-c",
            "from pkg.a import allowed; from pkg.b import _date_relation; "
            "from datetime import date; assert allowed(2) and _date_relation(date.min, date.max)",
        ],
        cwd=pkg.parent,
        check=True,
    )


@pytest.mark.parametrize(
    ("source", "base"),
    [
        ("from pkg.b import Warning\nclass Item(Warning): pass\n", "pkg.b.Warning"),
        ("from .b import Warning as Parent\nclass Item(Parent): pass\n", "pkg.b.Warning"),
        ("import pkg.b\nclass Item(pkg.b.Warning): pass\n", "pkg.b.Warning"),
        ("class Item(Warning): pass\n", "Warning"),
    ],
)
def test_move_preserves_parent_shadowing_a_builtin(
    tmp_path: Path, capsys: pytest.CaptureFixture[str], source: str, base: str
) -> None:
    pkg = tmp_path / "target/pkg"
    pkg.mkdir(parents=True)
    (pkg / "__init__.py").touch()
    (pkg / "a.py").write_text(source)
    (pkg / "b.py").write_text("class Warning(Exception): pass\n")
    (pkg / "user.py").write_text("from pkg.a import Item\n")

    _move_item(pkg.parent, capsys)

    subprocess.run(
        [
            sys.executable,
            "-B",
            "-c",
            f"import pkg.b; from pkg.user import Item; assert Item.__bases__ == ({base},)",
        ],
        cwd=pkg.parent,
        check=True,
    )


def test_move_class_after_all_eager_dependencies(
    tmp_path: Path, capsys: pytest.CaptureFixture[str]
) -> None:
    pkg = tmp_path / "target/pkg"
    pkg.mkdir(parents=True)
    (pkg / "__init__.py").touch()
    (pkg / "a.py").write_text(
        "from __future__ import annotations\n"
        "from pkg.b import Input, Output, Base, decorate\n\n"
        "@decorate\nclass Item(Base[Input]):\n"
        "    factory = Input\n"
        "    def make(self, result=Output()): return result\n"
    )
    (pkg / "b.py").write_text(
        "class Base:\n    def __class_getitem__(cls, key): return cls\n\n"
        "def decorate(cls): return cls\n\nclass Input: pass\n\nclass Output: pass\n\n"
        "class Later: pass\n"
    )
    _move_item(pkg.parent, capsys)
    text = (pkg / "b.py").read_text()
    assert text.index("class Output") < text.index("@decorate") < text.index("class Later")
    subprocess.run(
        [
            sys.executable,
            "-B",
            "-c",
            "from pkg.b import Item, Input, Output; "
            "assert Item.factory is Input and isinstance(Item().make(), Output)",
        ],
        cwd=pkg.parent,
        check=True,
    )


def test_move_symbol_keeps_trailing_comments_of_parenthesized_imports(
    tmp_path: Path, capsys: pytest.CaptureFixture[str]
) -> None:
    pkg = tmp_path / "target/pkg"
    pkg.mkdir(parents=True)
    (pkg / "__init__.py").touch()
    (pkg / "a.py").write_text("class Item: pass\nclass Other: pass\n")
    (pkg / "b.py").touch()
    (pkg / "client.py").write_text(
        "from pkg.a import (\n    Item,  # noqa: F401\n    Other,  # noqa: F811\n)\n"
    )

    _move_item(pkg.parent, capsys)

    assert (pkg / "client.py").read_text() == (
        "from pkg.a import (\n    Other,  # noqa: F811\n)\n"
        "from pkg.b import (\n    Item,  # noqa: F401\n)\n"
    )
    subprocess.run(
        [
            sys.executable,
            "-B",
            "-c",
            "import pkg.client; assert pkg.client.Item and pkg.client.Other",
        ],
        cwd=pkg.parent,
        check=True,
    )


def _preview(target: Path, capsys: pytest.CaptureFixture[str], *argv: str) -> dict[str, Any]:
    subprocess.run(["git", "init", "-q", str(target)], check=True)
    subprocess.run(["git", "-C", str(target), "add", "."], check=True)
    status, preview = invoke(capsys, *argv[:1], "--root", str(target), *argv[1:], "--json")
    assert status == 0 and preview["ok"], preview
    return preview


def test_move_symbol_copies_statement_suppression_to_every_split_import(
    tmp_path: Path, capsys: pytest.CaptureFixture[str]
) -> None:
    pkg = tmp_path / "target/pkg"
    pkg.mkdir(parents=True)
    (pkg / "__init__.py").touch()
    (pkg / "a.py").write_text("class Item: pass\nclass Other: pass\nclass Last: pass\n")
    (pkg / "b.py").touch()
    (pkg / "client.py").write_text(
        "def build():\n"
        "    from pkg.a import (  # ruff: ignore[import-outside-top-level]\n"
        "        Item,\n        Other,\n        Last,\n    )\n"
        "    return Item, Other, Last\n"
    )

    preview = _preview(
        pkg.parent,
        capsys,
        "move-symbol",
        "--source-root",
        ".",
        "--from",
        "pkg/a.py",
        "--symbol",
        "Item",
        "--to",
        "pkg/b.py",
    )
    assert preview["result"]["warnings"] == []
    status, applied = invoke(
        capsys, "apply", "--root", str(pkg.parent), "--plan", preview["result"]["plan_id"], "--json"
    )
    assert status == 0 and applied["ok"], applied
    assert (pkg / "client.py").read_text() == (
        "def build():\n"
        "    from pkg.a import (  # ruff: ignore[import-outside-top-level]\n"
        "        Other,\n        Last,\n    )\n"
        "    from pkg.b import (  # ruff: ignore[import-outside-top-level]\n"
        "        Item,\n    )\n"
        "    return Item, Other, Last\n"
    )


def test_move_symbol_warns_about_a_comment_removed_with_an_import(
    tmp_path: Path, capsys: pytest.CaptureFixture[str]
) -> None:
    pkg = tmp_path / "target/pkg"
    pkg.mkdir(parents=True)
    (pkg / "__init__.py").touch()
    (pkg / "a.py").write_text("class Item: pass\n")
    (pkg / "b.py").write_text("from pkg.a import Item  # noqa: F401\n")

    preview = _preview(
        pkg.parent,
        capsys,
        "move-symbol",
        "--source-root",
        ".",
        "--from",
        "pkg/a.py",
        "--symbol",
        "Item",
        "--to",
        "pkg/b.py",
    )
    assert preview["result"]["warnings"] == [
        {
            "code": "COMMENT_REMOVED",
            "message": "A comment in pkg/b.py is missing after the change: # noqa: F401",
            "path": "pkg/b.py",
            "line": 1,
        }
    ]


def test_move_file_warns_when_rope_drops_import_comments(
    tmp_path: Path, capsys: pytest.CaptureFixture[str]
) -> None:
    target = tmp_path / "target"
    for package in ("pkg", "other"):
        (target / package).mkdir(parents=True)
        (target / package / "__init__.py").touch()
    (target / "pkg/old.py").write_text("X = 1\n")
    (target / "pkg/client.py").write_text(
        "from pkg import old  # noqa: F401\nfrom pkg import old as o2  # keep\n"
    )

    preview = _preview(
        target,
        capsys,
        "move-file",
        "--source-root",
        ".",
        "--from",
        "pkg/old.py",
        "--to",
        "other/old.py",
    )
    assert [
        (warning["code"], warning["path"], warning.get("line"))
        for warning in preview["result"]["warnings"]
    ] == [("COMMENT_REMOVED", "pkg/client.py", 1), ("COMMENT_REMOVED", "pkg/client.py", 2)]


def test_move_symbol_from_a_directory_without_init_explains_the_source_root(
    tmp_path: Path, capsys: pytest.CaptureFixture[str]
) -> None:
    target = tmp_path / "target"
    (target / "app/pkg").mkdir(parents=True)
    (target / "app/tests/unit").mkdir(parents=True)
    (target / "app/pkg/__init__.py").touch()
    (target / "app/pkg/dest.py").write_text("def helper():\n    return 1\n")
    (target / "app/tests/unit/test_x.py").write_text(
        "def test_a():\n    assert True\n\n\ndef test_b():\n    assert True\n"
    )
    (target / "app/tests/unit/test_y.py").write_text("from test_x import test_b\n")
    subprocess.run(["git", "init", "-q", str(target)], check=True)
    subprocess.run(["git", "-C", str(target), "add", "."], check=True)
    move = ["--from", "app/tests/unit/test_x.py", "--symbol", "test_b", "--to", "app/pkg/dest.py"]

    status, refused = invoke(
        capsys, "move-symbol", "--root", str(target), "--source-root", "app", *move, "--json"
    )
    assert status != 0
    assert refused["error"]["code"] == "UNSUPPORTED_TARGET"
    details = refused["error"]["details"]
    assert (details["reason"], details["path"], details["import_root"]) == (
        "source_not_in_package",
        "app/tests",
        "app/tests/unit",
    )
    assert "details.import_root with --source-root" in refused["error"]["hint"]

    status, preview = invoke(
        capsys,
        "move-symbol",
        "--root",
        str(target),
        "--source-root",
        "app",
        "--source-root",
        details["import_root"],
        *move,
        "--json",
    )
    assert status == 0 and preview["ok"], preview
    status, applied = invoke(
        capsys, "apply", "--root", str(target), "--plan", preview["result"]["plan_id"], "--json"
    )
    assert status == 0 and applied["ok"], applied
    assert (target / "app/tests/unit/test_y.py").read_text() == "from pkg.dest import test_b\n"
    assert "def test_b" in (target / "app/pkg/dest.py").read_text()

import ast
import time
from pathlib import Path
from typing import cast

import pytest
from test_python_backend import request_for, run_python_backend

from sem_refactor import backend
from sem_refactor.changeplan import check_destinations, check_sources, parse_change_plan
from sem_refactor.errors import SemRefactorError


@pytest.fixture
def target(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> Path:
    monkeypatch.setenv("SEM_REFACTOR_STATE_DIR", str(tmp_path / "state"))
    root = (tmp_path / "target").resolve()
    root.mkdir()
    return root


def move_request(
    root: Path, source: str = "a.py", symbol: str = "value", destination: str = "b.py"
) -> dict[str, object]:
    return request_for(root, "move-symbol") | {
        "args": {"from": source, "symbol": symbol, "to": destination},
        "started_at_ns": time.time_ns(),
    }


def test_move_symbol_to_new_module(target: Path) -> None:
    (target / "a.py").write_text("value = 1\n", encoding="utf-8")

    reply = run_python_backend(target.parent, move_request(target))

    assert reply.returncode == 0, (reply.stdout, reply.stderr)
    decoded = backend._decode_response(reply.stdout, "move-symbol", reply.returncode)  # pyright: ignore[reportPrivateUsage]
    plan = parse_change_plan(decoded["plan"])
    check_sources(target, plan)
    check_destinations(target, plan)
    assert [(edit.path, edit.new_content) for edit in plan.edits] == [("a.py", "")]
    assert [(create.path, create.content) for create in plan.creates] == [("b.py", "value = 1\n")]
    assert plan.leftover_patterns == ("a.value",)
    assert not plan.moves
    assert not plan.deletes
    assert sorted(path.name for path in target.iterdir()) == ["a.py"]
    assert (target / "a.py").read_bytes() == b"value = 1\n"
    assert not list(target.parent.glob("shadow-*"))


@pytest.mark.parametrize(
    "args",
    [
        {"from": "a.py", "to": "b.py"},
        {"from": "a.py", "to": "b.py", "symbol": "value", "extra": True},
        {"from": "a.py", "to": "b.py", "symbol": ""},
        {"from": "a.py", "to": 3, "symbol": "value"},
    ],
)
def test_move_symbol_requires_exact_nonempty_string_args(
    target: Path, args: dict[str, object]
) -> None:
    reply = run_python_backend(target.parent, move_request(target) | {"args": args})
    assert reply.returncode == 1
    with pytest.raises(SemRefactorError) as error:
        backend._decode_response(reply.stdout, "move-symbol", reply.returncode)  # pyright: ignore[reportPrivateUsage]
    assert error.value.code == "INVALID_REQUEST"
    assert error.value.details == {"field": "args"}


def put(root: Path, path: str, content: str = "") -> None:
    file = root / path
    file.parent.mkdir(parents=True, exist_ok=True)
    file.write_text(content, encoding="utf-8")


def move_error(
    root: Path, request: dict[str, object], *, script: str | None = None
) -> SemRefactorError:
    reply = run_python_backend(root.parent, request, script=script)
    assert reply.returncode == 1, (reply.stdout, reply.stderr)
    assert b'"plan"' not in reply.stdout
    with pytest.raises(SemRefactorError) as error:
        backend._decode_response(reply.stdout, "move-symbol", reply.returncode)  # pyright: ignore[reportPrivateUsage]
    assert not list(root.parent.glob("shadow-*"))
    return error.value


@pytest.mark.parametrize(
    ("source", "symbol", "destination", "code", "details"),
    [
        ("a.py", "x.y", "b.py", "INVALID_REQUEST", {"field": "symbol"}),
        ("a.py", "class", "b.py", "INVALID_REQUEST", {"field": "symbol"}),
        ("a.py", " ", "b.py", "INVALID_REQUEST", {"field": "symbol"}),
        ("missing.py", "value", "b.py", "INVALID_REQUEST", {"reason": "source_not_found"}),
        ("a.py", "value", "a.py", "INVALID_REQUEST", {"reason": "same_path"}),
        ("a.py", "value", "b.pyi", "INVALID_REQUEST", {"reason": "not_a_module_path"}),
        ("a.py", "value", "bad-name.py", "INVALID_REQUEST", {"reason": "not_a_module_path"}),
        ("a.py", "value", "class/b.py", "INVALID_REQUEST", {"reason": "not_a_module_path"}),
        ("b.pyi", "value", "b.py", "UNSUPPORTED_TARGET", {"reason": "not_a_module"}),
        ("link.py", "value", "b.py", "UNSUPPORTED_TARGET", {"reason": "not_a_module"}),
        ("folder.py", "value", "b.py", "UNSUPPORTED_TARGET", {"reason": "not_a_module"}),
        ("a.py", "value", "link.py", "UNSUPPORTED_TARGET", {"reason": "not_a_module"}),
        ("a.py", "value", "folder.py", "UNSUPPORTED_TARGET", {"reason": "not_a_module"}),
        ("__init__.py", "value", "b.py", "UNSUPPORTED_TARGET", {"reason": "init_module"}),
        ("a.py", "value", "__init__.py", "UNSUPPORTED_TARGET", {"reason": "init_module"}),
        (
            "a.py",
            "value",
            "none/b.py",
            "UNSUPPORTED_TARGET",
            {"reason": "destination_parent_missing"},
        ),
        ("a.py", "value", "a.py/b.py", "INVALID_REQUEST", {"reason": "not_a_module_path"}),
        (
            "a.py",
            "value",
            "regular/b.py",
            "UNSUPPORTED_TARGET",
            {"reason": "destination_parent_missing"},
        ),
        (
            "a.py",
            "value",
            "trap/b.py",
            "UNSUPPORTED_TARGET",
            {"reason": "destination_parent_missing"},
        ),
    ],
)
def test_move_symbol_path_and_identifier_rules(
    target: Path, source: str, symbol: str, destination: str, code: str, details: dict[str, object]
) -> None:
    for path in ("a.py", "b.pyi", "__init__.py", "trap"):
        put(target, path, "value = 1\n")
    (target / "link.py").symlink_to("a.py")
    (target / "folder.py").mkdir()
    error = move_error(target, move_request(target, source, symbol, destination))
    assert error.code == code
    assert details.items() <= error.details.items()
    if "path" in error.details:
        assert error.details["path"] in {source, destination}


@pytest.mark.parametrize(
    ("content", "code", "details"),
    [
        ("from other import value\n", "UNSUPPORTED_TARGET", {"reason": "import", "line": 1}),
        ("if True:\n    value = 1\n", "UNSUPPORTED_TARGET", {"reason": "not_top_level", "line": 2}),
        (
            "value, keep = 1, 2\n",
            "UNSUPPORTED_TARGET",
            {"reason": "unsupported_assignment", "line": 1},
        ),
        (
            "value = keep = 1\n",
            "UNSUPPORTED_TARGET",
            {"reason": "unsupported_assignment", "line": 1},
        ),
        ("value: int\n", "UNSUPPORTED_TARGET", {"reason": "unsupported_assignment", "line": 1}),
        ("value = 1; keep = 2\n", "UNSUPPORTED_TARGET", {"reason": "shared_line", "line": 1}),
        ("keep = 2; value = 1\n", "UNSUPPORTED_TARGET", {"reason": "shared_line", "line": 1}),
        (
            "value = 1\ndef f():\n    global value\n",
            "UNSUPPORTED_TARGET",
            {"reason": "global_statement", "line": 3},
        ),
        (
            'value = 1\n__all__ = ["value"]\n',
            "UNSUPPORTED_TARGET",
            {"reason": "listed_in_all", "line": 2},
        ),
        (
            'value = 1\n__all__: tuple = ("value",)\n',
            "UNSUPPORTED_TARGET",
            {"reason": "listed_in_all", "line": 2},
        ),
        (
            'value = 1\n__all__ += ["value"]\n',
            "UNSUPPORTED_TARGET",
            {"reason": "listed_in_all", "line": 2},
        ),
        ("def keep(): pass\nother = 1\n", "SYMBOL_NOT_FOUND", {"candidates": ["keep", "other"]}),
        (
            "def value(): pass\nvalue = 1\n",
            "SYMBOL_AMBIGUOUS",
            {"candidates": [{"line": 1}, {"line": 2}]},
        ),
        (
            "if True:\n    value = 1\nvalue = 2\n",
            "SYMBOL_AMBIGUOUS",
            {"candidates": [{"line": 2}, {"line": 3}]},
        ),
    ],
)
def test_move_symbol_checks_source_bindings(
    target: Path, content: str, code: str, details: dict[str, object]
) -> None:
    put(target, "a.py", content)
    error = move_error(target, move_request(target))
    assert error.code == code
    assert details.items() <= error.details.items()
    if code == "UNSUPPORTED_TARGET":
        assert error.details["path"] == "a.py"


SETTINGS = (
    "class Settings:\n"
    "    RESET_TTL_SECONDS = 60\n"
    "    LIMIT: int = 3\n"
    "    def reset(self):\n"
    "        return self.RESET_TTL_SECONDS\n"
    "class Other:\n"
    "    LIMIT = 5\n"
    "value = 1\n"
)


@pytest.mark.parametrize(
    ("symbol", "classes", "line"),
    [
        ("Settings.RESET_TTL_SECONDS", ["Settings"], 2),
        ("RESET_TTL_SECONDS", ["Settings"], 2),
        ("Settings.LIMIT", ["Settings"], 3),
        ("Other.LIMIT", ["Other"], 7),
        ("LIMIT", ["Settings", "Other"], 3),
        ("Settings.reset", ["Settings"], 4),
    ],
)
def test_move_symbol_refuses_class_attributes(
    target: Path, symbol: str, classes: list[str], line: int
) -> None:
    put(target, "a.py", SETTINGS)
    error = move_error(target, move_request(target, symbol=symbol))
    assert error.code == "UNSUPPORTED_TARGET"
    assert error.details == {
        "path": "a.py",
        "reason": "class_attribute_not_supported",
        "symbol": symbol,
        "classes": classes,
        "line": line,
    }
    assert classes[0] in error.message
    assert error.hint == backend.REASON_HINTS["move-symbol"]["class_attribute_not_supported"]


@pytest.mark.parametrize(
    ("symbol", "code"),
    [
        ("Settings.missing", "INVALID_REQUEST"),
        ("value.real", "INVALID_REQUEST"),
        ("Missing.LIMIT", "INVALID_REQUEST"),
        ("Settings.reset.x", "INVALID_REQUEST"),
        ("Settings.class", "INVALID_REQUEST"),
        ("missing", "SYMBOL_NOT_FOUND"),
    ],
)
def test_move_symbol_keeps_other_dotted_and_missing_errors(
    target: Path, symbol: str, code: str
) -> None:
    put(target, "a.py", SETTINGS)
    error = move_error(target, move_request(target, symbol=symbol))
    assert error.code == code
    if code == "INVALID_REQUEST":
        assert error.details == {"field": "symbol"}


@pytest.mark.parametrize(
    ("content", "line"),
    [
        ("def value(): pass\n", 1),
        ("class value: pass\n", 1),
        ("value = 0\n", 1),
        ("from other import value\n", 1),
        ("if True:\n    value = 1\n", 2),
        ("if True:\n    from pkg.a import value\n", 2),
    ],
)
def test_move_symbol_rejects_destination_binding(target: Path, content: str, line: int) -> None:
    put(target, "src/pkg/__init__.py")
    put(target, "src/pkg/a.py", "value = 1\n")
    put(target, "src/pkg/b.py", content)
    error = move_error(target, move_request(target, "src/pkg/a.py", "value", "src/pkg/b.py"))
    assert error.code == "DESTINATION_EXISTS"
    assert error.details == {"path": "src/pkg/b.py", "symbol": "value", "line": line}


@pytest.mark.parametrize(
    "statement",
    ["from pkg.a import value", "from .a import value", "from pkg.a import value as value"],
)
def test_move_symbol_admits_direct_import_from_source(target: Path, statement: str) -> None:
    put(target, "src/pkg/__init__.py")
    put(target, "src/pkg/a.py", "value = 1\n")
    put(target, "src/pkg/b.py", statement + "\n")
    reply = run_python_backend(
        target.parent, move_request(target, "src/pkg/a.py", "value", "src/pkg/b.py")
    )
    assert reply.returncode == 0, (reply.stdout, reply.stderr)


@pytest.mark.parametrize("existing", [True, False])
@pytest.mark.parametrize(
    ("definition", "prefix", "node_type"),
    [
        ("@dec\nclass value:\n    # retained\n    pass\n", "def dec(x): return x\n\n", "ClassDef"),
        ("def value():\n    return 1\n", "", "FunctionDef"),
        ("async def value():\n    return 1\n", "", "AsyncFunctionDef"),
        ("value: int = 1\n", "", "AnnAssign"),
        ("value = 1\n", "", "Assign"),
    ],
)
def test_move_symbol_transfers_supported_definitions(
    target: Path, definition: str, prefix: str, node_type: str, existing: bool
) -> None:
    import ast

    put(target, "src/a.py", prefix + definition)
    if existing:
        put(target, "src/b.py", "keep = 2\n")
    reply = run_python_backend(target.parent, move_request(target, "src/a.py", "value", "src/b.py"))
    assert reply.returncode == 0, (reply.stdout, reply.stderr)
    decoded = backend._decode_response(reply.stdout, "move-symbol", reply.returncode)  # pyright: ignore[reportPrivateUsage]
    plan = parse_change_plan(decoded["plan"])
    check_sources(target, plan)
    check_destinations(target, plan)
    edits = {edit.path: edit.new_content for edit in plan.edits}
    assert definition not in edits["src/a.py"]
    output = edits["src/b.py"] if existing else plan.creates[0].content
    assert definition.rstrip() in output
    assert any(type(node).__name__ == node_type for node in ast.parse(output).body)
    if existing:
        assert "keep = 2" in output
        assert not plan.creates
    else:
        assert [create.path for create in plan.creates] == ["src/b.py"]
    if prefix:
        assert "from a import dec" in output
    assert not list(target.parent.glob("shadow-*"))


@pytest.mark.parametrize(
    "client",
    [
        "from pkg.a import value\nprint(value())\n",
        "import pkg.a\nprint(pkg.a.value())\n",
        "from pkg import a\nprint(a.value())\n",
        "import pkg.a as x\nprint(x.value())\n",
    ],
)
def test_move_symbol_updates_references_and_carries_dependencies(target: Path, client: str) -> None:
    put(target, "src/pkg/__init__.py")
    put(
        target,
        "src/pkg/a.py",
        "from pkg.deps import helper\n\ndef value():\n    return helper\n\nprint(value())\n",
    )
    put(target, "src/pkg/deps.py", "helper = 3\n")
    put(target, "src/pkg/client.py", client)
    reply = run_python_backend(
        target.parent, move_request(target, "src/pkg/a.py", "value", "src/pkg/b.py")
    )
    assert reply.returncode == 0, (reply.stdout, reply.stderr)
    decoded = backend._decode_response(reply.stdout, "move-symbol", reply.returncode)  # pyright: ignore[reportPrivateUsage]
    plan = parse_change_plan(decoded["plan"])
    edits = {edit.path: edit.new_content for edit in plan.edits}
    assert "from pkg.b import value" in edits["src/pkg/a.py"]
    assert edits["src/pkg/client.py"] == "from pkg.b import value\nprint(value())\n"
    assert "from pkg.deps import helper" in plan.creates[0].content
    assert plan.leftover_patterns == ("pkg.a.value",)


@pytest.mark.parametrize(
    ("source", "destination", "files", "roots", "reason", "path", "line"),
    [
        (
            "a.py",
            "src/b.py",
            {"a.py": "value = 1\n", "src/other.py": ""},
            ["src"],
            "outside_source_folders",
            "a.py",
            None,
        ),
        (
            "src/a.py",
            "b.py",
            {"src/a.py": "value = 1\n"},
            ["src"],
            "outside_source_folders",
            "b.py",
            None,
        ),
        (
            "pkg/a.py",
            "b.py",
            {"pkg/a.py": "value = 1\n"},
            None,
            "source_not_in_package",
            "pkg",
            None,
        ),
        (
            "a.py",
            "pkg/b.py",
            {"a.py": "value = 1\n", "pkg/other.py": ""},
            None,
            "destination_not_in_package",
            "pkg",
            None,
        ),
        (
            "a.py",
            "b.py",
            {"a.py": "value = 1\n", "__init__.py": ""},
            None,
            "source_folder_is_package",
            ".",
            None,
        ),
        (
            "a.py",
            "b.py",
            {"a.py": "value = 1\n", "client.py": "from a import *\n"},
            None,
            "star_import",
            "client.py",
            1,
        ),
        (
            "a.py",
            "b.py",
            {"a.py": "value = 1\n", "client.py": "def f():\n    from a import *\n"},
            None,
            "star_import",
            "client.py",
            2,
        ),
    ],
)
def test_move_symbol_checks_shadow_rules(
    target: Path,
    source: str,
    destination: str,
    files: dict[str, str],
    roots: list[str] | None,
    reason: str,
    path: str,
    line: int | None,
) -> None:
    for file, content in files.items():
        put(target, file, content)
    request = move_request(target, source, "value", destination)
    if roots is not None:
        request["options"] = {"source_roots": roots}
    details: dict[str, object] = {"reason": reason, "path": path}
    if line is not None:
        details["line"] = line
    if reason == "source_not_in_package":
        details["import_root"] = path
    error = move_error(target, request)
    assert (error.code, error.details) == ("UNSUPPORTED_TARGET", details)


@pytest.mark.parametrize("ignored", ["a.py", "b.py"])
def test_move_symbol_requires_listed_files(target: Path, ignored: str) -> None:
    import subprocess

    put(target, "a.py", "value = 1\n")
    put(target, "b.py")
    put(target, ".gitignore", ignored + "\n")
    subprocess.run(["git", "init", "-q", str(target)], check=True)
    error = move_error(target, move_request(target))
    assert (error.code, error.details) == (
        "UNSUPPORTED_TARGET",
        {"path": ignored, "reason": "not_in_listing"},
    )


def test_move_symbol_uses_deepest_source_folder_for_leftover_pattern(target: Path) -> None:
    put(target, "src/lib/pkg/__init__.py")
    put(target, "src/lib/pkg/a.py", "value = 1\n")
    request = move_request(target, "src/lib/pkg/a.py", "ｖａｌｕｅ", "src/lib/pkg/b.py")
    request["options"] = {"source_roots": ["src", "src/lib"]}
    reply = run_python_backend(target.parent, request)
    assert reply.returncode == 0, (reply.stdout, reply.stderr)
    decoded = backend._decode_response(reply.stdout, "move-symbol", reply.returncode)  # pyright: ignore[reportPrivateUsage]
    plan = parse_change_plan(decoded["plan"])
    assert plan.leftover_patterns == ("pkg.a.ｖａｌｕｅ",)


@pytest.mark.parametrize("path", ["a.py", "b.py", "client.py"])
def test_move_symbol_reports_syntax_errors(target: Path, path: str) -> None:
    put(target, "a.py", "value = 1\n")
    put(target, path, "from a import value\nif:\n")
    error = move_error(target, move_request(target))
    assert (error.code, error.details) == ("UNSUPPORTED_SYNTAX", {"path": path, "line": 2})


def test_move_symbol_checks_target_version_first(target: Path) -> None:
    put(target, "pyproject.toml", '[project]\nrequires-python = ">=99.1"\n')
    error = move_error(target, move_request(target))
    assert error.code == "UNSUPPORTED_ENGINE"
    assert error.details["target_python"] == "99.1"


@pytest.mark.parametrize("exception", ["RefactoringError", "RuntimeError"])
def test_move_symbol_reports_engine_errors_without_plan(target: Path, exception: str) -> None:
    put(target, "a.py", "value = 1\n")
    body = (
        'return original(self, path, offset, "missing.py", type_only)'
        if exception == "RefactoringError"
        else 'raise RuntimeError("unexpected")'
    )
    script = f"""
from sem_refactor.backends.python import engine, protocol
original = engine.ProjectSession.move_global
def fail(self, path, offset, destination, type_only):
    {body}
engine.ProjectSession.move_global = fail
raise SystemExit(protocol.main())
"""
    error = move_error(target, move_request(target), script=script)
    assert error.code == "ENGINE_ERROR"
    assert error.details["exception"] == exception


def test_move_symbol_reports_source_race_without_plan(target: Path) -> None:
    put(target, "a.py", "value = 1\n")
    script = """
from pathlib import Path
from sem_refactor.backends.python import engine, protocol
original = engine.ProjectSession.move_global
def move_and_mutate(self, path, offset, destination, type_only):
    events = original(self, path, offset, destination, type_only)
    Path("target/a.py").write_text("value = 2\\n", encoding="utf-8")
    return events
engine.ProjectSession.move_global = move_and_mutate
raise SystemExit(protocol.main())
"""
    error = move_error(target, move_request(target), script=script)
    assert (error.code, error.details) == ("BACKEND_RACE", {"paths": ["a.py"]})


@pytest.mark.parametrize(
    ("source", "symbol", "exception"),
    [
        ("ｖａｌｕｅ = 1\n", "value", "RefactoringError"),
        ("def ｖａｌｕｅ():\n    return 1\n", "value", "MismatchedTokenError"),
        ("class Ｖａｌｕｅ:\n    pass\n", "Value", "MismatchedTokenError"),
    ],
)
def test_move_symbol_reports_rope_failure_on_non_nfkc_spelling(
    target: Path, source: str, symbol: str, exception: str
) -> None:
    put(target, "a.py", source)
    put(target, "b.py", "keep = 2\n")

    error = move_error(target, move_request(target, symbol=symbol))

    if exception == "MismatchedTokenError":
        # Rope cannot match the definition's spelling in the file itself.
        assert error.code == "UNSUPPORTED_TARGET"
        assert error.details["reason"] == "engine_cannot_parse"
        assert error.details["path"] == "a.py"
        files = cast(list[dict[str, object]], error.details["files"])
        assert [item["path"] for item in files] == ["a.py"]
        assert all(isinstance(item["line"], int) for item in files)
        assert all(isinstance(item["column"], int) for item in files)
    else:
        assert error.code == "ENGINE_ERROR"
        assert error.details["exception"] == exception
    assert (target / "a.py").read_bytes() == source.encode("utf-8")
    assert (target / "b.py").read_bytes() == b"keep = 2\n"


def test_move_symbol_stops_new_cycle(target: Path) -> None:
    put(target, "src/pkg/__init__.py")
    put(
        target,
        "src/pkg/a.py",
        "dependency = 5\ndef value():\n    return dependency\n\nprint(value())\n",
    )
    error = move_error(target, move_request(target, "src/pkg/a.py", "value", "src/pkg/b.py"))
    assert error.code == "UNSUPPORTED_TARGET"
    assert error.details == {
        "reason": "circular_import",
        "path": "src/pkg/b.py",
        "line": 1,
        "count": 0,
    }


def test_move_symbol_rewrites_nested_imports_and_reexports(target: Path) -> None:
    put(target, "src/pkg/__init__.py", "from .a import value\n")
    put(target, "src/pkg/a.py", "value = 1\n")
    put(target, "src/pkg/api.py", "from pkg.a import value\n__all__ = ['value']\n")
    put(
        target,
        "src/pkg/client.py",
        "def load():\n    from .a import value as result\n    return result\n",
    )

    reply = run_python_backend(
        target.parent, move_request(target, "src/pkg/a.py", "value", "src/pkg/b.py")
    )
    assert reply.returncode == 0, (reply.stdout, reply.stderr)
    decoded = backend._decode_response(reply.stdout, "move-symbol", reply.returncode)  # pyright: ignore[reportPrivateUsage]
    plan = parse_change_plan(decoded["plan"])
    assert {edit.path: edit.new_content for edit in plan.edits} == {
        "src/pkg/__init__.py": "from .b import value\n",
        "src/pkg/a.py": "",
        "src/pkg/api.py": "from pkg.b import value\n__all__ = ['value']\n",
        "src/pkg/client.py": "def load():\n    from .b import value as result\n    return result\n",
    }
    assert [(create.path, create.content) for create in plan.creates] == [
        ("src/pkg/b.py", "value = 1\n")
    ]
    assert not list(target.parent.glob("shadow-*"))


@pytest.mark.parametrize("definition", ["value = 1\n", "class value: pass\n"])
@pytest.mark.parametrize(
    "statement",
    ["from pkg.a import value", "from .a import value", "from pkg.a import value as value"],
)
def test_move_symbol_destination_with_old_name_import_runs(
    target: Path, definition: str, statement: str
) -> None:
    import subprocess
    import sys

    put(target, "src/pkg/__init__.py")
    put(target, "src/pkg/a.py", definition)
    put(target, "src/pkg/b.py", statement + "\n\nobserved = value\n")

    reply = run_python_backend(
        target.parent, move_request(target, "src/pkg/a.py", "value", "src/pkg/b.py")
    )
    assert reply.returncode == 0, (reply.stdout, reply.stderr)
    decoded = backend._decode_response(reply.stdout, "move-symbol", reply.returncode)  # pyright: ignore[reportPrivateUsage]
    plan = parse_change_plan(decoded["plan"])
    edits = {edit.path: edit.new_content for edit in plan.edits}
    assert statement not in edits["src/pkg/b.py"]
    for path, text in edits.items():
        put(target, path, text)
    runtime = subprocess.run(
        [
            sys.executable,
            "-I",
            "-B",
            "-c",
            "import sys\n"
            "sys.path.insert(0, sys.argv[1])\n"
            "from pkg.b import value, observed\n"
            "assert value is observed\n",
            str(target / "src"),
        ],
        cwd=target.parent,
        capture_output=True,
        text=True,
        timeout=10,
    )
    assert runtime.returncode == 0, runtime.stderr


def test_move_symbol_reports_removal_of_unused_source_and_client_imports(target: Path) -> None:
    put(target, "src/pkg/__init__.py")
    put(target, "src/pkg/a.py", "import math\n\nside_effect = 1\n\ndef value():\n    return 2\n")
    put(
        target,
        "src/pkg/client.py",
        "from pkg.a import side_effect\nimport pkg.a\nprint(pkg.a.value())\n",
    )

    reply = run_python_backend(
        target.parent, move_request(target, "src/pkg/a.py", "value", "src/pkg/b.py")
    )
    assert reply.returncode == 0, (reply.stdout, reply.stderr)
    decoded = backend._decode_response(reply.stdout, "move-symbol", reply.returncode)  # pyright: ignore[reportPrivateUsage]
    plan = parse_change_plan(decoded["plan"])
    assert plan.warnings == (
        {
            "code": "IMPORT_REMOVED",
            "message": "Rope removed the unused import of math from src/pkg/a.py",
            "path": "src/pkg/a.py",
        },
        {
            "code": "IMPORT_REMOVED",
            "message": "Rope removed the unused import of side_effect from src/pkg/client.py",
            "path": "src/pkg/client.py",
        },
    )


@pytest.mark.parametrize("exports", ["", "__all__ = []\n"])
def test_move_symbol_keeps_one_way_import(target: Path, exports: str) -> None:
    put(target, "a.py", "from b import Base\n" + exports + "class Keep(Base): pass\nvalue = 2\n")
    put(target, "b.py", "class Base: pass\n")
    reply = run_python_backend(target.parent, move_request(target))
    assert reply.returncode == 0, (reply.stdout, reply.stderr)
    decoded = backend._decode_response(reply.stdout, "move-symbol", reply.returncode)  # pyright: ignore[reportPrivateUsage]
    edits = {edit.path: edit.new_content for edit in parse_change_plan(decoded["plan"]).edits}
    assert "from b import Base" in edits["a.py"]
    assert edits["b.py"] == "value = 2\n\n\nclass Base: pass\n"


@pytest.mark.parametrize(
    ("parent", "extra"),
    [("Warning as Parent", ""), ("Parent", "class Parent: pass\n")],
)
def test_move_symbol_rejects_capture_of_builtin_by_destination(
    target: Path, parent: str, extra: str
) -> None:
    put(target, "a.py", f"from b import {parent}\nclass Child(Parent):\n    original = Warning\n")
    put(target, "b.py", "class Warning(Exception): pass\n" + extra)

    error = move_error(target, move_request(target, symbol="Child"))

    assert error.code == "UNSUPPORTED_TARGET"
    assert error.details["reason"] == "destination_name_collision"
    assert error.details["path"] == "b.py"


@pytest.mark.parametrize("dependency", ["constant", "__all__"])
def test_move_symbol_keeps_real_back_dependency(target: Path, dependency: str) -> None:
    put(
        target,
        "a.py",
        (
            "from b import Base\n"
            "__all__ = ['Keep']\n"
            "constant = 1\n"
            "class Keep(Base): pass\n"
            f"class Child(Base):\n    code = {dependency}\n"
        ),
    )
    put(target, "b.py", "class Base: pass\n")
    error = move_error(target, move_request(target, symbol="Child"))
    assert error.code == "UNSUPPORTED_TARGET"
    assert error.details["reason"] == "circular_import"


@pytest.mark.skipif(not hasattr(ast, "TypeAlias"), reason="requires PEP 695")
@pytest.mark.parametrize("operation", ["move-symbol", "rename-symbol"])
def test_type_alias(target: Path, operation: str) -> None:
    source = "type Items[T] = tuple[T, Later]\n\nclass Later: pass\n"
    (target / "a.py").write_text(source)
    (target / "client.py").write_text("from a import Items\nresult = Items[int]\n")
    request = move_request(target, symbol="Items")
    if operation == "rename-symbol":
        request.update(
            operation=operation, args={"file": "a.py", "symbol": "Items", "new_name": "Pairs"}
        )
    reply = run_python_backend(target.parent, request)
    assert reply.returncode == 0, (reply.stdout, reply.stderr)
    decoded = backend._decode_response(reply.stdout, operation, reply.returncode)  # pyright: ignore[reportPrivateUsage]
    plan = parse_change_plan(decoded["plan"])
    files = {edit.path: edit.new_content for edit in plan.edits}
    files.update({create.path: create.content for create in plan.creates})
    if operation == "rename-symbol":
        assert files["a.py"] == source.replace("Items", "Pairs")
        assert files["client.py"] == "from a import Pairs\nresult = Pairs[int]\n"
    else:
        assert "from a import Later" in files["b.py"]
        assert source.splitlines()[0] in files["b.py"]
        assert "Items" not in files["a.py"]
        assert "from b import Items" in files["client.py"]

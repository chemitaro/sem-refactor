import ast
import json
import tokenize
from io import BytesIO
from pathlib import Path

import pytest
from test_python_backend import run_python_backend
from test_python_move_symbol import move_error, move_request

from sem_refactor.changeplan import ChangePlan, check_destinations, check_sources, parse_change_plan

DOCSTRING = '"""Utilities."""\n'
FIRST = "def first():\n    return 1\n"
SECOND = "def second():\n    return 2\n"
THIRD = "def third():\n    return 3\n"


@pytest.fixture
def target(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> Path:
    monkeypatch.setenv("SEM_REFACTOR_STATE_DIR", str(tmp_path / "state"))
    root = tmp_path / "target"
    root.mkdir()
    return root.resolve()


def _plan(root: Path, symbol: str) -> ChangePlan:
    result = run_python_backend(root.parent, move_request(root, symbol=symbol))
    assert result.returncode == 0, (result.stdout, result.stderr)
    payload = json.loads(result.stdout)
    assert payload["ok"] is True
    plan = parse_change_plan(payload["plan"])
    check_sources(root, plan)
    check_destinations(root, plan)
    return plan


@pytest.mark.parametrize(
    ("symbol", "moved", "remaining"),
    [
        ("first", FIRST, (SECOND, THIRD)),
        ("second", SECOND, (FIRST, THIRD)),
        ("third", THIRD, (FIRST, SECOND)),
    ],
)
def test_move_function_into_a_new_file(
    target: Path, symbol: str, moved: str, remaining: tuple[str, str]
) -> None:
    original = "\n\n".join((DOCSTRING, FIRST, SECOND, THIRD))
    (target / "a.py").write_text(original, encoding="utf-8")

    plan = _plan(target, symbol)

    assert [(edit.path, edit.new_content) for edit in plan.edits] == [
        ("a.py", "\n\n".join((DOCSTRING, *remaining)))
    ]
    assert [(create.path, create.content) for create in plan.creates] == [("b.py", moved)]


def test_move_function_spaces_the_new_import_in_the_source(target: Path) -> None:
    second = "def second():\n    return first()\n"
    original = "\n\n".join((DOCSTRING, FIRST, second, THIRD))
    (target / "a.py").write_text(original, encoding="utf-8")

    plan = _plan(target, "first")

    assert [(edit.path, edit.new_content) for edit in plan.edits] == [
        ("a.py", DOCSTRING + "from b import first\n\n\n" + second + "\n\n" + THIRD)
    ]
    assert [(create.path, create.content) for create in plan.creates] == [("b.py", FIRST)]


@pytest.mark.parametrize(
    ("symbol", "definition", "destination", "expected"),
    [
        ("first", FIRST, "def keep(): pass\n", FIRST + "\n\ndef keep(): pass\n"),
        (
            "Widget",
            "class Widget: pass\n",
            "import os\n\nY = os\n",
            "import os\n\n\nclass Widget: pass\n\n\nY = os\n",
        ),
        ("first", FIRST, '"""Dest."""\n', '"""Dest."""\n\n\n' + FIRST),
        ("B", "B = 2\n", "A = 1\nC = 3\n", "B = 2\nA = 1\nC = 3\n"),
        (
            "first",
            FIRST,
            '"""Dest."""\n\n\ndef keep(): pass\n',
            '"""Dest."""\n\n\n' + FIRST + "\n\ndef keep(): pass\n",
        ),
    ],
    ids=[
        "function",
        "imports-and-assignment",
        "docstring",
        "assignments",
        "docstring-and-function",
    ],
)
def test_move_definition_into_an_existing_file(
    target: Path, symbol: str, definition: str, destination: str, expected: str
) -> None:
    (target / "a.py").write_text(definition, encoding="utf-8")
    (target / "b.py").write_text(destination, encoding="utf-8")

    plan = _plan(target, symbol)

    edits = {edit.path: edit.new_content for edit in plan.edits}
    assert edits == {"a.py": "", "b.py": expected}
    assert not plan.creates
    assert ast.get_docstring(ast.parse(edits["b.py"])) == ast.get_docstring(ast.parse(destination))


@pytest.mark.parametrize(
    ("prefix", "newline"),
    [("", "\r\n"), ("# coding: latin-1\n", "\n")],
    ids=["crlf", "latin1-with-ascii-content"],
)
def test_move_function_preserves_source_newlines_and_encoding_declaration(
    target: Path, prefix: str, newline: str
) -> None:
    expected = (prefix + DOCSTRING + "\n\n" + FIRST).replace("\n", newline)
    original = expected + newline * 2 + SECOND.replace("\n", newline)
    (target / "a.py").write_bytes(original.encode("latin-1"))

    plan = _plan(target, "second")

    assert [(edit.path, edit.new_content.encode("utf-8")) for edit in plan.edits] == [
        ("a.py", expected.encode("latin-1"))
    ]
    assert [(create.path, create.content) for create in plan.creates] == [("b.py", SECOND)]


def test_move_function_preserves_the_error_for_non_utf8_plan_content(target: Path) -> None:
    source = '# coding: latin-1\n"""Café."""\n\n\n' + FIRST + "\n\n" + SECOND
    (target / "a.py").write_bytes(source.encode("latin-1"))

    reply = run_python_backend(target.parent, move_request(target, symbol="second"))

    assert reply.returncode == 1, (reply.stdout, reply.stderr)
    payload = json.loads(reply.stdout)
    assert payload["ok"] is False
    assert "plan" not in payload
    assert payload["error"] == {
        "code": "UNSUPPORTED_TARGET",
        "message": "Plan content must be UTF-8",
        "details": {"path": "a.py"},
    }


def test_move_function_restores_docstring_below_the_shebang_and_encoding(target: Path) -> None:
    preamble = "#!/usr/bin/env python3\n# coding: latin-1\n"
    destination = '"""Dest."""\n'
    (target / "a.py").write_text(FIRST, encoding="utf-8")
    (target / "b.py").write_bytes((preamble + destination).encode("latin-1"))

    plan = _plan(target, "first")

    edits = {edit.path: edit.new_content for edit in plan.edits}
    assert edits["b.py"] == preamble + destination + "\n\n" + FIRST
    encoding, _ = tokenize.detect_encoding(BytesIO(edits["b.py"].encode("utf-8")).readline)
    assert encoding == "iso-8859-1"
    assert ast.get_docstring(ast.parse(edits["b.py"])) == "Dest."


def test_move_subclass_after_last_base_with_decorator_and_comment(target: Path) -> None:
    moved = "# Child documentation\n@decorate\nclass Child(First, Second): pass\n"
    (target / "a.py").write_text("from b import First, Second, decorate\n\n" + moved)
    header = '"""Bases."""\n\n\ndef decorate(cls): return cls\n\n\n'
    bases = "class First: pass\n\n\nclass Second: pass"
    (target / "b.py").write_text(header + bases)

    plan = _plan(target, "Child")

    edits = {edit.path: edit.new_content for edit in plan.edits}
    assert edits["b.py"] == header + bases + "\n\n\n" + moved


@pytest.mark.parametrize("header", ["# License\n", "#!/usr/bin/env python3\n# License\n\n# Base\n"])
def test_move_keeps_destination_preamble_when_reordering_a_child(target: Path, header: str) -> None:
    moved = "# Child documentation\nclass Child(Base): pass\n"
    (target / "a.py").write_text("from b import Base\n\n" + moved)
    original = header + "class Base: pass\n"
    (target / "b.py").write_text(original)

    edits = {edit.path: edit.new_content for edit in _plan(target, "Child").edits}

    assert edits["b.py"] == original + "\n\n" + moved


def test_move_keeps_comments_above_docstring_without_final_newline(target: Path) -> None:
    (target / "a.py").write_text(
        "from __future__ import annotations\nfrom datetime import date\n"
        "class Item:\n    key: date\n"
    )
    header = '# License\n"""Destination."""'
    (target / "b.py").write_text(header)

    edits = {edit.path: edit.new_content for edit in _plan(target, "Item").edits}

    assert edits["b.py"].startswith(
        header + "\nfrom __future__ import annotations\nfrom datetime import date\n"
    )
    compile(edits["b.py"], "b.py", "exec", dont_inherit=True)


@pytest.mark.parametrize(
    "line",
    [
        '"""Destination."""; from __future__ import division',
        "from __future__ import division; enabled = True",
        'from __future__ import division; print("tick")\nprint("tick")',
    ],
)
def test_move_rejects_a_future_rewrite_that_drops_a_statement(target: Path, line: str) -> None:
    (target / "a.py").write_text("from __future__ import annotations\nclass Item: pass\n")
    original = f"# License\n{line}\n"
    (target / "b.py").write_text(original)

    error = move_error(target, move_request(target, symbol="Item"))

    assert error.code == "UNSUPPORTED_TARGET"
    assert error.details == {"path": "b.py", "line": 2, "reason": "import_not_rewritable"}
    assert (target / "b.py").read_text() == original


def test_move_keeps_unchanged_future_line_with_another_statement(target: Path) -> None:
    (target / "a.py").write_text("from __future__ import annotations\nclass Item: pass\n")
    header = "from __future__ import annotations; enabled = True\n"
    (target / "b.py").write_text(header)

    edits = {edit.path: edit.new_content for edit in _plan(target, "Item").edits}

    assert edits["b.py"].startswith(header)


@pytest.mark.parametrize(
    "future",
    [
        "from __future__ import division  # keep\n",
        "from __future__ import (\n    division,  # keep\n)\n",
    ],
)
def test_move_keeps_commented_future_before_inherited_flags(target: Path, future: str) -> None:
    (target / "a.py").write_text("from __future__ import annotations\nclass Item: pass\n")
    header = '# License\n"""Destination."""\n' + future
    (target / "b.py").write_text(header + "import os\n")

    plan = _plan(target, "Item")
    edits = {edit.path: edit.new_content for edit in plan.edits}

    assert edits["b.py"].startswith(header + "from __future__ import annotations\nimport os\n")
    assert not plan.warnings


def test_move_symbol_keeps_decorator_with_quoted_type_dependency(target: Path) -> None:
    (target / "a.py").write_text(
        "from typing import TYPE_CHECKING\n"
        "if TYPE_CHECKING:\n    from ids import Key\n\n"
        "@staticmethod\ndef make(key: 'Key'): return key\n"
    )
    (target / "ids.py").write_text("class Key: pass\n")
    plan = _plan(target, "make")
    text = plan.creates[0].content
    assert "    from ids import Key" in text
    assert "@staticmethod\ndef make" in text
    compile(text, "b.py", "exec", dont_inherit=True)


def test_move_symbol_rejects_type_dependency_collision(target: Path) -> None:
    (target / "a.py").write_text(
        "from typing import TYPE_CHECKING\n"
        "if TYPE_CHECKING:\n    from ids import Key\n\n"
        "class Item:\n    key: 'Key'\n"
    )
    (target / "b.py").write_text("class Key: pass\n")
    result = run_python_backend(target.parent, move_request(target, symbol="Item"))
    payload = json.loads(result.stdout)
    assert not payload["ok"] and "plan" not in payload
    assert payload["error"]["code"] == "UNSUPPORTED_TARGET"
    assert payload["error"]["details"]["reason"] == "type_import_conflict"


@pytest.mark.parametrize(
    ("origin", "definition"),
    [("ids", "from ids import Key\n"), ("b", "class Key: pass\n")],
)
def test_move_reuses_the_same_runtime_type(target: Path, origin: str, definition: str) -> None:
    (target / "a.py").write_text(
        "from typing import TYPE_CHECKING\n"
        f"if TYPE_CHECKING:\n    from {origin} import Key\n\n"
        "class Item:\n    key: Key\n"
    )
    (target / "ids.py").write_text("class Key: pass\n")
    (target / "b.py").write_text(definition)
    edits = {edit.path: edit.new_content for edit in _plan(target, "Item").edits}
    assert edits["b.py"].count(definition) == 1
    assert "TYPE_CHECKING" not in edits["b.py"]
    assert edits["b.py"].startswith("from __future__ import annotations\n")


@pytest.mark.parametrize(
    "moved",
    [
        "def make(default=Factory()): return default\n",
        "make = Factory()\n",
        "class make:\n    factory = Factory\n",
    ],
)
def test_move_places_eager_references_after_known_local_definition(
    target: Path, moved: str
) -> None:
    (target / "a.py").write_text("from b import Factory\n\n" + moved)
    (target / "b.py").write_text("from helpers import *\n\nclass Factory: pass\n")
    (target / "helpers.py").write_text("class Another: pass\n")
    edits = {edit.path: edit.new_content for edit in _plan(target, "make").edits}
    assert edits["b.py"].index("class Factory") < edits["b.py"].index(moved.strip())


def test_move_promotes_only_the_matching_import(target: Path) -> None:
    (target / "a.py").write_text(
        "from datetime import date as Day\n\ndef today(): return Day.today()\n"
    )
    (target / "b.py").write_text(
        "from typing import TYPE_CHECKING\n"
        "if TYPE_CHECKING:\n    from datetime import date as Day, time  # keep\n"
    )
    edits = {edit.path: edit.new_content for edit in _plan(target, "today").edits}
    assert "    from datetime import time  # keep" in edits["b.py"]
    assert edits["b.py"].count("date as Day") == 1


def test_move_rejects_unrelated_guarded_definition(target: Path) -> None:
    (target / "a.py").write_text("from datetime import date\n\ndef today(): return date.today()\n")
    (target / "b.py").write_text(
        "from typing import TYPE_CHECKING\nif TYPE_CHECKING:\n    from another import date\n"
    )
    result = run_python_backend(target.parent, move_request(target, symbol="today"))
    payload = json.loads(result.stdout)
    assert not payload["ok"] and "plan" not in payload
    assert payload["error"]["details"]["reason"] == "destination_name_collision"


def test_move_refuses_to_promote_from_a_guarded_import_with_an_inner_comment(
    target: Path,
) -> None:
    (target / "a.py").write_text(
        "from datetime import date as Day\n\ndef today(): return Day.today()\n"
    )
    (target / "b.py").write_text(
        "from typing import TYPE_CHECKING\n"
        "if TYPE_CHECKING:\n"
        "    from datetime import (  # keep\n        date as Day,\n        time,\n    )\n"
    )
    result = run_python_backend(target.parent, move_request(target, symbol="today"))
    payload = json.loads(result.stdout)
    assert not payload["ok"] and "plan" not in payload
    assert payload["error"]["details"]["reason"] == "import_not_rewritable"

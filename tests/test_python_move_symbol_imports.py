import ast
import io
import sys
import tokenize
from collections.abc import Iterator
from pathlib import Path

import pytest
from test_python_move_symbol import put

from sem_refactor.backends.python.movesymbol import SymbolMove, validate_move_symbol
from sem_refactor.backends.python.protocol import BackendError


def symbol_move(
    tmp_path: Path, destination: str = "src/pkg/b.py", *, existing: bool = True
) -> SymbolMove:
    root = tmp_path / "target"
    put(root, "src/pkg/a.py", "value = 1\n")
    if existing:
        put(root, destination)
    return validate_move_symbol(root, "src/pkg/a.py", "value", destination, ("src",))


def test_rewrite_relative_import_inside_function(tmp_path: Path) -> None:
    move = symbol_move(tmp_path)
    files = {"src/pkg/client.py": b"def load():\n    from .a import value as result\n"}

    assert move.rewrite_imports(files) == {
        "src/pkg/client.py": "def load():\n    from .b import value as result\n"
    }


def test_rewrite_splits_aliases_preserving_other_names_and_indent(tmp_path: Path) -> None:
    move = symbol_move(tmp_path)
    files = {
        "src/pkg/client.py": (
            "label = '日本語'\n"
            "try:\n"
            "    from .a import (keep, value as moved,\n"
            "                    other)  # retain\n"
            "except ImportError:\n"
            "    from pkg.a import value\n"
        ).encode()
    }

    assert move.rewrite_imports(files) == {
        "src/pkg/client.py": (
            "label = '日本語'\n"
            "try:\n"
            "    from .a import keep, other  # retain\n"
            "    from .b import value as moved  # retain\n"
            "except ImportError:\n"
            "    from pkg.b import value\n"
        )
    }


@pytest.mark.parametrize(
    ("path", "content", "expected", "destination"),
    [
        (
            "src/pkg/sub/client.py",
            "from ..a import value\n",
            "from ..b import value\n",
            "src/pkg/b.py",
        ),
        ("src/pkg/__init__.py", "from .a import value\n", "from .b import value\n", "src/pkg/b.py"),
        (
            "src/pkg/__init__.py",
            "from pkg.a import value\n__all__ = ['value']\n",
            "from pkg.b import value\n__all__ = ['value']\n",
            "src/pkg/b.py",
        ),
        (
            "src/pkg/client.py",
            "from .a import value\n",
            "from other.b import value\n",
            "src/other/b.py",
        ),
        (
            "src/pkg/client.py",
            "label = '日本語'; from .a import value\n",
            "label = '日本語'; from .b import value\n",
            "src/pkg/b.py",
        ),
        ("src/pkg/b.py", "from pkg.a import value\nkeep = 1\n", "keep = 1\n", "src/pkg/b.py"),
        ("src/pkg/b.py", "from .a import value  # old\n", "", "src/pkg/b.py"),
        (
            "src/pkg/b.py",
            "from .a import keep, value as value\n",
            "from .a import keep\n",
            "src/pkg/b.py",
        ),
    ],
)
def test_rewrite_import_spellings(
    tmp_path: Path, path: str, content: str, expected: str, destination: str
) -> None:
    move = symbol_move(tmp_path, destination)
    assert move.rewrite_imports({path: content.encode()}) == {path: expected}


@pytest.mark.parametrize(
    ("path", "content", "expected"),
    [
        (
            "src/pkg/client.py",
            "from .a import (\n    keep,  # noqa: F401\n    value,  # noqa: E501\n)\n",
            "from .a import (\n    keep,  # noqa: F401\n)\n"
            "from .b import (\n    value,  # noqa: E501\n)\n",
        ),
        (
            "src/pkg/client.py",
            "from .a import (\n    keep,  # noqa: F401\n    other,  # noqa: F811\n"
            "    value as moved,  # noqa: E501\n    last,\n)\n",
            "from .a import (\n    keep,  # noqa: F401\n    other,  # noqa: F811\n    last,\n)\n"
            "from .b import (\n    value as moved,  # noqa: E501\n)\n",
        ),
        (
            "src/pkg/client.py",
            "from .a import (\n    keep,\n    value,  # noqa: E501\n)\n",
            "from .a import keep\nfrom .b import (\n    value,  # noqa: E501\n)\n",
        ),
        (
            "src/pkg/client.py",
            "from .a import (value,  # retain\n                 keep)\n",
            "from .a import keep\nfrom .b import (\n    value,  # retain\n)\n",
        ),
        (
            "src/pkg/client.py",
            "from .a import (value,  # retain\n                 )\n",
            "from .b import (\n    value,  # retain\n)\n",
        ),
        (
            "src/pkg/client.py",
            "from .a import (  # isort: skip\n    keep,  # noqa: F401\n    value,\n"
            ")  # noqa: I001\n",
            "from .a import (  # isort: skip\n    keep,  # noqa: F401\n)  # noqa: I001\n"
            "from .b import (  # isort: skip\n    value,\n)  # noqa: I001\n",
        ),
        (
            "src/pkg/client.py",
            "from .a import (  # isort: skip\n    value,  # noqa: E501\n)  # noqa: I001\n",
            "from .b import (  # isort: skip\n    value,  # noqa: E501\n)  # noqa: I001\n",
        ),
        (
            "src/pkg/client.py",
            "if True:\n    from .a import (\n        keep,  # noqa: F401\n"
            "        value,  # noqa: E501\n    )\n",
            "if True:\n    from .a import (\n        keep,  # noqa: F401\n    )\n"
            "    from .b import (\n        value,  # noqa: E501\n    )\n",
        ),
        (
            "src/pkg/client.py",
            "from .a import (  # retain\n    value,\n); run()\n",
            "from .b import (  # retain\n    value,\n); run()\n",
        ),
        (
            "src/pkg/client.py",
            "from .a import \\\n    (  # isort: skip\n        value,  # moved\n"
            "        keep,  # retained\n    )\n",
            "from .a import (  # isort: skip\n    keep,  # retained\n)\n"
            "from .b import (  # isort: skip\n    value,  # moved\n)\n",
        ),
        (
            "src/pkg/b.py",
            "from .a import (\n    keep,  # noqa: F401\n    value,  # noqa: E501\n)\n",
            "from .a import (\n    keep,  # noqa: F401\n)\n",
        ),
    ],
)
def test_rewrite_keeps_each_name_trailing_comment(
    tmp_path: Path, path: str, content: str, expected: str
) -> None:
    move = symbol_move(tmp_path)
    assert move.rewrite_imports({path: content.encode()}) == {path: expected}


@pytest.mark.parametrize(
    ("content", "expected"),
    [
        (
            "def build():\n"
            "    from .a import (  # ruff: ignore[import-outside-top-level]\n"
            "        keep,\n        value,\n        other,\n    )\n",
            "def build():\n"
            "    from .a import (  # ruff: ignore[import-outside-top-level]\n"
            "        keep,\n        other,\n    )\n"
            "    from .b import (  # ruff: ignore[import-outside-top-level]\n"
            "        value,\n    )\n",
        ),
        (
            "from .a import keep, value  # noqa: F401\n",
            "from .a import keep  # noqa: F401\nfrom .b import value  # noqa: F401\n",
        ),
        (
            "from .a import value, keep  # type: ignore[attr-defined]\n",
            "from .a import keep  # type: ignore[attr-defined]\n"
            "from .b import value  # type: ignore[attr-defined]\n",
        ),
        (
            "from .a import (  # pyright: ignore[reportMissingImports]\n"
            "    keep,  # noqa: F401\n    value,\n)\n",
            "from .a import (  # pyright: ignore[reportMissingImports]\n"
            "    keep,  # noqa: F401\n)\n"
            "from .b import (  # pyright: ignore[reportMissingImports]\n    value,\n)\n",
        ),
        (
            "from .a import (\n    keep,\n    value,\n)  # noqa: I001\n",
            "from .a import keep  # noqa: I001\nfrom .b import value  # noqa: I001\n",
        ),
    ],
)
def test_rewrite_copies_statement_comments_to_every_split_statement(
    tmp_path: Path, content: str, expected: str
) -> None:
    move = symbol_move(tmp_path)
    path = "src/pkg/client.py"
    assert move.rewrite_imports({path: content.encode()}) == {path: expected}


@pytest.mark.parametrize(
    ("path", "content"),
    [
        ("src/pkg/client.py", "label = 1; from .a import value, keep\n"),
        ("src/pkg/client.py", "from .a import value, keep; label = 1\n"),
        ("src/pkg/client.py", "from .a import (\n    # own line\n    value,\n    keep,\n)\n"),
        ("src/pkg/client.py", "from .a import (\n    value, keep,  # shared\n)\n"),
        ("src/pkg/client.py", "from .a import (\n    value,\n    keep,\n    # trailing\n)\n"),
        ("src/pkg/client.py", "from .a import (value  # retain\n    as moved, keep)\n"),
        ("src/pkg/b.py", "from .a import value; keep = 1\n"),
        ("src/pkg/b.py", "keep = 1; from .a import value, other\n"),
    ],
)
def test_rewrite_rejects_an_import_it_cannot_split_safely(
    tmp_path: Path, path: str, content: str
) -> None:
    move = symbol_move(tmp_path)
    with pytest.raises(BackendError) as error:
        move.rewrite_imports({path: content.encode()})
    assert error.value.code == "UNSUPPORTED_TARGET"
    assert error.value.details == {"path": path, "reason": "import_not_rewritable", "line": 1}


SOURCE = "src/pkg/a.py"
DESTINATION = "src/pkg/b.py"
ORIGINALS = {SOURCE: b"value = 1\n", DESTINATION: b""}
MOVED = {SOURCE: b"", DESTINATION: b"value = 1\n"}


def assert_check_error(
    move: SymbolMove,
    final: dict[str, bytes],
    reason: str,
    path: str,
    line: int,
    *,
    count: int = 0,
    originals: dict[str, bytes] | None = None,
    before_rope: dict[str, bytes] | None = None,
) -> None:
    before = ORIGINALS if originals is None else originals
    with pytest.raises(BackendError) as error:
        move.check_result(before, before if before_rope is None else before_rope, final)
    assert error.value.code == "UNSUPPORTED_TARGET"
    assert error.value.details == {"reason": reason, "path": path, "line": line, "count": count}
    assert f"total: {count + 1}" in str(error.value)


def test_check_result_picks_reason_then_path_then_line_and_counts_other_issues(
    tmp_path: Path,
) -> None:
    move = symbol_move(tmp_path)
    final = MOVED | {
        "src/pkg/first.py": (
            b"def load():\n    from .a import value\n    from .a import value as renamed\n"
        ),
        "src/pkg/other.py": b"from .a import value\n",
        "src/pkg/early.py": b"import pkg.a\nprint(pkg.a.value)\n",
    }
    assert_check_error(move, final, "import_not_rewritten", "src/pkg/first.py", 2, count=3)


@pytest.mark.parametrize(
    ("statement", "expression"),
    [
        ("import pkg.a", "pkg.a.value"),
        ("import pkg.a as x", "x.value"),
        ("from pkg import a", "a.value"),
        ("from . import a", "a.value"),
    ],
)
def test_check_result_rejects_old_module_attribute(
    tmp_path: Path, statement: str, expression: str
) -> None:
    client = "src/pkg/client.py"
    final = MOVED | {client: f"{statement}\nprint({expression})\n".encode()}
    assert_check_error(symbol_move(tmp_path), final, "reference_not_rewritten", client, 2)


@pytest.mark.parametrize(("path", "content"), [(SOURCE, b"value = 1\n"), (DESTINATION, b"")])
def test_check_result_rejects_incomplete_move(tmp_path: Path, path: str, content: bytes) -> None:
    assert_check_error(symbol_move(tmp_path), MOVED | {path: content}, "move_incomplete", path, 1)


def test_check_result_rejects_new_destination_name_collision(tmp_path: Path) -> None:
    final = MOVED | {DESTINATION: b"import ext as keep\nvalue = 1\nkeep = 2\n"}
    assert_check_error(symbol_move(tmp_path), final, "destination_name_collision", DESTINATION, 3)


@pytest.mark.parametrize(
    "destination_before",
    [
        b"from pkg.a import helper\n",
        b"",
    ],
)
def test_check_result_does_not_stop_existing_cycle_or_type_only_edge(
    tmp_path: Path, destination_before: bytes
) -> None:
    move = symbol_move(tmp_path)
    originals = ORIGINALS | {
        SOURCE: b"value = 1\nfrom . import b\n",
        DESTINATION: destination_before,
    }
    edge = (
        destination_before
        or b"if typing.TYPE_CHECKING:\n    from .a import helper\n"
        b"if TYPE_CHECKING:\n    import pkg.a\n"
    )
    final = MOVED | {SOURCE: b"from . import b\n", DESTINATION: edge + b"value = 1\n"}
    assert move.check_result(originals, originals, final) == ()


@pytest.mark.parametrize("path", [SOURCE, DESTINATION, "src/pkg/client.py"])
@pytest.mark.parametrize("attribute", [False, True])
def test_check_result_stops_removal_of_import_used_by_other_files(
    tmp_path: Path, path: str, attribute: bool
) -> None:
    move = symbol_move(tmp_path)
    consumer = "src/pkg/consumer.py"
    module = "pkg." + Path(path).stem
    usage = (
        f"import {module} as ref\nprint(ref.lost)\n"
        if attribute
        else f"from {module} import lost\n"
    )
    before_rope = ORIGINALS | {path: ORIGINALS.get(path, b"") + b"import external as lost\n"}
    final = MOVED | {path: MOVED.get(path, b""), consumer: usage.encode()}
    assert_check_error(
        move,
        final,
        "import_removed_in_use",
        consumer,
        2 if attribute else 1,
        before_rope=before_rope,
    )


def test_check_result_warns_about_other_removed_imports_in_path_and_name_order(
    tmp_path: Path,
) -> None:
    move = symbol_move(tmp_path)
    client = "src/pkg/client.py"
    originals = {
        SOURCE: b"import zebra, ant\nfrom ext import dependency\nvalue = dependency\n",
        DESTINATION: b"import bee\n",
        client: b"import pkg.a, pkg.a as x\nfrom . import a\n"
        b"from .a import value as moved, side_effect\n",
    }
    before_rope = originals | {
        client: b"import pkg.a, pkg.a as x\nfrom . import a\n"
        b"from .b import value as moved\nfrom .a import side_effect\n"
    }
    final = MOVED | {DESTINATION: b"from ext import dependency\nvalue = dependency\n", client: b""}

    assert move.check_result(originals, before_rope, final) == tuple(
        {
            "code": "IMPORT_REMOVED",
            "message": f"Rope removed the unused import of {name} from {path}",
            "path": path,
        }
        for path, name in [
            (SOURCE, "ant"),
            (SOURCE, "zebra"),
            (DESTINATION, "bee"),
            (client, "side_effect"),
        ]
    )


def test_check_result_stops_cycle_with_new_destination(tmp_path: Path) -> None:
    move = symbol_move(tmp_path, existing=False)
    originals = {SOURCE: b"helper = 1\nvalue = helper\n"}
    final = {
        SOURCE: b"from . import b\nhelper = 1\n",
        DESTINATION: b"from .a import helper\nvalue = helper\n",
    }
    assert_check_error(move, final, "circular_import", DESTINATION, 1, originals=originals)


@pytest.mark.parametrize("path", [SOURCE, DESTINATION, "src/pkg/client.py", "src/pkg/new.pyi"])
@pytest.mark.parametrize("invalid", [b"if :\n", b"from __future__ import annotations\n"])
def test_check_result_rejects_invalid_python_only_in_rewrites(
    tmp_path: Path, path: str, invalid: bytes
) -> None:
    move = symbol_move(tmp_path)
    bad = b"import sys\n" + invalid
    untouched = {"src/pkg/untouched.py": bad}
    before = ORIGINALS | untouched
    assert move.check_result(before, before, MOVED | untouched) == ()
    with pytest.raises(BackendError) as error:
        move.check_result(before, before, MOVED | untouched | {path: bad})
    assert error.value.code == "UNSUPPORTED_SYNTAX"
    assert error.value.details == {"path": path, "line": 2}


@pytest.mark.parametrize(
    "source",
    [
        b"",
        b"Key: int\n",
        b"if TYPE_CHECKING:\n    from .ids import Key\n",
        b"if typing.TYPE_CHECKING:\n    class Key: pass\n",
        b"def __getattr__(name): return 42\n",
        b"from .ids import *\n",
        b"from .ids import Absent as Key\n",
    ],
)
def test_check_result_rejects_added_runtime_import_without_definition(
    tmp_path: Path, source: bytes
) -> None:
    move = symbol_move(tmp_path)
    final = MOVED | {
        SOURCE: source,
        "src/pkg/ids.py": b"class Key: pass\n",
        "src/pkg/client.py": b"def load():\n    from .a import Key as K\n",
    }
    original = ORIGINALS | {SOURCE: source + ORIGINALS[SOURCE]}
    with pytest.raises(BackendError) as error:
        move.check_result(original, original, final)
    assert error.value.code == "UNSUPPORTED_TARGET"
    assert error.value.details["reason"] == "unresolved_import"
    assert error.value.details["path"] == "src/pkg/client.py"
    assert error.value.details["line"] == 2
    assert "pkg.a" in str(error.value) and "Key" in str(error.value)


def test_check_result_accepts_declared_runtime_exports_and_submodules(tmp_path: Path) -> None:
    final = MOVED | {
        SOURCE: b"from .ids import Code as Key\n",
        "src/pkg/__init__.py": b"",
        "src/pkg/ids.py": b"class Code: pass\n",
        "src/pkg/client.py": b"from .a import Key\nfrom pkg import ids\n",
    }
    assert symbol_move(tmp_path).check_result(ORIGINALS, ORIGINALS, final) == ()


@pytest.mark.parametrize("filename", ["missing.py", "missing.pyi", None])
def test_added_import_cannot_rely_on_absent_runtime_module(
    tmp_path: Path, filename: str | None
) -> None:
    final = MOVED | {
        "src/pkg/__init__.py": b"",
        "src/pkg/client.py": b"from .missing import Key\n",
    }
    if filename:
        final[f"src/pkg/{filename}"] = b"class Key: ...\n" if filename.endswith("i") else b"if :\n"
    before = ORIGINALS | {p: t for p, t in final.items() if p.endswith(("missing.py", ".pyi"))}
    with pytest.raises(BackendError) as error:
        symbol_move(tmp_path).check_result(before, before, final)
    assert error.value.details["reason"] == "unresolved_import"


@pytest.mark.parametrize(
    "guard",
    [
        b"from typing import TYPE_CHECKING as TC\nif TC:",
        b"import typing as t\nif t.TYPE_CHECKING:",
    ],
)
def test_runtime_import_cannot_use_aliased_type_guard(tmp_path: Path, guard: bytes) -> None:
    final = MOVED | {
        SOURCE: guard + b"\n    from .ids import Key\n",
        "src/pkg/ids.py": b"class Key: pass\n",
        DESTINATION: b"from .a import Key\nvalue = 1\n",
    }
    with pytest.raises(BackendError) as error:
        symbol_move(tmp_path).check_result(ORIGINALS, ORIGINALS, final)
    assert error.value.details["reason"] == "unresolved_import"


@pytest.mark.parametrize("path", [SOURCE, DESTINATION, "src/pkg/client.py"])
@pytest.mark.parametrize(
    "bad",
    [
        "class Early:\n    factory = Late\n",
        "def run(arg=Late()): pass\n",
        "class Early(Late): pass\n",
        "def run(arg: Late): pass\n",
        "@Late\nclass Early: pass\n",
        "class Early:\n    other = Late\nclass Late:\n    other = Early\n",
        "items = [Late() for _ in range(1)]\n",
    ],
)
def test_check_result_stops_early_name_access(tmp_path: Path, path: str, bad: str) -> None:
    move = symbol_move(tmp_path)
    if "class Late:" not in bad:
        bad += "class Late: pass\n"
    final = MOVED | {path: bad.encode() + MOVED.get(path, b"")}
    with pytest.raises(BackendError) as error:
        move.check_result(ORIGINALS, ORIGINALS, final)
    assert error.value.code == "UNSUPPORTED_TARGET"
    assert error.value.details == {
        "reason": "definition_order",
        "name": "Late",
        "path": path,
        "line": 2 if bad.startswith("class Early:") else 1,
    }


@pytest.mark.parametrize(
    "code",
    [
        "class Early:\n    def later(self): return Late\n",
        "from __future__ import annotations\nclass Early:\n    key: Late\n",
        "def run(key: 'Late'): return key\n",
        "factory = lambda: Late()\n",
        "items = [i for i in range(4)]\n",
        "from ext import *\nclass Early(Dynamic): pass\n",
        "exec('Dynamic = int')\nclass Early(Dynamic): pass\n",
        "if (path := __file__):\n    print(path)\n",
        "match __file__:\n    case str() as path:\n        print(path)\n",
    ],
)
def test_check_result_allows_deferred_or_available_names(tmp_path: Path, code: str) -> None:
    final = MOVED | {"src/pkg/client.py": code.encode() + b"class Late: pass\n"}
    assert symbol_move(tmp_path).check_result(ORIGINALS, ORIGINALS, final) == ()


@pytest.mark.skipif(sys.version_info < (3, 12), reason="PEP 695 syntax")
def test_check_result_recognizes_generic_parameters_and_lazy_type_aliases(tmp_path: Path) -> None:
    final = MOVED | {
        "src/pkg/client.py": (
            b"class Box[T]:\n    field: T\n"
            b"def first[T](items: list[T]) -> T: return items[0]\n"
            b"type Alias = Later\nclass Later: pass\n"
        )
    }
    assert symbol_move(tmp_path).check_result(ORIGINALS, ORIGINALS, final) == ()


def _import_shapes() -> Iterator[str]:
    """Imports of `value` with others, with statement (STMT) and per-name (NAME) comments."""
    for names in (["value", "keep"], ["keep", "value", "other"], ["keep", "other", "value"]):
        for indent in ("", "    "):
            head = f"{indent}from .a import "
            for trailing in ("", "  # STMT trailing"):
                yield head + ", ".join(names) + trailing + "\n"
                for opening in ("", "  # STMT opening"):
                    for named in range(len(names) + 1):
                        lines = [
                            f"{indent}    {name},"
                            + (f"  # NAME {name}" if index < named else "")
                            for index, name in enumerate(names)
                        ]
                        yield "\n".join(
                            [f"{head}({opening}", *lines, f"{indent}){trailing}"]
                        ) + "\n"


def _comments(text: str) -> list[str]:
    return [
        token.string
        for token in tokenize.generate_tokens(io.StringIO(text).readline)
        if token.type == tokenize.COMMENT
    ]


@pytest.mark.parametrize("statement", list(_import_shapes()))
def test_split_keeps_every_comment_or_refuses(tmp_path: Path, statement: str) -> None:
    move = symbol_move(tmp_path)
    path = "src/pkg/client.py"
    content = ("def build():\n" if statement.startswith(" ") else "") + statement
    try:
        rewritten = move.rewrite_imports({path: content.encode()})[path]
    except BackendError as error:
        assert error.details["reason"] == "import_not_rewritable"
        return
    tree = ast.parse(rewritten)
    lines = rewritten.split("\n")
    imports = [node for node in ast.walk(tree) if isinstance(node, ast.ImportFrom)]
    assert len(imports) == 2
    assert set(_comments(content)) <= set(_comments(rewritten))
    statement_comments = [comment for comment in _comments(content) if "STMT" in comment]
    for node in imports:
        assert node.end_lineno is not None
        text = "\n".join(lines[node.lineno - 1 : node.end_lineno])
        found = _comments(text)
        assert all(comment in found for comment in statement_comments), text
        for alias in node.names:
            name_comment = f"# NAME {alias.name}"
            if name_comment in content:
                assert name_comment in found

import sys

import pytest

from sem_refactor.backends.python.protocol import BackendError


@pytest.mark.parametrize(
    ("source", "symbol", "offset"),
    [
        ("class A:\n def run(self): pass\nclass B:\n def run(self): pass\n", "B.run", 44),
        ("if condition:\n def work(): pass\n", "work", 19),
        ("try:\n pass\nexcept Exception:\n value = 1\n", "value", 30),
        ("old = 1\nold = 2\n", "old", 0),
        ("é = 1; old = 2\r\nold = 3\r\n", "old", 7),
        ("# é\r\nasync def work():\r\n pass\r\n", "work", 14),
        ("with manager() as (first, *others):\n pass\n", "others", 27),
        ("for [first, second] in values:\n pass\n", "second", 12),
    ],
)
def test_resolves_offset_in_rope_text(source: str, symbol: str, offset: int) -> None:
    from sem_refactor.backends.python.symbols import resolve_symbol

    result = resolve_symbol(source.encode(), "mod.py", symbol, "renamed")
    assert result.offset(source.replace("\r\n", "\n")) == offset


@pytest.mark.parametrize(
    ("source", "symbol", "code", "details"),
    [
        (
            "class A:\n @property\n def x(self): pass\n",
            "A.x",
            "UNSUPPORTED_TARGET",
            {"reason": "property"},
        ),
        (
            "class A:\n def x(self): pass\n @x.setter\n def x(self,v): pass\n",
            "A.x",
            "UNSUPPORTED_TARGET",
            {"reason": "property"},
        ),
        ("import os.path\n", "os", "UNSUPPORTED_TARGET", {"reason": "import"}),
        (
            "class A: pass\nclass A: pass\n",
            "A.run",
            "SYMBOL_AMBIGUOUS",
            {"candidates": [{"line": 1}, {"line": 2}]},
        ),
        ("old = 1\n", "A.B.c", "INVALID_REQUEST", {"field": "symbol"}),
        ("old = 1\n", "A.", "INVALID_REQUEST", {"field": "symbol"}),
        ("def invalid(:\n", "invalid", "UNSUPPORTED_SYNTAX", {"path": "mod.py", "line": 1}),
    ],
)
def test_reports_resolution_error(
    source: str, symbol: str, code: str, details: dict[str, object]
) -> None:
    from sem_refactor.backends.python.symbols import resolve_symbol

    with pytest.raises(BackendError) as failure:
        resolve_symbol(source.encode(), "mod.py", symbol, "renamed")
    assert failure.value.code == code
    assert details.items() <= failure.value.details.items()


def test_missing_candidates_are_ordered_limited_and_scoped() -> None:
    from sem_refactor.backends.python.symbols import resolve_symbol

    source = b"class A:\n import os\n def hidden(self):\n  nested = 1\n hidden = 1\n" + b"".join(
        f" a{i} = 0\n".encode() for i in range(55)
    )
    with pytest.raises(BackendError) as failure:
        resolve_symbol(source, "mod.py", "A.missing", "new")
    assert failure.value.code == "SYMBOL_NOT_FOUND"
    assert failure.value.details["candidates"] == ["hidden", *(f"a{i}" for i in range(49))]


@pytest.mark.parametrize("new_name", ["old", "not-valid", "class", "3abc"])
def test_invalid_new_name(new_name: str) -> None:
    from sem_refactor.backends.python.symbols import resolve_symbol

    with pytest.raises(BackendError) as failure:
        resolve_symbol(b"old = 1\n", "mod.py", "old", new_name)
    assert failure.value.code == "INVALID_REQUEST"
    assert failure.value.details["field"] == "new_name"


@pytest.mark.parametrize(
    ("source", "symbol", "line"),
    [
        (b"old = 1\nimport package as new\n", "old", 2),
        (b"class A:\n old = 1\n def new(self): pass\n", "A.old", 3),
    ],
)
def test_new_name_conflict_in_declaration_scope(source: bytes, symbol: str, line: int) -> None:
    from sem_refactor.backends.python.symbols import resolve_symbol

    with pytest.raises(BackendError) as failure:
        resolve_symbol(source, "mod.py", symbol, "new")
    assert failure.value.code == "NAME_CONFLICT"
    assert failure.value.details["line"] == line


@pytest.mark.skipif(sys.version_info < (3, 12), reason="type statement requires Python 3.12")
def test_type_alias_is_resolved() -> None:
    from sem_refactor.backends.python.symbols import resolve_symbol

    result = resolve_symbol(b"type Old = int\n", "mod.py", "Old", "New")
    assert result.offset("type Old = int\n") == 5


@pytest.mark.parametrize(
    ("path", "folders", "symbol", "expected"),
    [
        ("src/pkg/core.py", (".", "src"), "Name", "pkg.core.Name"),
        ("src/pkg/core.py", (".", "src"), "ClassName.member", "pkg.core.ClassName.member"),
        ("pkg/__init__.py", ("other",), "Name", "pkg.Name"),
        ("src/pkg/core.py", ("src", "src/pkg"), "Name", "core.Name"),
    ],
)
def test_old_qualified_name(
    path: str, folders: tuple[str, ...], symbol: str, expected: str
) -> None:
    from sem_refactor.backends.python.symbols import qualified_name

    assert qualified_name(path, folders, symbol) == expected

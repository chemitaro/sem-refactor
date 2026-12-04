import ast

import pytest

from sem_refactor.backends.python.layout import tidy_module


def test_tidy_adds_spacing_at_a_new_definition_seam() -> None:
    docstring = '"""Utilities."""\n'
    first = "def first():\n    return 1\n"
    second = "def second():\n    return 2\n"

    assert (
        tidy_module(
            docstring + "\n\n" + first + "\n\n" + second, docstring + second, keep_header=False
        )
        == docstring + "\n\n" + second
    )


@pytest.mark.parametrize(
    ("original", "final", "expected"),
    [
        (
            "def a(): pass\n\n\ndef b(): pass\n\n\ndef c(): pass\n",
            "def a(): pass\n\n\n\n\ndef c(): pass\n",
            "def a(): pass\n\n\ndef c(): pass\n",
        ),
        ("A = 1\nB = 2\nC = 3\n", "A = 1\nC = 3\n", "A = 1\nC = 3\n"),
        ("A = 1\nB = 2\nC = 3\n", "A = 1\n\n\n\nC = 3\n", "A = 1\n\n\nC = 3\n"),
        (
            "def first(): pass\n\n\ndef second(): pass\n",
            "from b import first\ndef second(): pass\n",
            "from b import first\n\n\ndef second(): pass\n",
        ),
        (
            "import os\n\n\ndef keep(): pass\n",
            "import os\n\n\nasync def moved(): pass\ndef keep(): pass\n",
            "import os\n\n\nasync def moved(): pass\n\n\ndef keep(): pass\n",
        ),
        (
            "import os\nremoved = 1\nclass Keep: pass\n",
            "import os\n\n# comment\n \nclass Keep: pass\n",
            "import os\n\n\n# comment\n \nclass Keep: pass\n",
        ),
        (
            "A = 1\nremoved = 2\n@(\n    decorator\n)\ndef keep(): pass\n",
            "A = 1\n@(\n    decorator\n)\ndef keep(): pass\n",
            "A = 1\n\n\n@(\n    decorator\n)\ndef keep(): pass\n",
        ),
    ],
    ids=[
        "cap-definition-gap",
        "leave-assignments-adjacent",
        "cap-assignment-gap",
        "source-import",
        "existing-destination",
        "keep-comment-and-its-trailing-gap",
        "multiline-decorator",
    ],
)
def test_tidy_only_adjusts_the_leading_blank_lines_of_changed_gaps(
    original: str, final: str, expected: str
) -> None:
    assert tidy_module(original, final, keep_header=False) == expected


@pytest.mark.parametrize(
    ("original", "final", "expected"),
    [
        (
            "def keep(): pass\n\n\ndef moved(): pass\n",
            "def keep(): pass\n\n\n",
            "def keep(): pass\n",
        ),
        ("moved = 1\nkeep = 2\n\n\n", "keep = 2\n\n\n", "keep = 2\n\n\n"),
        (None, "\n\t\n# moved\ndef moved(): pass\n\n\n", "# moved\ndef moved(): pass\n"),
        ("moved = 1\n", " \n\n", ""),
        ("# keep\n\nkeep = 1\nmoved = 2\n", "\n# keep\n\nkeep = 1\n", "\n# keep\n\nkeep = 1\n"),
        ("moved = 1\n", "\n# keep\n\n", "# keep\n"),
        (None, "def moved(): pass", "def moved(): pass\n"),
    ],
    ids=[
        "last-statement-removed",
        "same-last-statement",
        "new-module",
        "blank-only-module",
        "same-first-statement",
        "comments-only-after-move",
        "missing-final-newline",
    ],
)
def test_tidy_adjusts_module_edges_when_the_adjacent_statement_changes(
    original: str | None, final: str, expected: str
) -> None:
    assert tidy_module(original, final, keep_header=False) == expected


def test_tidy_preserves_statement_bodies_and_an_unchanged_adjacent_pair() -> None:
    body = (
        'TEXT = """begins\n\n\n\nends"""\n'
        "a = 1; b = 2\n"
        "X = 1\n"
        "def keep():\n"
        "    value = (\n"
        "\n\n\n"
        "        1\n"
        "    )\n"
        "\n\n\n"
        "    return value\n"
    )
    final = body + "class Tail: pass\n"
    expected = body + "\n\nclass Tail: pass\n"

    tidied = tidy_module(body + "removed = 1\nclass Tail: pass\n", final, keep_header=False)

    assert tidied == expected
    assert [line for line in tidied.splitlines() if line.strip()] == [
        line for line in final.splitlines() if line.strip()
    ]


@pytest.mark.parametrize(
    ("original", "final"),
    [
        ("value = 1\n", "\n\ndef broken(:\n\n"),
        ("def broken(:\n", "\n\nvalue = 1\n\n"),
    ],
    ids=["invalid-final", "invalid-original"],
)
def test_tidy_leaves_unparseable_inputs_to_the_caller(original: str, final: str) -> None:
    assert tidy_module(original, final, keep_header=False) == final


def test_tidy_restores_the_original_destination_docstring() -> None:
    docstring = '"""Dest."""\n'
    moved = "def second():\n    return 2\n"

    tidied = tidy_module(docstring, moved + docstring, keep_header=True)

    assert tidied == docstring + "\n\n" + moved
    assert ast.get_docstring(ast.parse(tidied)) == "Dest."


def test_tidy_restores_a_docstring_and_future_import_with_moved_comments() -> None:
    docstring = '"""Dest."""\n'
    future = "from __future__ import annotations\n"
    first = "# First declaration\ndef first(value: Later):\n    return value\n"
    second = "# Second declaration\ndef second():\n    return 2\n"
    remainder = "X = 1\n"

    tidied = tidy_module(
        docstring + future + remainder,
        first + docstring + second + future + remainder,
        keep_header=True,
    )

    assert tidied == docstring + future + "\n\n" + first + "\n\n" + second + "\n\n" + remainder
    compile(tidied, "destination.py", "exec")


@pytest.mark.parametrize(
    ("original", "final", "keep_header", "expected"),
    [
        (
            "from __future__ import annotations\n",
            "def moved(): pass\nfrom __future__ import annotations\n",
            True,
            "from __future__ import annotations\n\n\ndef moved(): pass\n",
        ),
        (
            '"""Dest."""\nfrom __future__ import annotations\n',
            '"""Dest."""\nfrom __future__ import annotations\ndef moved(): pass\n',
            True,
            '"""Dest."""\nfrom __future__ import annotations\n\n\ndef moved(): pass\n',
        ),
        (
            '"""Dest."""\n',
            'def moved(): pass\n"""Dest."""\n',
            False,
            'def moved(): pass\n\n\n"""Dest."""\n',
        ),
        (
            '"""Dest."""\nfrom __future__ import annotations\n',
            'def moved(): pass\n"""Dest."""\n',
            True,
            'def moved(): pass\n\n\n"""Dest."""\n',
        ),
        (
            '"""Dest."""',
            'def moved(): pass\n"""Dest."""',
            True,
            '"""Dest."""\n\n\ndef moved(): pass\n',
        ),
    ],
    ids=[
        "future-only",
        "already-after-header",
        "source-module",
        "missing-header-key",
        "header-without-terminal-newline",
    ],
)
def test_tidy_restores_only_a_complete_destination_header(
    original: str, final: str, keep_header: bool, expected: str
) -> None:
    assert tidy_module(original, final, keep_header=keep_header) == expected


def test_tidy_restores_a_gap_between_the_same_statements() -> None:
    docstring = '"""Utilities."""\n'
    first = "def first():\n    return 1\n"
    second = "def second():\n    return 2\n"
    third = "def third():\n    return 3\n"
    expected = docstring + "\n\n" + first + "\n\n" + second

    assert (
        tidy_module(
            expected + "\n\n" + third,
            docstring + first + "\n\n" + second + "\n\n",
            keep_header=False,
        )
        == expected
    )


def test_tidy_keeps_rope_gap_when_its_comment_changed() -> None:
    original = "first = 1\n\n\n# Old comment\nsecond = 2\n"
    final = "first = 1\n# New comment\nsecond = 2\n"

    assert tidy_module(original, final, keep_header=False) == final


def test_tidy_uses_first_original_gap_for_repeated_pairs() -> None:
    original = "a = 1\n\n\nb = 2\na = 1\nb = 2\n"
    final = "a = 1\nb = 2\n"

    assert tidy_module(original, final, keep_header=False) == "a = 1\n\n\nb = 2\n"


@pytest.mark.parametrize(
    ("preamble", "comment"),
    [
        ("# coding: latin-1\n", "# Stay with moved\n"),
        ("#!/usr/bin/env python3\n", "# Stay with moved\n"),
        ("", "# One\n# Two\n# coding: latin-1\n"),
        ("", "\\\n# coding: latin-1\n"),
    ],
    ids=["first-line-cookie", "shebang", "third-line-comment", "ineffective-second-line-cookie"],
)
def test_tidy_keeps_only_file_directives_above_the_restored_header(
    preamble: str, comment: str
) -> None:
    docstring = '"""Dest."""\n'
    moved = "def moved(): pass\n"

    tidied = tidy_module(
        preamble + docstring, preamble + comment + moved + docstring, keep_header=True
    )

    assert tidied == preamble + docstring + "\n\n" + comment + moved

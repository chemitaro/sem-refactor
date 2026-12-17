import pytest

from sem_refactor.backends.python.comments import removed_comments


def test_kept_or_copied_comments_give_no_warning() -> None:
    before = b"from .a import keep, value  # noqa: F401\n"
    after = b"from .a import keep  # noqa: F401\nfrom .b import value  # noqa: F401\n"
    assert removed_comments([([("client.py", before)], [after])]) == ()


def test_each_missing_comment_is_reported_with_its_original_line() -> None:
    before = b"# head\nfrom .a import old  # noqa: F401\nx = 1  # noqa: E501\n"
    after = b"# head\nfrom .b import old\nx = 1  # noqa: E501\n"
    assert removed_comments([([("client.py", before)], [after])]) == (
        {
            "code": "COMMENT_REMOVED",
            "message": "A comment in client.py is missing after the change: # noqa: F401",
            "path": "client.py",
            "line": 2,
        },
    )


def test_pooled_files_compare_together_and_report_the_original_file() -> None:
    source = b"# moved with value\ndef value():\n    pass\n"
    groups = [([("a.py", source), ("b.py", b"")], [b"", source])]
    assert removed_comments(groups) == ()
    lost = [([("a.py", source), ("b.py", b"x = 1\ny = 2  # dest\n")], [b"", source])]
    assert removed_comments(lost) == (
        {
            "code": "COMMENT_REMOVED",
            "message": "A comment in b.py is missing after the change: # dest",
            "path": "b.py",
            "line": 2,
        },
    )


@pytest.mark.parametrize("broken", [b"x = (\n", b"\x00"])
def test_files_that_cannot_be_tokenized_are_not_compared(broken: bytes) -> None:
    assert removed_comments([([("a.py", b"# c\n")], [broken])]) == ()

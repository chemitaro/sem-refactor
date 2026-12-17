"""Detect comments that a rewrite dropped from the files it changed."""

import io
import tokenize
from collections import Counter
from collections.abc import Iterable, Sequence

from .source import decode_source
from .workspace import Warning


def _comments(content: bytes) -> list[tuple[str, int]] | None:
    if b"\x00" in content:
        return None
    try:
        text = decode_source(content)
        return [
            (token.string.rstrip(), token.start[0])
            for token in tokenize.generate_tokens(io.StringIO(text).readline)
            if token.type == tokenize.COMMENT
        ]
    except (SyntaxError, UnicodeDecodeError, tokenize.TokenError):
        return None


def removed_comments(
    groups: Iterable[tuple[Sequence[tuple[str, bytes]], Sequence[bytes]]],
) -> tuple[Warning, ...]:
    """Warn about each comment of a group's original files that its final files lack.

    A group is the original files, as paths and contents, and the final contents. Files are
    compared as a multiset of comment texts, so a comment that moved between the files of one
    group, or was copied, is not reported; a missing one is reported with the path and line of
    the original file it was in. A group with a file that cannot be tokenized is skipped; syntax
    checks report those files.
    """
    warnings: list[Warning] = []
    for before, after in groups:
        original = [(path, _comments(content)) for path, content in before]
        final = [_comments(content) for content in after]
        if any(comments is None for comments in (*(c for _, c in original), *final)):
            continue
        remaining = Counter(text for comments in final if comments for text, _ in comments)
        for path, comments in original:
            assert comments is not None
            for text, line in comments:
                if remaining[text]:
                    remaining[text] -= 1
                    continue
                warnings.append(
                    {
                        "code": "COMMENT_REMOVED",
                        "message": f"A comment in {path} is missing after the change: {text}",
                        "path": path,
                        "line": line,
                    }
                )
    return tuple(warnings)

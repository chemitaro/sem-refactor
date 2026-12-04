import ast
import io
from dataclasses import dataclass

from .source import try_parse_module

_DEFINITIONS = (ast.FunctionDef, ast.AsyncFunctionDef, ast.ClassDef)


@dataclass(frozen=True)
class _Segment:
    start: int
    stop: int
    key: str
    is_definition: bool


def _segments(module: ast.Module, lines: list[str]) -> list[_Segment]:
    segments: list[_Segment] = []
    for node in module.body:
        start = node.lineno - 1
        stop = node.end_lineno
        assert stop is not None
        is_definition = isinstance(node, _DEFINITIONS)
        if isinstance(node, _DEFINITIONS) and node.decorator_list:
            start = node.decorator_list[0].lineno - 1
            # A parenthesized decorator expression can start after its @ line.
            while not lines[start].startswith("@"):
                start -= 1
        if segments and start < segments[-1].stop:
            previous = segments.pop()
            start = previous.start
            stop = max(previous.stop, stop)
            is_definition |= previous.is_definition
        segments.append(_Segment(start, stop, "".join(lines[start:stop]), is_definition))
    return segments


def _leading_blanks(lines: list[str]) -> int:
    return next((index for index, line in enumerate(lines) if line.strip()), len(lines))


def _tidy_gap(gap: list[str], previous: _Segment, following: _Segment) -> list[str]:
    leading = _leading_blanks(gap)
    if previous.is_definition or following.is_definition:
        return ["\n"] * 2 + gap[leading:]
    return gap[: min(leading, 2)] + gap[leading:]


def _nonblank_lines(text: str) -> list[str]:
    return [line.removesuffix("\n") for line in io.StringIO(text) if line.strip()]


def tidy_module(original: str | None, final: str, *, keep_header: bool) -> str:
    """Normalize blank lines around the changed top-level adjacencies."""
    final_module = try_parse_module(final)
    original_module = try_parse_module(original) if original is not None else None
    if final_module is None or (original is not None and original_module is None):
        return final

    lines = list(io.StringIO(final))
    segments = _segments(final_module, lines)
    original_segments = (
        _segments(original_module, list(io.StringIO(original)))
        if original_module is not None and original is not None
        else []
    )
    original_pairs = {
        (previous.key, following.key)
        for previous, following in zip(original_segments, original_segments[1:], strict=False)
    }

    result = lines[: segments[0].start] if segments else lines.copy()
    for previous, following in zip(segments, segments[1:], strict=False):
        result.append(previous.key)
        gap = lines[previous.stop : following.start]
        if (previous.key, following.key) not in original_pairs:
            gap = _tidy_gap(gap, previous, following)
        result.extend(gap)
    if segments:
        result.append(segments[-1].key)
        result.extend(lines[segments[-1].stop :])

    final_keys = [segment.key for segment in segments]
    original_keys = [segment.key for segment in original_segments]
    if original is None or final_keys[:1] != original_keys[:1]:
        result = result[_leading_blanks(result) :]
    if original is None or final_keys[-1:] != original_keys[-1:]:
        while result and not result[-1].strip():
            result.pop()
        if result:
            result[-1] = result[-1].removesuffix("\n") + "\n"

    tidied = "".join(result)
    nonblank = _nonblank_lines(final)
    if not segments and not nonblank:
        return ""
    return tidied if _nonblank_lines(tidied) == nonblank else final

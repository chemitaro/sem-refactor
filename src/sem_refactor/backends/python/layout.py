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


def _header_keys(module: ast.Module, segments: list[_Segment]) -> list[str]:
    docstring = ast.get_docstring(module, clean=False)
    header_stop = 0
    for index, node in enumerate(module.body):
        if not (
            (index == 0 and docstring is not None)
            or isinstance(node, ast.ImportFrom)
            and node.module == "__future__"
            and node.level == 0
        ):
            break
        assert node.end_lineno is not None
        header_stop = node.end_lineno
    return [segment.key for segment in segments if segment.start < header_stop]


def _restore_header(lines: list[str], segments: list[_Segment], header: list[str]) -> str | None:
    if not header:
        return None
    keys = [segment.key for segment in segments]
    indexes: set[int] = set()
    end = 0
    for key in header:
        try:
            index = keys.index(key, end)
        except ValueError:
            return None
        indexes.add(index)
        end = index + 1
    if end == len(indexes):
        return None

    header_lines: list[str] = []
    moved_lines: list[str] = []
    start = 0
    for index, segment in enumerate(segments[:end]):
        group = header_lines if index in indexes else moved_lines
        group.extend(lines[start : segment.stop])
        start = segment.stop
    # Preserve the line boundary if the header previously ended an unterminated file.
    header_lines[-1] = header_lines[-1].removesuffix("\n") + "\n"
    return "".join(header_lines + moved_lines + lines[start:])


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
    reordered = final
    if keep_header and original_module is not None:
        header = _header_keys(original_module, original_segments)
        restored = _restore_header(lines, segments, header)
        if restored is not None:
            restored_module = try_parse_module(restored)
            if restored_module is None:
                return final
            reordered = restored
            lines = list(io.StringIO(restored))
            segments = _segments(restored_module, lines)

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
    nonblank = _nonblank_lines(reordered)
    if not segments and not nonblank:
        return ""
    return tidied if _nonblank_lines(tidied) == nonblank else final

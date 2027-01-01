import ast
import io
import re
import tokenize
from collections.abc import Iterable
from dataclasses import dataclass

from .source import try_parse_module

_DEFINITIONS = (ast.FunctionDef, ast.AsyncFunctionDef, ast.ClassDef)
_CODING_COOKIE = re.compile(r"^[ \t\f]*#.*?coding[:=][ \t]*([-\w.]+)", re.ASCII)


@dataclass(frozen=True)
class _Segment:
    start: int
    stop: int
    key: str
    is_definition: bool


def statement_start(node: ast.stmt, lines: list[str]) -> int:
    if not isinstance(node, _DEFINITIONS) or not node.decorator_list:
        return node.lineno - 1
    start = node.decorator_list[0].lineno - 1
    # A parenthesized decorator expression can start after its @ line.
    while not lines[start].startswith("@"):
        start -= 1
    return start


def _segments(module: ast.Module, lines: list[str]) -> list[_Segment]:
    segments: list[_Segment] = []
    for node in module.body:
        start = statement_start(node, lines)
        stop = node.end_lineno
        assert stop is not None
        is_definition = isinstance(node, _DEFINITIONS)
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


def _nonblank_lines(lines: Iterable[str]) -> list[str]:
    return [line.removesuffix("\n") for line in lines if line.strip()]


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


def _file_directives(leading_gap: list[str]) -> set[int]:
    if not leading_gap:
        return set()
    fixed: set[int] = {0} if leading_gap[0].startswith("#!") else set()
    for index, line in enumerate(leading_gap[:2]):
        if _CODING_COOKIE.match(line):
            prefix = "".join(leading_gap[: index + 1]).encode()
            try:
                _, consumed = tokenize.detect_encoding(io.BytesIO(prefix).readline)
            except SyntaxError:
                break
            if len(consumed) == index + 1:
                fixed.add(index)
            break
    return fixed


def _restore_header(
    original: str, lines: list[str], segments: list[_Segment], header: list[str]
) -> str | None:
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

    fixed = _file_directives(lines[: segments[0].start])
    fixed.update(range(_preamble_end(original, lines)))
    header_lines = [lines[index] for index in sorted(fixed)]
    moved_lines: list[str] = []
    start = 0
    for index, segment in enumerate(segments[:end]):
        group = header_lines if index in indexes else moved_lines
        group.extend(lines[line] for line in range(start, segment.stop) if line not in fixed)
        start = segment.stop
    # Preserve the line boundary if the header previously ended an unterminated file.
    header_lines[-1] = header_lines[-1].removesuffix("\n") + "\n"
    return "".join(header_lines + moved_lines + lines[start:])


def _preamble_end(original: str, lines: list[str]) -> int:
    """Count matching leading comments and blanks from the original module."""
    end = 0
    for old, new in zip(io.StringIO(original), lines, strict=False):
        if old != new or (old.strip() and not old.lstrip().startswith("#")):
            break
        end += 1
    return end


def _future_statements(module: ast.Module) -> list[ast.ImportFrom]:
    return [
        node
        for node in module.body
        if isinstance(node, ast.ImportFrom) and not node.level and node.module == "__future__"
    ]


def _restore_merged_futures(
    original: ast.Module, old_lines: list[str], final: ast.Module, lines: list[str]
) -> str | None:
    """When Rope combines flags, retain the original declarations and their comments."""
    previous = _future_statements(original)
    current = _future_statements(final)
    if not previous or len(current) != 1:
        return None
    merged = current[0]
    assert merged.end_lineno is not None
    if lines[merged.lineno - 1 : merged.end_lineno] != [ast.unparse(merged) + "\n"]:
        return None  # Only replace a standalone, regenerated line.
    old_names = {ast.unparse(alias) for node in previous for alias in node.names}
    names = [ast.unparse(alias) for alias in merged.names]
    if not old_names <= set(names):
        return None
    preserved: list[str] = []
    for node in previous:
        assert node.end_lineno is not None and node.end_col_offset is not None
        tail = old_lines[node.end_lineno - 1].encode()[node.end_col_offset :].lstrip()
        if node.col_offset or (tail and not tail.startswith(b"#")):
            return None  # Never reinsert another statement from a shared line.
        preserved.extend(old_lines[node.lineno - 1 : node.end_lineno])
    if not any("#" in line for line in preserved):
        return None
    preserved[-1] = preserved[-1].removesuffix("\n") + "\n"
    extra = [name for name in names if name not in old_names]
    if extra:
        preserved.append(f"from __future__ import {', '.join(extra)}\n")
    return "".join(lines[: merged.lineno - 1] + preserved + lines[merged.end_lineno :])


def place_after(source: str, child: ast.stmt, dependency: ast.stmt, original: str) -> str:
    lines = list(io.StringIO(source))
    first = start = statement_start(child, lines)
    stop = child.end_lineno
    assert stop is not None
    preamble = _preamble_end(original, lines)
    while start > preamble and lines[start - 1].startswith("#"):
        start -= 1
    if not start:
        start = max(_file_directives(lines[:first]), default=-1) + 1
    end = dependency.end_lineno
    assert end is not None
    lines[end - 1] = lines[end - 1].removesuffix("\n") + "\n"
    return "".join(lines[:start] + lines[stop:end] + lines[start:stop] + lines[end:])


def tidy_module(original: str | None, final: str, *, keep_header: bool) -> str:
    """Normalize blank lines around the changed top-level adjacencies."""
    final_module = try_parse_module(final)
    original_module = try_parse_module(original) if original is not None else None
    if final_module is None or (original is not None and original_module is None):
        return final

    lines = list(io.StringIO(final))
    original_lines = list(io.StringIO(original)) if original is not None else []
    if keep_header and original_module is not None:
        restored = _restore_merged_futures(original_module, original_lines, final_module, lines)
        if restored is not None:
            final_module = try_parse_module(restored)
            if final_module is None:
                return final
            final = restored
            lines = list(io.StringIO(final))
    segments = _segments(final_module, lines)
    original_segments = _segments(original_module, original_lines) if original_module else []
    reordered = final
    if keep_header and original is not None and original_module is not None:
        header = _header_keys(original_module, original_segments)
        restored = _restore_header(original, lines, segments, header)
        if restored is not None:
            restored_module = try_parse_module(restored)
            if restored_module is None:
                return final
            reordered = restored
            lines = list(io.StringIO(restored))
            segments = _segments(restored_module, lines)

    original_gaps: dict[tuple[str, str], list[str]] = {}
    for previous, following in zip(original_segments, original_segments[1:], strict=False):
        pair = (previous.key, following.key)
        original_gaps.setdefault(pair, original_lines[previous.stop : following.start])

    result = lines[: segments[0].start] if segments else lines.copy()
    for previous, following in zip(segments, segments[1:], strict=False):
        result.append(previous.key)
        gap = lines[previous.stop : following.start]
        original_gap = original_gaps.get((previous.key, following.key))
        if original_gap is None:
            gap = _tidy_gap(gap, previous, following)
        elif _nonblank_lines(gap) == _nonblank_lines(original_gap):
            gap = original_gap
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
    nonblank = _nonblank_lines(io.StringIO(reordered))
    if not segments and not nonblank:
        return ""
    return tidied if _nonblank_lines(io.StringIO(tidied)) == nonblank else final


def order_future_imports(source: str) -> str:
    """Rope can append inherited future statements after existing imports."""
    if "__future__" not in source:
        return source
    module = try_parse_module(source)
    if module is None:
        return source
    body = module.body[int(ast.get_docstring(module) is not None) :]
    lines = list(io.StringIO(source))
    insert = None
    spans: list[tuple[int, int]] = []
    for node in body:
        if isinstance(node, ast.ImportFrom) and not node.level and node.module == "__future__":
            if insert is not None:
                assert node.end_lineno is not None
                start = node.lineno - 1
                if spans and start < spans[-1][1]:
                    start = spans.pop()[0]
                spans.append((start, node.end_lineno))
        elif insert is None:
            insert = statement_start(node, lines)
    if insert is None or not spans:
        return source
    # Never move unrelated statements sharing a physical line. The final
    # compile check will reject an unsafe result.
    for start, stop in spans:
        if any(
            (n.end_lineno or n.lineno) > start
            and n.lineno <= stop
            and not (isinstance(n, ast.ImportFrom) and n.module == "__future__" and not n.level)
            for n in module.body
        ):
            return source
    for start, stop in reversed(spans):
        block = lines[start:stop]
        block[-1] = block[-1].removesuffix("\n") + "\n"
        del lines[start:stop]
        lines[insert:insert] = block
    return "".join(lines)

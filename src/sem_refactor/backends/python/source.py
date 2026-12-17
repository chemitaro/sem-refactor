import ast
import io
import tokenize

from .protocol import BackendError


def parse_module(content: bytes, path: str, *, check_compile: bool = False) -> ast.Module:
    nul_index = content.find(b"\x00")
    if nul_index != -1:
        raise BackendError(
            "UNSUPPORTED_SYNTAX",
            "source code string cannot contain null bytes",
            {"path": path, "line": content.count(b"\n", 0, nul_index) + 1},
        )
    try:
        if check_compile:
            # AST-only parsing accepts, for example, a misplaced future statement.
            compile(content, path, "exec", dont_inherit=True)
        return ast.parse(content, filename=path)
    except SyntaxError as error:
        details: dict[str, object] = {"path": path}
        if error.lineno is not None:
            details["line"] = error.lineno
        raise BackendError("UNSUPPORTED_SYNTAX", error.msg, details) from error


def try_parse_module(content: bytes | str) -> ast.Module | None:
    if "\x00" in content if isinstance(content, str) else b"\x00" in content:
        return None
    try:
        return ast.parse(content)
    except SyntaxError:
        return None


def decode_source(content: bytes) -> str:
    encoding, _ = tokenize.detect_encoding(io.BytesIO(content).readline)
    with io.StringIO(content.decode(encoding), newline=None) as stream:
        return stream.read()

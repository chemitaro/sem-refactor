import ast
import io
import json
import os
import subprocess
import sys
import time
from pathlib import Path
from typing import Any, cast

import pytest
from test_python_backend import request_for

from sem_refactor.backends.python import movefile, movesymbol, protocol
from sem_refactor.backends.python.protocol import BackendError
from sem_refactor.backends.python.source import parse_module, try_parse_module


@pytest.fixture
def legacy_parse(monkeypatch: pytest.MonkeyPatch) -> list[str | bytes]:
    parse = ast.parse
    nul_calls: list[str | bytes] = []

    def parse_with_legacy_nul(source: str | bytes, *args: Any, **kwargs: Any) -> ast.AST:
        contains_nul = b"\x00" in source if isinstance(source, bytes) else "\x00" in source
        if contains_nul:
            nul_calls.append(source)
            raise ValueError("source code string cannot contain null bytes")
        return cast(ast.AST, parse(source, *args, **kwargs))

    monkeypatch.setattr(ast, "parse", parse_with_legacy_nul)
    return nul_calls


def test_backend_has_one_ast_parse_entry_point() -> None:
    backend = Path(protocol.__file__).parent
    callers = sorted(
        path.name
        for path in backend.rglob("*.py")
        if "ast.parse(" in path.read_text(encoding="utf-8")
    )
    assert callers == ["source.py"]


@pytest.mark.parametrize(("content", "line"), [(b"\x00\n\x00", 1), (b"\n\nx = 1\x00\n\x00", 3)])
def test_parse_module_rejects_first_nul_before_ast(
    legacy_parse: list[str | bytes], content: bytes, line: int
) -> None:
    with pytest.raises(BackendError) as caught:
        parse_module(content, "module.py")
    assert caught.value.code == "UNSUPPORTED_SYNTAX"
    assert str(caught.value) == "source code string cannot contain null bytes"
    assert caught.value.details == {"path": "module.py", "line": line}
    assert try_parse_module(content) is None
    assert legacy_parse == []


def test_parse_module_handles_other_syntax_errors() -> None:
    content = b"\ndef broken(:\n"
    with pytest.raises(BackendError) as caught:
        parse_module(content, "module.py")
    assert caught.value.code == "UNSUPPORTED_SYNTAX"
    assert caught.value.details == {"path": "module.py", "line": 2}
    assert try_parse_module(content) is None


def test_try_parse_module_returns_tree_for_valid_source() -> None:
    module = try_parse_module(b"x = 1\n")
    assert isinstance(module, ast.Module)
    assert isinstance(module.body[0], ast.Assign)


_RENAME_ARGS = {"file": "pkg/a.py", "symbol": "foo", "new_name": "bar"}
_NUL_CASES = (
    ("rename-symbol", _RENAME_ARGS, "pkg/a.py"),
    ("move-symbol", {"from": "pkg/a.py", "symbol": "foo", "to": "pkg/b.py"}, "consumer.py"),
    ("move-file", {"from": "pkg/a.py", "to": "pkg/b.py"}, "consumer.py"),
)


def write_sources(root: Path, sources: dict[str, bytes]) -> None:
    for path, content in sources.items():
        file = root / path
        file.parent.mkdir(parents=True, exist_ok=True)
        file.write_bytes(content)


def nul_sources(operation: str, nul_path: str) -> dict[str, bytes]:
    usage = (
        b"import pkg.a\nvalue = pkg.a.foo()\n"
        if operation == "move-file"
        else b"from pkg.a import foo\nvalue = foo()\n"
    )
    sources = {
        "pkg/__init__.py": b"",
        "pkg/a.py": b"def foo():\n    return 1\n",
        "consumer.py": usage,
    }
    sources[nul_path] += b"# \x00\n"
    return sources


@pytest.mark.parametrize(("operation", "args", "nul_path"), _NUL_CASES)
def test_backend_rejects_nul_with_legacy_ast(
    legacy_parse: list[str | bytes],
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
    operation: str,
    args: dict[str, str],
    nul_path: str,
) -> None:
    root = (tmp_path / "target").resolve()
    write_sources(root, nul_sources(operation, nul_path))
    request = request_for(root, operation) | {"args": args, "started_at_ns": time.time_ns()}
    monkeypatch.chdir(tmp_path)
    monkeypatch.setattr(sys, "stdin", io.TextIOWrapper(io.BytesIO(json.dumps(request).encode())))

    reply = protocol._run()  # pyright: ignore[reportPrivateUsage]

    assert reply["ok"] is False
    assert "plan" not in reply
    error = reply["error"]
    assert isinstance(error, dict)
    assert error["code"] == "UNSUPPORTED_SYNTAX"
    if operation == "rename-symbol":
        assert error["details"] == {"path": nul_path, "line": 3}
        assert legacy_parse == []


def test_move_symbol_import_check_skips_nul_with_legacy_ast(
    legacy_parse: list[str | bytes],
) -> None:
    content = b"from pkg.a import foo\n# \x00\n"

    assert movesymbol._parsed_modules({"consumer.py": content}, (".",)) == {}  # pyright: ignore[reportPrivateUsage]
    assert legacy_parse == []


def test_move_file_import_check_skips_nul_with_legacy_ast(legacy_parse: list[str | bytes]) -> None:
    content = b"from pkg.a import foo\n# \x00\n"
    movefile.check_imports(
        [movefile.ImportChange("consumer.py", content, "consumer.py", content)],
        (".",),
        "pkg.a",
        "pkg.b",
    )
    assert legacy_parse == []


def run_python(work: Path, *args: str) -> subprocess.CompletedProcess[str]:
    home = work / "home"
    home.mkdir(exist_ok=True)
    return subprocess.run(
        [sys.executable, "-I", "-B", *args],
        cwd=work,
        env={
            "HOME": str(home),
            "PATH": os.environ.get("PATH", os.defpath),
            "TMPDIR": str(work),
            "SEM_REFACTOR_STATE_DIR": str(work / "state"),
        },
        capture_output=True,
        text=True,
        timeout=20,
    )


def cli_options(args: dict[str, str]) -> list[str]:
    return [
        item
        for key, value in args.items()
        for item in ("--to" if key == "new_name" else f"--{key}", value)
    ]


@pytest.mark.parametrize(("operation", "args", "nul_path"), _NUL_CASES)
def test_cli_preview_rejects_nul_without_saving_plan(
    tmp_path: Path, operation: str, args: dict[str, str], nul_path: str
) -> None:
    root = tmp_path / "target"
    sources = nul_sources(operation, nul_path)
    write_sources(root, sources)

    result = run_python(
        tmp_path, "-m", "sem_refactor", operation, "--root", str(root), "--json", *cli_options(args)
    )

    assert result.returncode == 3, result.stderr
    response = json.loads(result.stdout)
    assert response["ok"] is False
    assert response["error"]["code"] == "UNSUPPORTED_SYNTAX"
    assert not list((tmp_path / "state").rglob("plan.json"))
    assert {
        file.relative_to(root).as_posix(): file.read_bytes() for file in root.rglob("*.py")
    } == sources


def test_cli_rename_allows_unrelated_nul_source(tmp_path: Path) -> None:
    root = tmp_path / "target"
    # The workspace copies this file, but Rope ignores backup paths ending in "~".
    write_sources(
        root,
        {
            "pkg/__init__.py": b"",
            "pkg/a.py": b"def foo():\n    return 1\n",
            "scratch~/unrelated.py": b"# \x00\n",
        },
    )

    result = run_python(
        tmp_path,
        "-m",
        "sem_refactor",
        "rename-symbol",
        "--root",
        str(root),
        "--json",
        *cli_options(_RENAME_ARGS),
    )

    assert result.returncode == 0, (result.stdout, result.stderr)
    assert json.loads(result.stdout)["ok"] is True

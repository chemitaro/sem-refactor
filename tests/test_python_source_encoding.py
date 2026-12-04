import ast
import hashlib
import io
import json
import os
import subprocess
import sys
import time
from codecs import BOM_UTF8
from pathlib import Path
from typing import Any, cast

import pytest
from test_python_backend import request_for

from sem_refactor.backends.python import movefile, movesymbol, protocol
from sem_refactor.backends.python.protocol import BackendError
from sem_refactor.backends.python.source import parse_module, try_parse_module
from sem_refactor.changeplan import ChangePlan, Edit, Move
from sem_refactor.state import load_plan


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
_MOVE_SYMBOL_ARGS = {"from": "pkg/a.py", "symbol": "foo", "to": "pkg/b.py"}
_MOVE_FILE_ARGS = {"from": "pkg/a.py", "to": "pkg/b.py"}
_NUL_CASES = (
    ("rename-symbol", _RENAME_ARGS, "pkg/a.py"),
    ("move-symbol", _MOVE_SYMBOL_ARGS, "consumer.py"),
    ("move-file", _MOVE_FILE_ARGS, "consumer.py"),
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


def preview_sources(
    work: Path, root: Path, operation: str, args: dict[str, str]
) -> tuple[ChangePlan, str, list[tuple[object, object]]]:
    result = run_python(
        work, "-m", "sem_refactor", operation, "--root", str(root), "--json", *cli_options(args)
    )
    assert result.returncode == 0, (result.stdout, result.stderr)
    response = json.loads(result.stdout)
    assert response["ok"] is True
    summary = response["result"]
    plan_id = cast(str, summary["plan_id"])
    warnings = [(warning["code"], warning.get("path")) for warning in summary["warnings"]]
    return load_plan(work / "state", plan_id).plan, plan_id, warnings


def write_bom_pair(work: Path, sources: dict[str, bytes]) -> tuple[Path, Path]:
    plain, marked = work / "plain", work / "marked"
    sources = {"pkg/__init__.py": b"", **sources}
    write_sources(plain, sources)
    write_sources(marked, {path: BOM_UTF8 + content for path, content in sources.items()})
    return plain, marked


def test_move_symbol_keeps_bom_after_import_preprocessing(tmp_path: Path) -> None:
    sources = {
        "pkg/a.py": b"def foo():\n    return 1\n",
        "pkg/b.py": b"from pkg.a import foo\nvalue = foo()\n",
        "consumer.py": b"from pkg.a import foo\nvalue = foo()\n",
    }
    plain, marked = write_bom_pair(tmp_path, sources)

    plain_plan, _, _ = preview_sources(tmp_path, plain, "move-symbol", _MOVE_SYMBOL_ARGS)
    marked_plan, _, _ = preview_sources(tmp_path, marked, "move-symbol", _MOVE_SYMBOL_ARGS)

    plain_edits = {edit.path: edit.new_content for edit in plain_plan.edits}
    assert plain_edits.keys() == sources.keys()
    assert plain_edits["consumer.py"] == "from pkg.b import foo\nvalue = foo()\n"
    assert {edit.path: edit.new_content for edit in marked_plan.edits} == {
        path: "\ufeff" + content for path, content in plain_edits.items()
    }


@pytest.mark.parametrize(
    ("operation", "args"),
    [
        ("rename-symbol", _RENAME_ARGS),
        ("move-file", _MOVE_FILE_ARGS),
        ("move-symbol", _MOVE_SYMBOL_ARGS),
    ],
    ids=["rename-symbol", "move-file", "move-symbol"],
)
def test_preview_with_bom_matches_preview_without_bom(
    tmp_path: Path, operation: str, args: dict[str, str]
) -> None:
    sources = {
        "pkg/a.py": b"def foo():\n    return 1\n",
        "direct.py": b"from pkg.a import foo\nvalue = foo()\n",
        "qualified.py": b"import pkg.a\nvalue = pkg.a.foo()\n",
        "stub.pyi": b"from pkg.a import foo\nvalue: int = foo()\n",
    }
    plain, marked = write_bom_pair(tmp_path, sources)

    plain_plan, _, plain_warnings = preview_sources(tmp_path, plain, operation, args)
    marked_plan, plan_id, marked_warnings = preview_sources(tmp_path, marked, operation, args)

    assert marked_warnings == plain_warnings
    assert {"direct.py", "qualified.py", "stub.pyi"} <= {edit.path for edit in plain_plan.edits}
    assert marked_plan.edits == tuple(
        Edit(edit.path, "\ufeff" + edit.new_content) for edit in plain_plan.edits
    )
    assert marked_plan.moves == plain_plan.moves
    assert marked_plan.creates == plain_plan.creates
    assert marked_plan.deletes == plain_plan.deletes
    if operation == "move-symbol":
        assert [create.path for create in marked_plan.creates] == ["pkg/b.py"]
    assert all(not create.content.startswith("\ufeff") for create in marked_plan.creates)

    if operation == "rename-symbol":
        result = run_python(
            tmp_path,
            "-m",
            "sem_refactor",
            "apply",
            "--root",
            str(marked),
            "--plan",
            plan_id,
            "--json",
        )
        assert result.returncode == 0, (result.stdout, result.stderr)
        assert json.loads(result.stdout)["ok"] is True
        for edit in marked_plan.edits:
            content = (marked / edit.path).read_bytes()
            assert content[:3] == BOM_UTF8
            assert content == edit.new_content.encode("utf-8")
        compiled = run_python(tmp_path, "-m", "compileall", "-q", str(marked))
        assert compiled.returncode == 0, (compiled.stdout, compiled.stderr)


def test_move_file_without_content_changes_uses_original_bom_hash(tmp_path: Path) -> None:
    root = tmp_path / "target"
    moved = BOM_UTF8 + b"def foo():\n    return 1\n"
    write_sources(
        root,
        {
            "pkg/__init__.py": b"",
            "pkg/a.py": moved,
            "unrelated.py": BOM_UTF8 + b"value = 42\n",
        },
    )

    plan, _, _ = preview_sources(tmp_path, root, "move-file", _MOVE_FILE_ARGS)

    assert plan.edits == ()
    assert plan.moves == (Move("pkg/a.py", "pkg/b.py"),)
    assert plan.creates == ()
    assert plan.deletes == ()
    assert plan.base_hashes == {"pkg/a.py": "sha256:" + hashlib.sha256(moved).hexdigest()}

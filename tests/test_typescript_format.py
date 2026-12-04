import shutil
from pathlib import Path

import pytest
from test_typescript_backend import FIXTURES
from test_typescript_symbol import move_symbol_request
from typescript_support import install_typescript, typescript_packages
from typescript_support import node as node_fixture

__all__ = ["node_fixture", "typescript_packages"]


@pytest.fixture
def format_root(
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
    typescript_packages: dict[str, Path],
    release: str,
) -> Path:
    temporary = tmp_path / "temp"
    temporary.mkdir()
    monkeypatch.setenv("TMPDIR", str(temporary))
    monkeypatch.setenv("SEM_REFACTOR_STATE_DIR", str(tmp_path / "state"))
    root = shutil.copytree(FIXTURES / "format", tmp_path / "project")
    install_typescript(root, typescript_packages[release])
    return root


@pytest.mark.parametrize("release", ["5.5", "5.9", "6.0"])
@pytest.mark.parametrize("indent", ["  ", "\t"], ids=["two-spaces", "tabs"])
def test_move_symbol_uses_source_indentation(
    node_fixture: str, format_root: Path, indent: str
) -> None:
    source = "src/lib/math.ts"
    if indent == "\t":
        math = format_root / source
        math.write_text(math.read_text(encoding="utf-8").replace("  ", "\t"), encoding="utf-8")
    destination = "src/lib/ops.ts"
    status, reply = move_symbol_request(
        node_fixture, format_root, source=source, symbol="mul", destination=destination
    )
    assert status == 0 and reply["ok"], reply.get("error")
    (created,) = reply["plan"]["creates"]
    assert created["path"] == destination
    assert created["content"].lstrip("\n") == (
        "export function mul(a: number, b: number): number {\n"
        f"{indent}if (a !== 0) {{\n"
        f"{indent * 2}if (b !== 0) {{\n"
        f"{indent * 3}return a * b;\n"
        f"{indent * 2}}}\n"
        f"{indent}}}\n\n"
        f"{indent}return 0;\n"
        "}\n"
    )


@pytest.mark.parametrize("release", ["5.5", "5.9", "6.0"])
def test_move_symbol_uses_editorconfig_indentation(node_fixture: str, format_root: Path) -> None:
    (format_root / ".editorconfig").write_text("[*.ts]\nindent_size = 2\n", encoding="utf-8")
    destination = "src/lib/config.ts"
    status, reply = move_symbol_request(
        node_fixture,
        format_root,
        source="src/lib/flat.ts",
        symbol="cfg",
        destination=destination,
    )
    assert status == 0 and reply["ok"], reply.get("error")
    (created,) = reply["plan"]["creates"]
    assert created["path"] == destination
    assert (
        created["content"].lstrip("\n")
        == "export const cfg = {\n  x: 1,\n  y: [\n    2,\n  ],\n};\n"
    )


@pytest.mark.parametrize("release", ["5.5", "5.9", "6.0"])
def test_move_symbol_preserves_default_format_without_indentation_hints(
    node_fixture: str, format_root: Path
) -> None:
    source, destination = "src/lib/flat.ts", "src/lib/destination.ts"
    status, reply = move_symbol_request(
        node_fixture, format_root, source=source, symbol="cfg", destination=destination
    )
    assert status == 0 and reply["ok"], reply.get("error")
    plan = reply["plan"]
    assert plan["creates"] == []
    assert {edit["path"]: edit["new_content"] for edit in plan["edits"]} == {
        source: "export const head = 1;\n\nexport const tail = 3;\n",
        destination: "export const destination = 4;\n"
        "export const cfg = {\n    x: 1,\n    y: [\n        2,\n    ],\n};\n",
    }

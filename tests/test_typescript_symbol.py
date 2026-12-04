import hashlib
import json
import os
import shutil
import subprocess
import time
from pathlib import Path
from typing import Any

import pytest
from test_preview import invoke
from test_typescript_backend import FIXTURES, backend_request, wrap_tsserver
from test_typescript_move import install_context_engine
from typescript_support import install_typescript, tree_snapshot, typescript_packages
from typescript_support import node as node_fixture

__all__ = ["node_fixture", "typescript_packages"]


@pytest.fixture
def symbol_root(
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
    typescript_packages: dict[str, Path],
    release: str,
) -> Path:
    temporary = tmp_path / "temp"
    temporary.mkdir()
    monkeypatch.setenv("TMPDIR", str(temporary))
    monkeypatch.setenv("SEM_REFACTOR_STATE_DIR", str(tmp_path / "state"))
    root = shutil.copytree(FIXTURES / "symbol", tmp_path / "project")
    install_typescript(root, typescript_packages[release])
    return root


def rename_preview(
    capsys: pytest.CaptureFixture[str], root: Path, *options: str
) -> tuple[int, dict[str, Any]]:
    return invoke(
        capsys,
        "rename-symbol",
        "--root",
        str(root),
        "--language",
        "typescript",
        "--file",
        "src/shapes.ts",
        "--symbol",
        "area",
        "--to",
        "surface",
        *options,
    )


def move_symbol_request(
    node: str,
    root: Path,
    *,
    source: str = "src/shapes.ts",
    symbol: str = "area",
    destination: str = "src/geometry.ts",
    started_at_ns: int | None = None,
) -> tuple[int, dict[str, Any]]:
    return backend_request(
        node,
        root,
        "move-symbol",
        args={"from": source, "symbol": symbol, "to": destination},
        started_at_ns=started_at_ns
        if started_at_ns is not None
        else time.time_ns() + 5_000_000_000,
    )


@pytest.mark.parametrize("release", ["5.1"])
def test_move_symbol_rejects_older_typescript_before_launch(
    node_fixture: str, symbol_root: Path, tmp_path: Path
) -> None:
    marker = tmp_path / "tsserver.json"
    wrap_tsserver(symbol_root, marker)
    status, reply = move_symbol_request(node_fixture, symbol_root)
    assert status == 1 and reply["error"]["code"] == "UNSUPPORTED_ENGINE", reply
    assert reply["error"]["details"] == {
        "reason": "move_symbol_version",
        "version": "5.1.6",
        "minimum": "5.5.0",
    }
    assert not marker.exists()


@pytest.mark.parametrize("release", ["6.0"])
def test_move_symbol_moves_a_named_export_with_default_in_a_comment(
    node_fixture: str, symbol_root: Path
) -> None:
    source = symbol_root / "src/shapes.ts"
    source.write_text(
        source.read_text(encoding="utf-8").replace(
            "export function area", "export /* default */ function area"
        ),
        encoding="utf-8",
    )
    status, reply = move_symbol_request(node_fixture, symbol_root)
    assert status == 0 and reply["ok"], reply.get("error")
    edits = {edit["path"]: edit["new_content"] for edit in reply["plan"]["edits"]}
    assert "function area(" not in edits["src/shapes.ts"]
    assert "function area(" in edits["src/geometry.ts"]
    assert 'from "./geometry"' in edits["src/index.ts"]


@pytest.mark.parametrize("release", ["6.0"])
def test_move_symbol_returns_new_file_contents_without_creating_it(
    node_fixture: str, symbol_root: Path
) -> None:
    destination = "src/circle.ts"
    status, reply = move_symbol_request(
        node_fixture, symbol_root, symbol="Circle", destination=destination
    )
    assert status == 0 and reply["ok"], reply.get("error")
    plan = reply["plan"]
    (created,) = plan["creates"]
    assert created["path"] == destination
    assert "export class Circle" in created["content"]
    assert destination not in plan["base_hashes"]
    assert not (symbol_root / destination).exists()


@pytest.mark.parametrize("release", ["6.0"])
@pytest.mark.parametrize("with_import", [False, True])
def test_move_symbol_rejects_each_unedited_reexport(
    node_fixture: str, symbol_root: Path, with_import: bool
) -> None:
    path = "src/reexport.ts"
    prefix = 'import { area as importedArea } from "./shapes";\n' if with_import else ""
    (symbol_root / path).write_text(prefix + 'export { area } from "./shapes";\n', encoding="utf-8")
    status, reply = move_symbol_request(node_fixture, symbol_root)
    assert status == 1 and reply["error"]["code"] == "UNSUPPORTED_TARGET", reply
    assert reply["error"]["details"] == {
        "reason": "reference_not_updated",
        "path": path,
        "line": 2 if with_import else 1,
    }


@pytest.mark.parametrize("release", ["6.0"])
def test_move_symbol_rejects_invalid_requests_before_launch(
    node_fixture: str, symbol_root: Path, tmp_path: Path
) -> None:
    marker = tmp_path / "tsserver.json"
    wrap_tsserver(symbol_root, marker)
    (symbol_root / "src/link.ts").symlink_to("shapes.ts")
    (symbol_root / "src/dest-link.ts").symlink_to("geometry.ts")
    (symbol_root / "src/directory.ts").mkdir()
    os.link(symbol_root / "src/shapes.ts", symbol_root / "src/hardlink.ts")

    def check(field: str, value: str, code: str, details: dict[str, str]) -> None:
        args = {"from": "src/shapes.ts", "symbol": "area", "to": "src/geometry.ts", field: value}
        status, reply = backend_request(node_fixture, symbol_root, "move-symbol", args=args)
        assert status == 1 and reply["error"]["code"] == code, (field, value, reply)
        assert reply["error"]["details"] == details

    for path in (
        str(symbol_root / "src/shapes.ts"),
        "src/../src/shapes.ts",
        "src/./shapes.ts",
        "src//shapes.ts",
        "src/shapes.txt",
        "src/shapes.d.ts",
    ):
        for field in ("from", "to"):
            check(field, path, "INVALID_REQUEST", {"field": field})
    for field in ("from", "to"):
        path = "node_modules/dep/file.ts"
        check(field, path, "UNSUPPORTED_TARGET", {"reason": "outside_project", "path": path})

    invalid = {
        "from": ["src/missing.ts", "src/link.ts"],
        "to": ["src/shapes.ts", "src/hardlink.ts", "src/dest-link.ts", "src/directory.ts"],
        "symbol": ["Circle.area", "1area"],
    }
    if (symbol_root / "src/Geometry.ts").exists():
        invalid["to"].append("src/Geometry.ts")
    for field, values in invalid.items():
        for value in values:
            check(field, value, "INVALID_REQUEST", {"field": field})
    path = "src/geometry.ts/inside.ts"
    check("to", path, "DESTINATION_EXISTS", {"path": path})
    assert not marker.exists()


@pytest.mark.parametrize("release", ["6.0"])
@pytest.mark.parametrize(
    ("symbol", "code", "details"),
    [
        ("absent", "SYMBOL_NOT_FOUND", {"symbol": "absent"}),
        ("PI", "UNSUPPORTED_TARGET", {"reason": "alias"}),
        ("describe", "UNSUPPORTED_TARGET", {"reason": "default_export"}),
        (
            "unit",
            "UNSUPPORTED_TARGET",
            {"reason": "multiple_declarations", "names": ["unit", "double"]},
        ),
    ],
)
def test_move_symbol_rejects_unsupported_declarations(
    node_fixture: str, symbol_root: Path, symbol: str, code: str, details: dict[str, Any]
) -> None:
    status, reply = move_symbol_request(node_fixture, symbol_root, symbol=symbol)
    assert status == 1 and reply["error"]["code"] == code, reply
    assert reply["error"]["details"] == details


@pytest.mark.parametrize("release", ["6.0"])
@pytest.mark.parametrize(
    ("contents", "kind"),
    [
        ("export const area = 1;\n", "const"),
        ('import { PI as area } from "./constants";\n', "alias"),
    ],
)
def test_move_symbol_rejects_a_matching_name_at_the_destination(
    node_fixture: str, symbol_root: Path, contents: str, kind: str
) -> None:
    path = "src/geometry.ts"
    (symbol_root / path).write_text(contents, encoding="utf-8")
    status, reply = move_symbol_request(node_fixture, symbol_root)
    assert status == 1 and reply["error"]["code"] == "DESTINATION_EXISTS", reply
    assert reply["error"]["details"] == {"path": path, "existing": {"kind": kind, "line": 1}}


@pytest.mark.parametrize("release", ["6.0"])
def test_move_symbol_rejects_a_destination_outside_the_selected_context(
    node_fixture: str, symbol_root: Path
) -> None:
    path = "test/shapes.test.ts"
    status, reply = move_symbol_request(node_fixture, symbol_root, destination=path)
    assert status == 1 and reply["error"]["code"] == "UNSUPPORTED_TARGET", reply
    assert reply["error"]["details"] == {
        "reason": "target_not_in_context",
        "tsconfig": "tsconfig.json",
        "path": path,
    }


@pytest.mark.parametrize("release", ["6.0"])
def test_move_symbol_rejects_a_source_outside_all_contexts(
    node_fixture: str, symbol_root: Path
) -> None:
    source = "excluded.ts"
    (symbol_root / source).write_text("export const area = 1;\n", encoding="utf-8")
    status, reply = move_symbol_request(node_fixture, symbol_root, source=source)
    assert status == 1 and reply["error"]["code"] == "UNSUPPORTED_TARGET", reply
    assert reply["error"]["details"] == {
        "reason": "file_not_in_context",
        "file": source,
        "tsconfigs": ["tsconfig.json", "tsconfig.test.json"],
    }


@pytest.mark.parametrize("release", ["6.0"])
def test_move_symbol_rejects_plugins_before_launch(
    node_fixture: str, symbol_root: Path, tmp_path: Path
) -> None:
    config = symbol_root / "tsconfig.json"
    settings = json.loads(config.read_bytes())
    settings["compilerOptions"]["plugins"] = [{"name": "probe-plugin"}]
    config.write_text(json.dumps(settings), encoding="utf-8")
    marker = tmp_path / "tsserver.json"
    wrap_tsserver(symbol_root, marker)
    status, reply = move_symbol_request(node_fixture, symbol_root)
    assert status == 1 and reply["error"]["code"] == "UNSUPPORTED_TARGET", reply
    assert reply["error"]["details"]["reason"] == "language_service_plugins"
    assert not marker.exists()


@pytest.mark.parametrize("release", ["6.0"])
def test_move_symbol_checks_ctime_after_planning(node_fixture: str, symbol_root: Path) -> None:
    source = symbol_root / "src/shapes.ts"
    before = source.stat()
    started = time.time_ns()
    with source.open("a", encoding="utf-8") as stream:
        stream.write("\n")
    os.utime(source, ns=(before.st_atime_ns, before.st_mtime_ns))
    status, reply = move_symbol_request(node_fixture, symbol_root, started_at_ns=started)
    assert status == 1 and reply["error"]["code"] == "BACKEND_RACE", reply
    assert reply["error"]["details"] == {"path": "src/shapes.ts"}
    status, reply = move_symbol_request(node_fixture, symbol_root)
    assert status == 0 and reply["ok"], reply


@pytest.mark.parametrize("release", ["6.0"])
@pytest.mark.parametrize(
    ("mode", "code", "details"),
    [
        ("new-file", "ENGINE_ERROR", {"reason": "unexpected_new_file", "path": "src/geometry.ts"}),
        ("incomplete-move", "ENGINE_ERROR", {"reason": "incomplete_move"}),
        ("not-applicable", "UNSUPPORTED_TARGET", {"reason": "move_not_applicable"}),
    ],
)
def test_move_symbol_rejects_invalid_engine_edits(
    node_fixture: str,
    symbol_root: Path,
    monkeypatch: pytest.MonkeyPatch,
    mode: str,
    code: str,
    details: dict[str, str],
) -> None:
    install_context_engine(symbol_root)
    monkeypatch.setenv("SEM_REFACTOR_TEST_CONTEXTS_MODE", mode)
    status, reply = move_symbol_request(node_fixture, symbol_root, destination="src/geometry.ts")
    assert status == 1 and reply["error"]["code"] == code, reply
    assert reply["error"]["details"] == details


@pytest.mark.parametrize(
    ("release", "version"), [("5.1", "5.1.6"), ("5.9", "5.9.3"), ("6.0", "6.0.3")]
)
def test_rename_across_contexts(
    capsys: pytest.CaptureFixture[str],
    node_fixture: str,
    symbol_root: Path,
    tmp_path: Path,
    version: str,
) -> None:
    marker = tmp_path / "tsserver.jsonl"
    wrap_tsserver(symbol_root, marker, append=True)
    before = tree_snapshot(symbol_root)
    status, reply = rename_preview(capsys, symbol_root)
    assert status == 0 and reply["ok"], reply
    preview = reply["result"]
    assert tree_snapshot(symbol_root) == before
    assert not list((tmp_path / "temp").glob("sem-refactor-ts-*"))
    processes = [json.loads(line) for line in marker.read_text(encoding="utf-8").splitlines()]
    assert len(processes) == 2
    for process in processes:
        with pytest.raises(ProcessLookupError):
            os.kill(process["pid"], 0)

    plan_id = preview["plan_id"]
    plan = json.loads((tmp_path / "state/plans" / plan_id / "plan.json").read_bytes())
    golden = FIXTURES / "expected/rename-contexts"
    expected = {
        file.relative_to(golden).as_posix(): file.read_bytes() for file in golden.rglob("*.ts")
    }
    assert plan["engine"] == {"name": "tsserver", "version": version}
    assert plan["leftover_patterns"] == ["area"]
    assert plan["creates"] == []
    assert plan["base_hashes"] == {path: f"sha256:{before[path][1]}" for path in expected}
    assert {edit["path"]: edit["new_content"].encode() for edit in plan["edits"]} == expected
    assert not any(warning["code"].startswith("TSCONFIG_") for warning in preview["warnings"])

    status, reply = invoke(capsys, "apply", "--root", str(symbol_root), "--plan", plan_id)
    assert status == 0 and reply["ok"], reply
    for path, contents in expected.items():
        assert (symbol_root / path).read_bytes() == contents
    assert tree_snapshot(symbol_root) == {
        **before,
        **{
            path: (before[path][0], hashlib.sha256(contents).hexdigest())
            for path, contents in expected.items()
        },
    }
    tsc = subprocess.run(
        [
            node_fixture,
            "node_modules/typescript/lib/tsc.js",
            "--noEmit",
            "-p",
            "tsconfig.test.json",
        ],
        cwd=symbol_root,
        capture_output=True,
        text=True,
        timeout=20,
    )
    assert tsc.returncode == 0, (tsc.stdout, tsc.stderr)


@pytest.mark.parametrize("release", ["6.0"])
def test_rename_can_select_only_the_standard_config(
    capsys: pytest.CaptureFixture[str], symbol_root: Path, tmp_path: Path
) -> None:
    test_file = symbol_root / "test/shapes.test.ts"
    before = test_file.read_bytes()
    status, reply = rename_preview(capsys, symbol_root, "--tsconfig", "tsconfig.json")
    assert status == 0 and reply["ok"], reply
    preview = reply["result"]
    assert [
        warning["path"]
        for warning in preview["warnings"]
        if warning["code"] == "TSCONFIG_NOT_SEARCHED"
    ] == ["tsconfig.test.json"]
    plan = json.loads((tmp_path / "state/plans" / preview["plan_id"] / "plan.json").read_bytes())
    assert [edit["path"] for edit in plan["edits"]] == [
        "src/app.ts",
        "src/index.ts",
        "src/shapes.ts",
    ]
    status, reply = invoke(
        capsys, "apply", "--root", str(symbol_root), "--plan", preview["plan_id"]
    )
    assert status == 0 and reply["ok"], reply
    assert test_file.read_bytes() == before


@pytest.mark.parametrize("release", ["6.0"])
def test_rename_conflicting_contexts_do_not_save_a_plan(
    capsys: pytest.CaptureFixture[str], symbol_root: Path, tmp_path: Path
) -> None:
    install_context_engine(symbol_root)
    status, reply = rename_preview(capsys, symbol_root)
    assert status == 3 and reply["error"]["code"] == "PLAN_CONFLICT", reply.get("error")
    (conflict,) = reply["error"]["details"]["conflicts"]
    assert conflict["path"] == "src/shapes.ts"
    assert conflict["backend"]["reason"] == "context_mismatch"
    contexts = conflict["backend"]["contexts"]
    assert [group["tsconfigs"] for group in contexts] == [["tsconfig.json"], ["tsconfig.test.json"]]
    assert contexts[0]["sha256"] != contexts[1]["sha256"]
    assert not list((tmp_path / "state/plans").glob("*"))

import hashlib
import json
import os
import shutil
import subprocess
from pathlib import Path
from typing import Any

import pytest
from test_preview import invoke
from test_typescript_backend import FIXTURES, wrap_tsserver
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

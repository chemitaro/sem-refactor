import json
import os
import shutil
import subprocess
import sys
from collections.abc import Mapping
from pathlib import Path
from typing import Any

import pytest
from readme_e2e_support import isolated_environment
from test_typescript_backend import FIXTURES, wrap_tsserver
from test_typescript_move import install_context_engine
from test_typescript_symbol import assert_tsservers_stopped
from typescript_support import install_typescript, tree_snapshot, typescript_packages
from typescript_support import node as node_fixture

__all__ = ["node_fixture", "typescript_packages"]

VERSIONS = ("5.5", "5.9", "6.0")
COMMON_FILES = {"shapes.ts", "geometry.ts"}


@pytest.fixture
def barrel_project(
    tmp_path: Path,
    node_fixture: str,
    typescript_packages: dict[str, Path],
    release: str,
) -> tuple[Path, dict[str, str]]:
    root = shutil.copytree(FIXTURES / "barrel", tmp_path / "project").resolve()
    install_typescript(root, typescript_packages[release])
    env = isolated_environment(tmp_path / "sandbox", FIXTURES.parents[2], os.environ)
    env["PATH"] = os.pathsep.join([str(Path(node_fixture).parent), env["PATH"]])
    return root, env


def use_sources(root: Path, *names: str) -> None:
    for source in (root / "src").glob("*.ts"):
        if source.name not in COMMON_FILES and source.name not in names:
            source.unlink()


def invoke_cli(root: Path, env: Mapping[str, str], *arguments: str) -> tuple[int, dict[str, Any]]:
    process = subprocess.run(
        [
            sys.executable,
            "-I",
            "-B",
            "-m",
            "sem_refactor",
            *arguments,
            "--root",
            str(root),
            "--json",
        ],
        env=env,
        capture_output=True,
        text=True,
        timeout=40,
    )
    return process.returncode, json.loads(process.stdout)


def preview(
    root: Path, env: Mapping[str, str], destination: str = "src/geometry.ts"
) -> tuple[int, dict[str, Any]]:
    return invoke_cli(
        root,
        env,
        "move-symbol",
        "--language",
        "typescript",
        "--from",
        "src/shapes.ts",
        "--symbol",
        "area",
        "--to",
        destination,
    )


@pytest.mark.parametrize("release", VERSIONS)
@pytest.mark.parametrize(("consumer", "code"), [("viaall.ts", 2305), ("nsall.ts", 2339)])
@pytest.mark.parametrize("destination", ["src/geometry.ts", "src/new/geometry.ts"])
def test_move_symbol_rejects_a_broken_barrel_reference(
    tmp_path: Path,
    barrel_project: tuple[Path, dict[str, str]],
    consumer: str,
    code: int,
    destination: str,
) -> None:
    root, env = barrel_project
    use_sources(root, "all.ts", consumer)
    marker = tmp_path / "tsserver.jsonl"
    wrap_tsserver(root, marker, append=True)
    before = tree_snapshot(root)

    status, reply = preview(root, env, destination)

    assert status == 3, reply
    assert reply["error"]["code"] == "MOVE_BREAKS_BARREL"
    details = reply["error"]["details"]
    assert details["path"] == f"src/{consumer}"
    assert details["line"] == 2
    assert details["code"] == code
    assert details["tsconfig"] == "tsconfig.json"
    assert details["message"]
    assert not list((Path(env["SEM_REFACTOR_STATE_DIR"]) / "plans").glob("*"))
    assert tree_snapshot(root) == before
    assert not list(Path(env["TMPDIR"]).glob("sem-refactor-ts-*"))
    assert_tsservers_stopped(marker)


def check_typescript(
    root: Path, env: Mapping[str, str], node: str
) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        [node, "node_modules/typescript/lib/tsc.js", "--noEmit"],
        cwd=root,
        env=env,
        capture_output=True,
        text=True,
        timeout=30,
    )


@pytest.mark.parametrize("release", VERSIONS)
@pytest.mark.parametrize("preexisting_error", [False, True])
def test_move_symbol_allows_a_barrel_that_also_exports_the_destination(
    node_fixture: str,
    barrel_project: tuple[Path, dict[str, str]],
    preexisting_error: bool,
) -> None:
    root, env = barrel_project
    use_sources(root, "both.ts", "viaboth.ts")
    before: subprocess.CompletedProcess[str] | None = None
    if preexisting_error:
        with (root / "src/viaboth.ts").open("a") as source:
            source.write("export const bad: string = 1;\n")
        before = check_typescript(root, env, node_fixture)
        assert before.returncode != 0 and "TS2322" in before.stdout

    status, reply = preview(root, env)
    assert status == 0 and reply["ok"], reply
    assert all(warning["code"] != "BARREL_NOT_VERIFIED" for warning in reply["result"]["warnings"])
    status, reply = invoke_cli(root, env, "apply", "--plan", reply["result"]["plan_id"])
    assert status == 0 and reply["ok"], reply

    after = check_typescript(root, env, node_fixture)
    if before is not None:
        assert after.returncode == before.returncode and after.stdout == before.stdout
    else:
        assert after.returncode == 0, (after.stdout, after.stderr)


@pytest.mark.parametrize("release", VERSIONS)
def test_move_symbol_direct_import_needs_only_the_planning_session(
    tmp_path: Path, barrel_project: tuple[Path, dict[str, str]]
) -> None:
    root, env = barrel_project
    use_sources(root, "direct.ts")
    marker = tmp_path / "tsserver.jsonl"
    wrap_tsserver(root, marker, append=True)

    status, reply = preview(root, env)

    assert status == 0 and reply["ok"], reply
    assert_tsservers_stopped(marker, expected_count=1)


@pytest.mark.parametrize("release", ["6.0"])
@pytest.mark.parametrize("mode", ["reject-diagnostics", "malformed-diagnostics"])
def test_move_symbol_warns_for_each_reference_file_when_diagnostics_are_unavailable(
    tmp_path: Path, barrel_project: tuple[Path, dict[str, str]], mode: str
) -> None:
    root, env = barrel_project
    use_sources(root, "all.ts", "nsall.ts", "viaall.ts")
    # Check that the same files across two contexts do not duplicate warnings.
    (root / "tsconfig.test.json").write_text('{"extends":"./tsconfig.json","include":["src"]}')
    env["SEM_REFACTOR_TEST_CONTEXTS_MODE"] = mode
    install_context_engine(root)
    marker = tmp_path / "tsserver.jsonl"
    wrap_tsserver(root, marker, append=True)
    before = tree_snapshot(root)

    status, reply = preview(root, env)

    assert status == 0 and reply["ok"], reply
    warnings = [
        warning["path"]
        for warning in reply["result"]["warnings"]
        if warning["code"] == "BARREL_NOT_VERIFIED"
    ]
    assert warnings == ["src/nsall.ts", "src/viaall.ts"]
    assert tree_snapshot(root) == before
    assert not list(Path(env["TMPDIR"]).glob("sem-refactor-ts-*"))
    assert_tsservers_stopped(marker, expected_count=4)

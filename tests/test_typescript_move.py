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
from test_typescript_backend import (
    FIXTURES,
    backend_request,
    configure_plugin_fixture,
    wrap_tsserver,
)
from typescript_support import install_typescript, tree_snapshot, typescript_packages
from typescript_support import node as node_fixture

__all__ = ["node_fixture", "typescript_packages"]


def move_request(
    node: str,
    root: Path,
    *,
    source: str = "src/util.ts",
    destination: str = "src/lib/util.ts",
    **values: object,
) -> tuple[int, dict[str, Any]]:
    return backend_request(
        node,
        root,
        "move-file",
        **{
            "args": {"from": source, "to": destination},
            "started_at_ns": time.time_ns() + 5_000_000_000,
            **values,
        },
    )


@pytest.fixture
def move_root(tmp_path: Path, release: str, typescript_packages: dict[str, Path]) -> Path:
    root = tmp_path / "project"
    (root / "src").mkdir(parents=True)
    (root / "test").mkdir()
    (root / "src/util.ts").write_text("export const util = 1;\n", encoding="utf-8")
    (root / "src/app.ts").write_text('import { util } from "./util";\n', encoding="utf-8")
    (root / "test/util.test.ts").write_text(
        'import { util } from "../src/util";\n', encoding="utf-8"
    )
    (root / "tsconfig.json").write_text('{"include":["src"]}', encoding="utf-8")
    (root / "tsconfig.test.json").write_text(
        '{"extends":"./tsconfig.json","include":["src","test"]}', encoding="utf-8"
    )
    install_typescript(root, typescript_packages[release])
    return root


@pytest.mark.parametrize("release", ["5.1", "5.9", "6.0"])
def test_move_searches_the_wrapped_test_config(
    node_fixture: str, move_root: Path, tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    temporary = tmp_path / "temp"
    temporary.mkdir()
    monkeypatch.setenv("TMPDIR", str(temporary))

    status, reply = move_request(node_fixture, move_root)
    assert status == 0 and reply["ok"] is True, reply
    assert {edit["path"]: edit["new_content"] for edit in reply["plan"]["edits"]} == {
        "src/app.ts": 'import { util } from "./lib/util";\n',
        "test/util.test.ts": 'import { util } from "../src/lib/util";\n',
    }
    assert any(
        warning["code"] == "TSCONFIG_NOT_UPDATED" and warning["path"] == "tsconfig.test.json"
        for warning in reply["plan"]["warnings"]
    )
    assert not list(temporary.glob("sem-refactor-ts-*"))

    status, reply = move_request(node_fixture, move_root, options={"tsconfigs": ["tsconfig.json"]})
    assert status == 0 and reply["ok"] is True, reply
    assert [edit["path"] for edit in reply["plan"]["edits"]] == ["src/app.ts"]
    assert reply["plan"]["warnings"] == [
        {
            "code": "TSCONFIG_NOT_SEARCHED",
            "message": "References from tsconfig.test.json were not searched",
            "path": "tsconfig.test.json",
        }
    ]
    assert not list(temporary.glob("sem-refactor-ts-*"))


def assert_move_error(
    result: tuple[int, dict[str, Any]], code: str, **details: str
) -> dict[str, Any]:
    status, reply = result
    assert status == 1 and reply["ok"] is False, reply
    error = reply["error"]
    assert error["code"] == code, error
    for key, value in details.items():
        assert error["details"][key] == value, error
    return error["details"]


@pytest.mark.parametrize("release", ["6.0"])
def test_invalid_moves_do_not_start_tsserver(
    node_fixture: str, move_root: Path, tmp_path: Path, capsys: pytest.CaptureFixture[str]
) -> None:
    marker = tmp_path / "tsserver.json"
    wrap_tsserver(move_root, marker)
    (move_root / "src/alias.ts").symlink_to("util.ts")
    (move_root / "src/empty").mkdir()

    cases = [
        ("src/util.ts", "src/app.ts", "DESTINATION_EXISTS", {"path": "src/app.ts"}),
        ("src/util.ts", "test", "DESTINATION_EXISTS", {"path": "test"}),
        (
            "src/util.ts",
            "src/app.ts/out.ts",
            "DESTINATION_EXISTS",
            {"path": "src/app.ts/out.ts"},
        ),
        ("src/missing.ts", "out.ts", "INVALID_REQUEST", {"field": "from"}),
        ("src/alias.ts", "out.ts", "INVALID_REQUEST", {"field": "from"}),
        ("src", "src/sub", "INVALID_REQUEST", {"field": "to"}),
        ("src/empty", "out", "UNSUPPORTED_TARGET", {"reason": "empty_directory"}),
    ]
    for source, destination, code, details in cases:
        assert_move_error(
            move_request(node_fixture, move_root, source=source, destination=destination),
            code,
            **details,
        )
        assert not marker.exists()

    status, reply = invoke(
        capsys,
        "move-file",
        "--root",
        str(move_root),
        "--from",
        "src/util.ts",
        "--to",
        "src/app.ts",
    )
    assert status == 3 and reply["error"]["code"] == "DESTINATION_EXISTS", reply
    assert not list((tmp_path / "state/plans").glob("*"))
    assert not marker.exists()


@pytest.mark.parametrize("release", ["6.0"])
@pytest.mark.parametrize("reason", ["language_service_plugins", "tsconfig_unverifiable"])
def test_move_stops_before_launch_if_an_unselected_config_is_unsafe(
    node_fixture: str,
    move_root: Path,
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
    reason: str,
) -> None:
    temporary = tmp_path / "temp"
    temporary.mkdir()
    monkeypatch.setenv("TMPDIR", str(temporary))
    pid = tmp_path / "tsserver.json"
    wrap_tsserver(move_root, pid)

    regular = move_root / "tsconfig.json"
    unselected = move_root / "tsconfig.other.json"
    plugin_marker = move_root / "marker"
    if reason == "language_service_plugins":
        original = regular.read_bytes()
        plugin_marker = configure_plugin_fixture(move_root, "direct")
        regular.rename(unselected)
        regular.write_bytes(original)
    else:
        unselected.write_text('{"include":["missing"]}', encoding="utf-8")

    details = assert_move_error(
        move_request(node_fixture, move_root, options={"tsconfigs": ["tsconfig.json"]}),
        "UNSUPPORTED_TARGET",
        reason=reason,
    )
    assert any(config["tsconfig"] == "tsconfig.other.json" for config in details["configs"])
    assert not pid.exists()
    assert not plugin_marker.exists()
    assert not list(temporary.glob("sem-refactor-ts-*"))


@pytest.mark.parametrize("release", ["5.9", "6.0"])
@pytest.mark.parametrize(
    "settings",
    [
        {"include": ["${configDir}/src", "${configDir}/test"]},
        {
            "include": ["src", "test"],
            "compilerOptions": {"paths": {"@/*": ["${configDir}/src/*"]}},
        },
    ],
    ids=["include", "paths"],
)
def test_move_rejects_unverifiable_wrapper_without_starting_tsserver(
    node_fixture: str,
    move_root: Path,
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
    settings: dict[str, object],
) -> None:
    temporary = tmp_path / "temp"
    temporary.mkdir()
    monkeypatch.setenv("TMPDIR", str(temporary))
    pid = tmp_path / "tsserver.json"
    wrap_tsserver(move_root, pid)
    (move_root / "tsconfig.test.json").write_text(json.dumps(settings), encoding="utf-8")
    details = assert_move_error(
        move_request(node_fixture, move_root),
        "UNSUPPORTED_TARGET",
        reason="tsconfig_context_mismatch",
        tsconfig="tsconfig.test.json",
    )
    assert details["key"]
    assert not pid.exists()
    assert not list(temporary.glob("sem-refactor-ts-*"))


def install_context_engine(root: Path) -> None:
    server = root / "node_modules/typescript/lib/tsserver.js"
    server.unlink()
    shutil.copyfile(FIXTURES / "engines/contexts.js", server)


@pytest.mark.parametrize("release", ["6.0"])
@pytest.mark.parametrize(
    ("mode", "reason"),
    [
        ("unexpected", "unexpected_project"),
        ("missing", "unexpected_project"),
        ("disabled", "language_service_disabled"),
        ("new-file", "unexpected_new_file"),
    ],
)
def test_move_stops_if_tsserver_cannot_use_the_requested_project(
    node_fixture: str,
    move_root: Path,
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
    mode: str,
    reason: str,
) -> None:
    temporary = tmp_path / "temp"
    temporary.mkdir()
    monkeypatch.setenv("TMPDIR", str(temporary))
    marker = tmp_path / "server-pids"
    monkeypatch.setenv("SEM_REFACTOR_TEST_CONTEXTS_MODE", mode)
    monkeypatch.setenv("SEM_REFACTOR_TEST_CONTEXTS_PIDFILE", str(marker))
    install_context_engine(move_root)

    details = assert_move_error(
        move_request(node_fixture, move_root), "ENGINE_ERROR", reason=reason
    )
    if reason == "unexpected_project":
        assert details["expected"] == str((move_root / "tsconfig.json").resolve())
        assert details["actual"] == (
            details["expected"] + ".other" if mode == "unexpected" else None
        )
    elif mode == "disabled":
        assert details["tsconfig"] == "tsconfig.json"

    (pid,) = marker.read_text(encoding="utf-8").splitlines()
    with pytest.raises(ProcessLookupError):
        os.kill(int(pid), 0)
    assert not list(temporary.glob("sem-refactor-ts-*"))


@pytest.mark.parametrize("release", ["6.0"])
@pytest.mark.parametrize(
    ("source", "changed_path"),
    [("src/alone.ts", "src/alone.ts"), ("src/util.ts", "src/app.ts")],
    ids=["move-only", "edit"],
)
def test_move_detects_changed_ctime_even_when_mtime_was_restored(
    node_fixture: str, move_root: Path, source: str, changed_path: str
) -> None:
    (move_root / "src/alone.ts").write_text("export const alone = 1;\n", encoding="utf-8")
    path = move_root / changed_path
    before = path.stat()
    started_at_ns = time.time_ns()
    path.write_bytes(path.read_bytes() + b"// changed\n")
    os.utime(path, ns=(before.st_atime_ns, before.st_mtime_ns))
    assert path.stat().st_mtime_ns == before.st_mtime_ns

    destination = f"src/lib/{Path(source).name}"
    options = {"tsconfigs": ["tsconfig.json"]}
    assert_move_error(
        move_request(
            node_fixture,
            move_root,
            source=source,
            destination=destination,
            options=options,
            started_at_ns=started_at_ns,
        ),
        "BACKEND_RACE",
        path=changed_path,
    )
    status, reply = move_request(
        node_fixture, move_root, source=source, destination=destination, options=options
    )
    assert status == 0 and reply["ok"] is True, reply
    assert changed_path in reply["plan"]["base_hashes"]
    assert (changed_path in {edit["path"] for edit in reply["plan"]["edits"]}) == (
        changed_path != source
    )


@pytest.mark.parametrize("release", ["5.1", "5.9", "6.0"])
def test_move_searches_config_with_implicit_include(
    node_fixture: str, move_root: Path, tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    temporary = tmp_path / "temp"
    temporary.mkdir()
    monkeypatch.setenv("TMPDIR", str(temporary))
    (move_root / "tsconfig.base.json").write_text(
        '{"compilerOptions":{"strict":true}}', encoding="utf-8"
    )
    (move_root / "extra.ts").write_text('import { util } from "./src/util";\n', encoding="utf-8")

    status, reply = move_request(node_fixture, move_root)
    assert status == 0 and reply["ok"] is True, reply
    assert {edit["path"]: edit["new_content"] for edit in reply["plan"]["edits"]} == {
        "extra.ts": 'import { util } from "./src/lib/util";\n',
        "src/app.ts": 'import { util } from "./lib/util";\n',
        "test/util.test.ts": 'import { util } from "../src/lib/util";\n',
    }
    assert not list(temporary.glob("sem-refactor-ts-*"))


RELEASES = [("5.1", "5.1.6"), ("5.9", "5.9.3"), ("6.0", "6.0.3")]
MOVE_PATHS = {
    "file": ("src/util.ts", "src/lib/util.ts"),
    "dir": ("src/feature", "src/components/feature"),
}


@pytest.fixture
def full_move_root(tmp_path: Path, release: str, typescript_packages: dict[str, Path]) -> Path:
    root = shutil.copytree(FIXTURES / "move", tmp_path / "project")
    install_typescript(root, typescript_packages[release])
    return root


def move_preview(
    capsys: pytest.CaptureFixture[str], root: Path, source: str, destination: str, *options: str
) -> tuple[int, dict[str, Any]]:
    return invoke(
        capsys, "move-file", "--root", str(root), "--from", source, "--to", destination, *options
    )


def saved_plan(tmp_path: Path, plan_id: str) -> dict[str, Any]:
    return json.loads((tmp_path / "state/plans" / plan_id / "plan.json").read_bytes())


@pytest.mark.parametrize(
    ("release", "version", "kind", "empty"),
    [(release, version, kind, False) for release, version in RELEASES for kind in MOVE_PATHS]
    + [("6.0", "6.0.3", "dir", True)],
)
def test_move_preview_apply_and_typecheck(
    capsys: pytest.CaptureFixture[str],
    node_fixture: str,
    full_move_root: Path,
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
    version: str,
    kind: str,
    empty: bool,
) -> None:
    root = full_move_root
    source, destination = MOVE_PATHS[kind]
    temporary = tmp_path / "temp"
    temporary.mkdir()
    monkeypatch.setenv("TMPDIR", str(temporary))
    marker = tmp_path / "tsserver.json"
    if kind == "dir":
        wrap_tsserver(root, marker)
    if empty:
        (root / source / "empty").mkdir()
    before = tree_snapshot(root)

    status, reply = move_preview(capsys, root, source, destination)
    assert status == 0 and reply["ok"] is True, reply
    preview = reply["result"]
    plan_id = preview["plan_id"]
    plan = saved_plan(tmp_path, plan_id)
    assert plan["engine"] == {"name": "tsserver", "version": version}
    assert tree_snapshot(root) == before
    assert not list(temporary.glob("sem-refactor-ts-*"))
    if kind == "dir":
        with pytest.raises(ProcessLookupError):
            os.kill(json.loads(marker.read_bytes())["pid"], 0)

    expected_moves = (
        [(source, destination)]
        if kind == "file"
        else [
            (f"{source}/{name}", f"{destination}/{name}")
            for name in ("index.ts", "logo.bin", "widget.ts")
        ]
    )
    assert plan["moves"] == [{"from": old, "to": new} for old, new in expected_moves]
    moved_sources = {old for old, _ in expected_moves}
    expected_edits = (
        ["src/app.ts", "src/index.ts", "src/util.ts", "test/util.test.ts"]
        if kind == "file"
        else ["src/app.ts", "src/index.ts"]
    )
    assert [edit["path"] for edit in plan["edits"]] == expected_edits
    pre_paths = {*expected_edits, *moved_sources}
    assert plan["base_hashes"] == {path: f"sha256:{before[path][1]}" for path in pre_paths}

    if empty:
        assert [
            warning["path"]
            for warning in preview["warnings"]
            if warning["code"] == "EMPTY_DIRECTORY_NOT_MOVED"
        ] == [f"{source}/empty"]
    if kind == "file" and version == "6.0.3":
        assert {
            (warning["path"], warning["line"], warning["text"])
            for warning in preview["warnings"]
            if warning["code"] == "LEFTOVER_REFERENCE"
        } == {("test/util.test.ts", 5, 'vi.mock("../src/util");')}

    status, reply = invoke(capsys, "apply", "--root", str(root), "--plan", plan_id)
    assert status == 0 and reply["ok"] is True, reply
    golden = FIXTURES / "expected" / f"move-{kind}"
    expected = {
        path.relative_to(golden).as_posix(): path.read_bytes()
        for path in golden.rglob("*")
        if path.is_file()
    }
    assert set(expected) == {*expected_edits, *(new for _, new in expected_moves)} - moved_sources
    for path, contents in expected.items():
        assert (root / path).read_bytes() == contents, path

    after = tree_snapshot(root)
    expected_files = {
        path: digest
        for path, (_, digest) in before.items()
        if digest is not None and path not in moved_sources
    }
    expected_files.update(
        {path: hashlib.sha256(contents).hexdigest() for path, contents in expected.items()}
    )
    assert {
        path: digest for path, (_, digest) in after.items() if digest is not None
    } == expected_files
    if empty:
        assert {path for path in after if path.startswith(f"{source}/")} == {f"{source}/empty"}
    else:
        assert source not in after

    tsc = subprocess.run(
        [
            node_fixture,
            str(root / "node_modules/typescript/lib/tsc.js"),
            "--noEmit",
            "-p",
            "tsconfig.test.json",
        ],
        cwd=root,
        capture_output=True,
        text=True,
        timeout=20,
    )
    assert tsc.returncode == 0, (tsc.stdout, tsc.stderr)


@pytest.mark.parametrize("release", ["6.0"])
@pytest.mark.parametrize("selection", ["default", "both", "main"])
def test_move_preview_selects_contexts_and_merges_identical_edits(
    capsys: pytest.CaptureFixture[str], full_move_root: Path, tmp_path: Path, selection: str
) -> None:
    options = {
        "default": (),
        "both": ("--tsconfig", "tsconfig.json", "--tsconfig", "tsconfig.test.json"),
        "main": ("--tsconfig", "tsconfig.json"),
    }[selection]
    status, reply = move_preview(capsys, full_move_root, *MOVE_PATHS["file"], *options)
    assert status == 0 and reply["ok"] is True, reply
    preview = reply["result"]
    plan = saved_plan(tmp_path, preview["plan_id"])
    edited_paths = [edit["path"] for edit in plan["edits"]]
    assert edited_paths.count("src/app.ts") == 1
    assert ("test/util.test.ts" in edited_paths) == (selection != "main")
    assert [
        warning["path"]
        for warning in preview["warnings"]
        if warning["code"] == "TSCONFIG_NOT_SEARCHED"
    ] == (["tsconfig.test.json"] if selection == "main" else [])


@pytest.mark.parametrize("release", ["6.0"])
def test_context_conflict_is_returned_without_saving_a_plan(
    capsys: pytest.CaptureFixture[str],
    full_move_root: Path,
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    install_context_engine(full_move_root)
    marker = tmp_path / "server-pids"
    monkeypatch.setenv("SEM_REFACTOR_TEST_CONTEXTS_PIDFILE", str(marker))
    status, reply = move_preview(capsys, full_move_root, *MOVE_PATHS["file"])
    assert status == 3 and reply["error"]["code"] == "PLAN_CONFLICT", reply
    (conflict,) = reply["error"]["details"]["conflicts"]
    assert conflict["path"] == "src/app.ts"
    assert conflict["backend"]["reason"] == "context_mismatch"
    contexts = conflict["backend"]["contexts"]
    assert [group["tsconfigs"] for group in contexts] == [["tsconfig.json"], ["tsconfig.test.json"]]
    assert contexts[0]["sha256"] != contexts[1]["sha256"]
    assert not list((tmp_path / "state/plans").glob("*"))
    pids = marker.read_text(encoding="utf-8").splitlines()
    assert len(pids) == 2
    for pid in pids:
        with pytest.raises(ProcessLookupError):
            os.kill(int(pid), 0)


@pytest.mark.parametrize("release", ["6.0"])
def test_mixed_context_is_rejected_without_saving_a_plan(
    capsys: pytest.CaptureFixture[str],
    full_move_root: Path,
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    temporary = tmp_path / "temp"
    temporary.mkdir()
    monkeypatch.setenv("TMPDIR", str(temporary))
    install_context_engine(full_move_root)
    monkeypatch.setenv("SEM_REFACTOR_TEST_CONTEXTS_MODE", "mixed")
    status, reply = move_preview(capsys, full_move_root, *MOVE_PATHS["file"])
    assert status != 0 and reply["error"]["code"] == "ENGINE_ERROR", reply
    details = reply["error"]["details"]
    assert details["reason"] == "context_mixed"
    assert details["tsconfig"] == "tsconfig.json"
    assert details["projects"] == [str(full_move_root / "extra/tsconfig.json")]
    assert not list((tmp_path / "state/plans").glob("*"))
    assert not list(temporary.glob("sem-refactor-ts-*"))

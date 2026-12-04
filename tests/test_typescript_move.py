import json
import os
import shutil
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
from typescript_support import install_typescript, typescript_packages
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

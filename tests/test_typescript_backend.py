import hashlib
import json
import os
import re
import shutil
import subprocess
import time
from pathlib import Path
from typing import Any

import pytest
import typescript_support
from test_preview import invoke
from typescript_support import install_typescript, tree_snapshot, typescript_packages
from typescript_support import node as node_fixture

from sem_refactor import backend

PROTOCOL = "sem-refactor.backend/v1"
SCRIPT = Path(backend.__file__).resolve().parent / "backends/typescript/backend.mjs"
__all__ = ["node_fixture", "typescript_packages"]
FIXTURES = Path(__file__).resolve().parent / "fixtures/typescript"


def backend_request(
    node: str, root: Path, operation: str, **values: object
) -> tuple[int, dict[str, Any]]:
    request: dict[str, object] = {
        "protocol": PROTOCOL,
        "operation": operation,
        "root": str(root.resolve()),
        "args": {},
        "options": {},
        "started_at_ns": 0,
        **values,
    }
    result = subprocess.run(
        [node, str(SCRIPT)], input=json.dumps(request), text=True, capture_output=True, timeout=15
    )
    return result.returncode, json.loads(result.stdout)


@pytest.fixture
def rename_root(tmp_path: Path, typescript_packages: dict[str, Path]) -> Path:
    root = shutil.copytree(FIXTURES / "rename", tmp_path / "project")
    install_typescript(root, typescript_packages["6.0"])
    return root


def rename_request(
    node: str,
    root: Path,
    *,
    file: str = "src/api.ts",
    symbol: str = "measure",
    new_name: str = "lengthOf",
    **values: object,
) -> tuple[int, dict[str, Any]]:
    request: dict[str, object] = {
        "args": {"file": file, "symbol": symbol, "new_name": new_name},
        "started_at_ns": time.time_ns() + 5_000_000_000,
        **values,
    }
    return backend_request(node, root, "rename-symbol", **request)


def test_rename_returns_cross_file_plan(node_fixture: str, rename_root: Path) -> None:
    status, reply = rename_request(node_fixture, rename_root)
    assert status == 0 and reply["ok"] is True
    plan = reply["plan"]
    assert plan["engine"] == {"name": "tsserver", "version": "6.0.3"}
    assert plan["leftover_patterns"] == ["measure"]
    assert plan["edits"] == [
        {
            "path": "src/api.ts",
            "new_content": "export function lengthOf(value: string): number {\n"
            "  return value.length;\n}\n",
        },
        {
            "path": "src/consumer.ts",
            "new_content": 'import { lengthOf } from "./api";\n\n'
            'export const measured = lengthOf("abc");\n',
        },
    ]
    assert plan["base_hashes"] == {
        edit["path"]: "sha256:"
        + hashlib.sha256((rename_root / edit["path"]).read_bytes()).hexdigest()
        for edit in plan["edits"]
    }


@pytest.mark.parametrize(
    ("release", "version"), [("5.1", "5.1.6"), ("5.9", "5.9.3"), ("6.0", "6.0.3")]
)
@pytest.mark.parametrize(
    ("case", "file", "symbol", "new_name"),
    [
        ("function", "library.ts", "calculate", "compute"),
        ("class", "library.ts", "Counter", "Meter"),
        ("method", "members.ts", "First.step", "advance"),
        ("accessors", "accessors.ts", "Quantity.amount", "total"),
    ],
)
def test_typescript_preview_apply_and_typecheck(
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
    capsys: pytest.CaptureFixture[str],
    node_fixture: str,
    typescript_packages: dict[str, Path],
    release: str,
    version: str,
    case: str,
    file: str,
    symbol: str,
    new_name: str,
) -> None:
    root = shutil.copytree(FIXTURES / "rename", tmp_path / "project")
    package = install_typescript(root, typescript_packages[release])
    state = tmp_path / "state"
    monkeypatch.setenv("SEM_REFACTOR_STATE_DIR", str(state))
    golden = FIXTURES / "expected" / case
    expected = {
        path.relative_to(golden).as_posix(): path.read_bytes()
        for path in sorted(golden.rglob("*.ts"))
    }
    assert expected
    before = tree_snapshot(root)

    status, reply = invoke(
        capsys,
        "rename-symbol",
        "--root",
        str(root),
        "--language",
        "typescript",
        "--file",
        f"src/{file}",
        "--symbol",
        symbol,
        "--to",
        new_name,
    )
    assert status == 0 and reply["ok"] is True, reply
    preview = reply["result"]
    plan_id = preview["plan_id"]
    plan = json.loads((state / "plans" / plan_id / "plan.json").read_bytes())
    assert plan["engine"] == {"name": "tsserver", "version": version}
    assert plan["base_hashes"] == {path: f"sha256:{before[path][1]}" for path in expected}
    assert plan["edits"] == [
        {"path": path, "new_content": contents.decode("utf-8")}
        for path, contents in expected.items()
    ]
    assert tree_snapshot(root) == before

    if case == "function" and release == "6.0":
        assert plan["leftover_patterns"] == ["calculate"]
        assert any(
            warning["code"] == "LEFTOVER_REFERENCE"
            and warning["path"] == "src/use-library.ts"
            and warning["text"] == 'export const explanation = "calculate and Counter";'
            for warning in preview["warnings"]
        )
        assert not any(
            warning["code"] == "TSCONFIG_NOT_SEARCHED" for warning in preview["warnings"]
        )

    status, reply = invoke(capsys, "apply", "--root", str(root), "--plan", plan_id)
    assert status == 0 and reply["ok"] is True, reply
    for path, contents in expected.items():
        assert (root / path).read_bytes() == contents
    after = {
        **before,
        **{
            path: (before[path][0], hashlib.sha256(contents).hexdigest())
            for path, contents in expected.items()
        },
    }
    assert tree_snapshot(root) == after

    tsc = subprocess.run(
        [node_fixture, str(package / "lib/tsc.js"), "--noEmit"],
        cwd=root,
        capture_output=True,
        text=True,
        timeout=20,
    )
    assert tsc.returncode == 0, (tsc.stdout, tsc.stderr)


def assert_rename_error(
    node: str, root: Path, code: str, reason: str | None = None, **arguments: str
) -> dict[str, Any]:
    status, reply = rename_request(node, root, **arguments)
    assert status == 1 and reply["ok"] is False, reply
    assert set(reply) == {"protocol", "ok", "error"}
    error = reply["error"]
    assert error["code"] == code, error
    if reason is not None:
        assert error["details"]["reason"] == reason, error
    return error["details"]


def test_rename_rejects_an_unexpected_suffix_from_tsserver(
    node_fixture: str, rename_root: Path
) -> None:
    (rename_root / "src/barrel.ts").write_text(
        'export { Counter } from "./library";\n', encoding="utf-8"
    )
    details = assert_rename_error(
        node_fixture,
        rename_root,
        "UNSUPPORTED_TARGET",
        "unexpected_rename_text",
        file="src/library.ts",
        symbol="Counter",
        new_name="Meter",
    )
    assert details == {
        "reason": "unexpected_rename_text",
        "path": "src/barrel.ts",
        "line": 1,
        "suffix_text": " as Counter",
    }


@pytest.mark.parametrize(
    ("file", "symbol", "code", "reason"),
    [
        ("src/api.ts", "absent", "SYMBOL_NOT_FOUND", None),
        ("src/api.ts", "Absent.same", "SYMBOL_NOT_FOUND", None),
        ("src/api.ts", "Owner.same", "SYMBOL_AMBIGUOUS", None),
        ("src/consumer.ts", "measure", "UNSUPPORTED_TARGET", "alias"),
        ("src/api.ts", "Owner.constructor", "UNSUPPORTED_TARGET", "constructor"),
        ("src/alias.ts", "measure", "INVALID_REQUEST", None),
        ("src/missing.ts", "measure", "INVALID_REQUEST", None),
        ("node_modules/pkg/index.d.ts", "External", "UNSUPPORTED_TARGET", "outside_project"),
    ],
)
def test_rename_symbol_rejects_unsupported_requests(
    node_fixture: str, rename_root: Path, file: str, symbol: str, code: str, reason: str | None
) -> None:
    api = rename_root / "src/api.ts"
    with api.open("a", encoding="utf-8") as stream:
        stream.write("\nexport class Owner {\n  static same() {}\n  same() {}\n}\n")
    (rename_root / "src/alias.ts").symlink_to(api)
    package = rename_root / "node_modules/pkg"
    package.mkdir()
    (package / "index.d.ts").write_text("export declare class External {}\n", encoding="utf-8")
    (rename_root / "tsconfig.json").write_text(
        '{"files":["src/api.ts","src/consumer.ts","node_modules/pkg/index.d.ts"]}', encoding="utf-8"
    )
    details = assert_rename_error(node_fixture, rename_root, code, reason, file=file, symbol=symbol)
    if code == "SYMBOL_AMBIGUOUS":
        assert details["candidates"] == [
            {"kind": "method", "kindModifiers": "static", "line": 6},
            {"kind": "method", "kindModifiers": "", "line": 7},
        ]
    if code == "INVALID_REQUEST":
        assert details["field"] == "file"


@pytest.mark.parametrize("name", ["1abc", "a-b", " ", "class", "await", "measure"])
def test_invalid_new_name(node_fixture: str, rename_root: Path, name: str) -> None:
    details = assert_rename_error(node_fixture, rename_root, "INVALID_REQUEST", new_name=name)
    assert details["field"] == "new_name"


@pytest.mark.parametrize(
    ("symbol", "new_name", "kind"),
    [
        ("measure", "taken", "function"),
        ("measure", "imported", "alias"),
        ("Owner.same", "local", "method"),
    ],
)
def test_rename_detects_name_conflicts(
    node_fixture: str, rename_root: Path, symbol: str, new_name: str, kind: str
) -> None:
    with (rename_root / "src/api.ts").open("a", encoding="utf-8") as stream:
        stream.write(
            "\nimport { measured as imported } from './consumer';\n"
            "function taken() {}\n"
            "class Owner { same() {} local() {} }\n"
        )
    details = assert_rename_error(
        node_fixture, rename_root, "NAME_CONFLICT", symbol=symbol, new_name=new_name
    )
    assert details["existing"]["kind"] == kind
    assert details["existing"]["line"] in {5, 6, 7}


def test_rename_conflict_does_not_save_plan(
    rename_root: Path,
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
    capsys: pytest.CaptureFixture[str],
) -> None:
    with (rename_root / "src/api.ts").open("a", encoding="utf-8") as stream:
        stream.write("\nfunction taken() {}\n")
    state = tmp_path / "state"
    monkeypatch.setenv("SEM_REFACTOR_STATE_DIR", str(state))
    status, reply = invoke(
        capsys,
        "rename-symbol",
        "--root",
        str(rename_root),
        "--language",
        "typescript",
        "--file",
        "src/api.ts",
        "--symbol",
        "measure",
        "--to",
        "taken",
    )
    assert status != 0 and reply["error"]["code"] == "NAME_CONFLICT"
    assert not list(state.rglob("plan.json"))


def test_rename_ignores_names_in_other_classes(node_fixture: str, rename_root: Path) -> None:
    source = rename_root / "src/api.ts"
    addition = (
        "\nclass Owner { before() {} }\n"
        "class Other { after() {} }\n"
        "new Owner().before();\n"
        "new Other().after();\n"
    )
    original = source.read_text(encoding="utf-8")
    source.write_text(original + addition, encoding="utf-8")
    status, reply = rename_request(
        node_fixture, rename_root, symbol="Owner.before", new_name="after"
    )
    assert status == 0 and reply["ok"] is True
    assert reply["plan"]["edits"] == [
        {"path": "src/api.ts", "new_content": original + addition.replace("before", "after")}
    ]


def test_rename_race_checks_ctime_even_when_mtime_was_restored(
    node_fixture: str, rename_root: Path
) -> None:
    consumer = rename_root / "src/consumer.ts"
    original = consumer.stat()
    started = time.time_ns()
    consumer.write_text(consumer.read_text(encoding="utf-8") + "// Changed\n", encoding="utf-8")
    os.utime(consumer, ns=(original.st_atime_ns, original.st_mtime_ns))
    assert consumer.stat().st_mtime_ns == original.st_mtime_ns
    status, reply = rename_request(node_fixture, rename_root, started_at_ns=started)
    assert status == 1 and reply["error"]["code"] == "BACKEND_RACE", reply
    assert reply["error"]["details"]["path"] == "src/consumer.ts"
    status, reply = rename_request(node_fixture, rename_root)
    assert status == 0 and reply["ok"] is True


def test_rename_rejects_non_utf8_references(node_fixture: str, rename_root: Path) -> None:
    consumer = rename_root / "src/consumer.ts"
    consumer.write_bytes(consumer.read_bytes() + b"// \xff\n")
    details = assert_rename_error(node_fixture, rename_root, "UNSUPPORTED_TARGET", "not_utf8")
    assert details["path"] == "src/consumer.ts"


def wrap_tsserver(root: Path, marker: Path, *, append: bool = False) -> None:
    server = root / "node_modules/typescript/lib/tsserver.js"
    original = server.with_name("original-tsserver.js")
    server.rename(original)
    write = "appendFileSync" if append else "writeFileSync"
    server.write_text(
        f"require('node:fs').{write}({json.dumps(str(marker))}, "
        "JSON.stringify({pid: process.pid, log: Object.hasOwn(process.env, 'TSS_LOG')}) + '\\n');\n"
        "require('./original-tsserver.js');\n",
        encoding="utf-8",
    )


@pytest.mark.parametrize("symbol", ["measure", "absent"])
def test_rename_waits_for_tsserver_exit(
    node_fixture: str,
    rename_root: Path,
    symbol: str,
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    marker = tmp_path / "tsserver.json"
    monkeypatch.setenv("TSS_LOG", f"-file {tmp_path / 'tsserver.log'} -level verbose")
    wrap_tsserver(rename_root, marker)
    status, reply = rename_request(node_fixture, rename_root, symbol=symbol)
    if symbol == "measure":
        assert status == 0 and reply["ok"] is True
    else:
        assert status == 1 and reply["error"]["code"] == "SYMBOL_NOT_FOUND"
    process = json.loads(marker.read_bytes())
    assert process["log"] is False
    assert not (tmp_path / "tsserver.log").exists()
    with pytest.raises(ProcessLookupError):
        os.kill(process["pid"], 0)


@pytest.mark.parametrize(
    ("engine_file", "expected", "reason"),
    [
        ("exits.js", "ENGINE_ERROR", "exited"),
        ("unsupported.js", "UNSUPPORTED_ENGINE", "unsupported_command"),
    ],
)
def test_rename_translates_tsserver_failures(
    node_fixture: str, rename_root: Path, engine_file: str, expected: str, reason: str
) -> None:
    server = rename_root / "node_modules/typescript/lib/tsserver.js"
    server.unlink()
    shutil.copyfile(FIXTURES / "engines" / engine_file, server)
    assert_rename_error(node_fixture, rename_root, expected, reason)


@pytest.mark.parametrize(
    ("mode", "reason"),
    [
        ("direct", "language_service_plugins"),
        ("extends", "language_service_plugins"),
        ("references", "language_service_plugins"),
        ("single_quotes", "tsconfig_unverifiable"),
        ("no_inputs", "tsconfig_unverifiable"),
        ("mixed", "language_service_plugins"),
        ("no_config", "no_tsconfig"),
    ],
)
def test_rename_preflight_does_not_launch_tsserver(
    node_fixture: str, rename_root: Path, mode: str, reason: str, tmp_path: Path
) -> None:
    marker = tmp_path / "tsserver.json"
    wrap_tsserver(rename_root, marker)
    plugin_marker = rename_root / "marker"
    if mode == "no_config":
        (rename_root / "tsconfig.json").unlink()
        (rename_root / "tsconfig.test.json").unlink()
    else:
        plugin_marker = configure_plugin_fixture(rename_root, "direct" if mode == "mixed" else mode)
        if mode == "mixed":
            (rename_root / "tsconfig.other.json").write_text(
                '{"include":["missing"]}', encoding="utf-8"
            )
    details = assert_rename_error(node_fixture, rename_root, "UNSUPPORTED_TARGET", reason)
    if mode != "no_config":
        assert details["configs"]
        if mode == "mixed":
            assert sorted(config["verified"] for config in details["configs"]) == [False, True]
    assert not marker.exists()
    assert not plugin_marker.exists()


@pytest.mark.parametrize("missing_standard", [True, False], ids=["missing", "outside_include"])
def test_rename_rejects_files_absent_from_every_context(
    node_fixture: str,
    rename_root: Path,
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
    missing_standard: bool,
) -> None:
    monkeypatch.setenv("TMPDIR", str(tmp_path))
    if missing_standard:
        (rename_root / "tsconfig.json").unlink()
        file = "src/api.ts"
        configs = ["tsconfig.test.json"]
    else:
        file = "ignored.ts"
        (rename_root / file).write_text("export const measure = 1;\n", encoding="utf-8")
        configs = ["tsconfig.json", "tsconfig.test.json"]
    details = assert_rename_error(
        node_fixture, rename_root, "UNSUPPORTED_TARGET", "file_not_in_context", file=file
    )
    assert details == {"reason": "file_not_in_context", "file": file, "tsconfigs": configs}


def test_rename_does_not_load_the_plugin_in_a_linked_standard_config(
    node_fixture: str, rename_root: Path, tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    monkeypatch.setenv("TMPDIR", str(tmp_path))
    plugin_marker = configure_plugin_fixture(rename_root, "direct")
    standard = rename_root / "src/tsconfig.json"
    base = standard.with_name("base.json")
    base.write_text(
        '{"compilerOptions":{"plugins":[{"name":"probe-plugin"}]},"files":["api.ts"]}',
        encoding="utf-8",
    )
    standard.symlink_to(base.name)
    (rename_root / "tsconfig.json").write_text('{"include":["src"]}', encoding="utf-8")
    status, reply = rename_request(node_fixture, rename_root)
    assert status == 0 and reply["ok"], reply
    assert not plugin_marker.exists()


@pytest.mark.parametrize(
    ("scenario", "reason"),
    [
        ("none", "not_found"),
        ("ancestor", "outside_root"),
        ("5.0.4", "version"),
        ("7.0.2", "version"),
        ("no_server", "tsserver_missing"),
    ],
)
def test_rename_preflight_rejects_unusable_engines(
    tmp_path: Path, node_fixture: str, scenario: str, reason: str
) -> None:
    root = shutil.copytree(FIXTURES / "rename", tmp_path / "project")
    marker = tmp_path / "started"
    install_fake_engine(root, marker, scenario)
    assert_rename_error(node_fixture, root, "UNSUPPORTED_ENGINE", reason)
    assert not marker.exists()


def test_doctor_reports_target_typescript_without_writing(
    tmp_path: Path,
    node_fixture: str,
    typescript_packages: dict[str, Path],
    monkeypatch: pytest.MonkeyPatch,
    capsys: pytest.CaptureFixture[str],
) -> None:
    root = tmp_path / "project"
    root.mkdir()
    (root / "tsconfig.json").write_text('{"files": ["a.ts"]}', encoding="utf-8")
    (root / "a.ts").write_text("export const a = 1;\n", encoding="utf-8")
    install_typescript(root, typescript_packages["6.0"])
    before = tree_snapshot(root)

    status, result = backend_request(node_fixture, root, "doctor")
    assert status == 0 and result["ok"] is True
    assert set(result) == {"protocol", "ok", "checks"}
    checks = result["checks"]
    assert [check["id"] for check in checks] == ["node", "tsserver", "tsconfig", "tsconfig_plugins"]
    assert all(
        check["status"] == "ok" and check["message"] and "hint" not in check for check in checks
    )
    assert checks[1]["message"] == "node_modules/typescript/lib/tsserver.js (TypeScript 6.0.3)"
    assert checks[2]["message"] == "tsconfig.json"

    monkeypatch.setenv("SEM_REFACTOR_STATE_DIR", str(tmp_path / "state"))
    status, result = invoke(capsys, "doctor", "--root", str(root), "--language", "typescript")
    assert status == 0 and result["ok"] is True
    assert [check["id"] for check in result["result"]["checks"][-4:]] == [
        "node",
        "tsserver",
        "tsconfig",
        "tsconfig_plugins",
    ]
    assert tree_snapshot(root) == before


def test_unreadable_directory_does_not_block_other_configurations(
    node_fixture: str, rename_root: Path
) -> None:
    unreadable = rename_root / "unreadable"
    unreadable.mkdir()
    (unreadable / "tsconfig.json").write_text("{}", encoding="utf-8")
    unreadable.chmod(0)
    try:
        try:
            list(unreadable.iterdir())
        except PermissionError:
            pass
        else:
            pytest.skip("the test user can still read a mode 000 directory")

        status, reply = backend_request(node_fixture, rename_root, "doctor")
        assert status == 0 and reply["ok"] is True, reply
        config = next(check for check in reply["checks"] if check["id"] == "tsconfig")
        assert config["status"] == "ok" and "tsconfig.json" in config["message"]
        assert "unreadable" not in config["message"]

        status, reply = rename_request(node_fixture, rename_root)
        assert status == 0 and reply["ok"] is True, reply
    finally:
        unreadable.chmod(0o700)


@pytest.mark.parametrize(
    ("scenario", "reason"),
    [
        ("none", "not_found"),
        ("ancestor", "outside_root"),
        ("5.0.4", "version"),
        ("7.0.2", "version"),
        ("no_server", "tsserver_missing"),
    ],
)
def test_doctor_explains_unusable_engines(
    tmp_path: Path, node_fixture: str, scenario: str, reason: str
) -> None:
    root = tmp_path / "target"
    root.mkdir()
    marker = tmp_path / "started"
    install_fake_engine(root, marker, scenario)
    status, reply = backend_request(node_fixture, root, "doctor")
    assert status == 0 and reply["ok"] is True
    engine, config, plugins = reply["checks"][1:]
    assert engine["status"] == "error" and reason in engine["message"] and engine["hint"]
    assert config["status"] == "warning" and config["hint"]
    assert plugins["status"] == "warning" and plugins["hint"]
    assert not marker.exists()


def install_fake_engine(root: Path, marker: Path, scenario: str) -> None:
    if scenario != "none":
        package = (root.parent if scenario == "ancestor" else root) / "node_modules/typescript"
        (package / "lib").mkdir(parents=True)
        version = "6.0.3" if scenario in {"ancestor", "no_server"} else scenario
        (package / "package.json").write_text(
            json.dumps({"name": "typescript", "version": version}), encoding="utf-8"
        )
        if scenario != "no_server":
            (package / "lib/tsserver.js").write_text(
                f"require('node:fs').writeFileSync({json.dumps(str(marker))}, 'started');",
                encoding="utf-8",
            )


def configure_plugin_fixture(root: Path, mode: str) -> Path:
    if mode == "invalid_utf8":
        (root / "tsconfig.json").write_bytes(b"\xff")
        return root / "marker"
    plugin = root / "node_modules/probe-plugin"
    plugin.mkdir(parents=True)
    marker = root / "marker"
    (plugin / "index.js").write_text(
        f"require('node:fs').writeFileSync({json.dumps(str(marker))}, 'loaded');"
        "module.exports = () => ({create: info => info.languageService});",
        encoding="utf-8",
    )
    declaration = {"compilerOptions": {"plugins": [{"name": "probe-plugin"}]}}
    (root / "a.ts").write_text("export const sample = 1;\n", encoding="utf-8")
    config: dict[str, object] = {"files": ["a.ts"]}
    if mode in {"direct", "empty"}:
        config.update(declaration)
        if mode == "empty":
            config = {**declaration, "include": ["missing"]}
    elif mode in {"extends", "bad_extends", "bad_escaped_extends", "single_quotes"}:
        (root / "base.json").write_text(json.dumps(declaration), encoding="utf-8")
        config["extends"] = "./base.json"
        if mode.startswith("bad_"):
            config["compilerOptions"] = {"unknownCompilerOption": True}
    elif mode in {"references", "bad_references"}:
        referenced = root.parent / "referenced"
        referenced.mkdir()
        (referenced / "ref.ts").write_text("export const ref = 1;\n", encoding="utf-8")
        (referenced / "tsconfig.json").write_text(
            json.dumps({**declaration, "files": ["ref.ts"]}), encoding="utf-8"
        )
        config["references"] = [{"path": "../referenced"}]
        if mode == "bad_references":
            config["compilerOptions"] = {"unknownCompilerOption": True}
    text = json.dumps(config)
    if mode == "bad_escaped_extends":
        text = text.replace('"extends"', r'"ext\u0065nds"')
    elif mode == "single_quotes":
        text = text.replace('"', "'")
    elif mode == "no_inputs":
        text = '{"include":["missing"]}'
    (root / "tsconfig.json").write_text(text, encoding="utf-8")
    return marker


@pytest.mark.parametrize(
    ("mode", "detail"),
    [
        ("direct", "tsconfig.json: probe-plugin"),
        ("extends", "tsconfig.json: probe-plugin"),
        ("references", "../referenced/tsconfig.json: probe-plugin"),
        ("empty", "TS18003"),
        ("bad_extends", "TS5023"),
        ("bad_escaped_extends", "TS5023"),
        ("single_quotes", "TS1327"),
        ("no_inputs", "TS18003"),
        ("bad_references", "TS5023"),
        ("invalid_utf8", "showConfig"),
    ],
)
def test_doctor_warns_about_plugins_and_unverifiable_configs(
    tmp_path: Path, node_fixture: str, typescript_packages: dict[str, Path], mode: str, detail: str
) -> None:
    root = tmp_path / "target"
    root.mkdir()
    install_typescript(root, typescript_packages["6.0"])
    marker = configure_plugin_fixture(root, mode)
    status, reply = backend_request(node_fixture, root, "doctor")
    assert status == 0 and reply["ok"] is True
    warning = reply["checks"][-1]
    assert warning["id"] == "tsconfig_plugins" and warning["status"] == "warning"
    assert detail in f"{warning['message']} {warning['hint']}"
    assert not marker.exists()


@pytest.mark.parametrize("ci", ["", "1"])
@pytest.mark.parametrize("dependency", ["node", "typescript"])
def test_missing_test_dependencies(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, ci: str, dependency: str
) -> None:
    monkeypatch.setenv("CI", ci)
    expected = pytest.fail.Exception if ci else pytest.skip.Exception
    if dependency == "node":
        monkeypatch.setenv("PATH", str(tmp_path))
        with pytest.raises(expected, match="Node.js"):
            typescript_support.require_node()
    else:
        monkeypatch.setattr(typescript_support, "TYPESCRIPT_DIR", tmp_path)
        with pytest.raises(expected, match="TypeScript 6.0"):
            typescript_support.require_typescript("6.0")


def test_backend_rejects_invalid_utf8(node_fixture: str) -> None:
    result = subprocess.run(
        [node_fixture, str(SCRIPT)], input=b"\xff", capture_output=True, timeout=10
    )
    assert result.returncode == 1
    response = json.loads(result.stdout)
    assert set(response) == {"protocol", "ok", "error"}
    assert response["protocol"] == PROTOCOL
    assert response["ok"] is False
    assert response["error"]["code"] == "INVALID_REQUEST"


def test_backend_bundle_only_imports_node_builtins() -> None:
    source = SCRIPT.read_text(encoding="utf-8")
    imports = re.findall(
        r"""\b(?:import\s+(?:[^;\n]+?\s+from\s+)?|(?:import|require)\s*\(\s*)["']([^"']+)""",
        source,
    )
    assert imports
    assert all(specifier.startswith("node:") for specifier in imports)


def test_move_symbol_is_not_implemented(tmp_path: Path, node_fixture: str) -> None:
    request = {
        "protocol": PROTOCOL,
        "operation": "move-symbol",
        "root": str(tmp_path.resolve()),
        "args": {"from": "a.ts", "symbol": "f", "to": "b.ts"},
        "options": {},
        "started_at_ns": 1777777777777777777,
    }
    result = subprocess.run(
        [node_fixture, str(SCRIPT)],
        input=json.dumps(request),
        text=True,
        capture_output=True,
        timeout=10,
    )
    assert result.returncode == 1
    response = json.loads(result.stdout)
    assert set(response) == {"protocol", "ok", "error"}
    assert response["protocol"] == PROTOCOL
    assert response["ok"] is False
    assert response["error"]["code"] == "UNSUPPORTED_TARGET"
    assert response["error"]["details"] == {"reason": "not_implemented"}

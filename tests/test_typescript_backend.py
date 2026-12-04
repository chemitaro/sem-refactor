import json
import re
import subprocess
from pathlib import Path
from typing import Any

import pytest
import typescript_support
from test_preview import invoke
from typescript_support import install_typescript, typescript_packages
from typescript_support import node as node_fixture

from sem_refactor import backend

PROTOCOL = "sem-refactor.backend/v1"
SCRIPT = Path(backend.__file__).resolve().parent / "backends/typescript/backend.mjs"
__all__ = ["node_fixture", "typescript_packages"]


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


def tree_snapshot(root: Path) -> dict[str, tuple[int, bytes | None]]:
    return {
        path.relative_to(root).as_posix(): (
            path.stat().st_mode,
            path.read_bytes() if path.is_file() else None,
        )
        for path in root.rglob("*")
    }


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
    if scenario != "none":
        package = (tmp_path if scenario == "ancestor" else root) / "node_modules/typescript"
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
    status, reply = backend_request(node_fixture, root, "doctor")
    assert status == 0 and reply["ok"] is True
    engine, config, plugins = reply["checks"][1:]
    assert engine["status"] == "error" and reason in engine["message"] and engine["hint"]
    assert config["status"] == "warning" and config["hint"]
    assert plugins["status"] == "warning" and plugins["hint"]
    assert not marker.exists()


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


@pytest.mark.parametrize(
    ("operation", "args"),
    [
        ("move-file", {"from": "a.ts", "to": "b.ts"}),
        ("move-symbol", {"from": "a.ts", "symbol": "f", "to": "b.ts"}),
    ],
)
def test_moves_are_not_implemented(
    tmp_path: Path, operation: str, args: dict[str, str], node_fixture: str
) -> None:
    request = {
        "protocol": PROTOCOL,
        "operation": operation,
        "root": str(tmp_path.resolve()),
        "args": args,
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

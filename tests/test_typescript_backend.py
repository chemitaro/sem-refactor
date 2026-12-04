import json
import re
import subprocess
from pathlib import Path

import pytest
import typescript_support
from typescript_support import node as node_fixture

from sem_refactor import backend

PROTOCOL = "sem-refactor.backend/v1"
SCRIPT = Path(backend.__file__).resolve().parent / "backends/typescript/backend.mjs"
__all__ = ["node_fixture"]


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

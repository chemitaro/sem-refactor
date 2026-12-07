import hashlib
import json
import os
import subprocess
from pathlib import Path
from typing import cast
from unittest.mock import patch

import pytest
from test_preview import install_fake, invoke, isolated_git_environment
from test_state import payload

from sem_refactor.preview import preview


def hashes(root: Path, *paths: str) -> dict[str, str]:
    return {
        path: "sha256:" + hashlib.sha256((root / path).read_bytes()).hexdigest() for path in paths
    }


@pytest.mark.parametrize(
    ("content", "patterns", "matches"),
    [
        ("foo_bar\nmyfoo\n$foo2\n", ["foo"], []),
        ("foo(foo)\nx.foo\nreturn foo", ["foo"], [(1, "foo"), (2, "foo"), (3, "foo")]),
        ("pkg.mod2\npkg.mod.sub\n", ["pkg.mod"], [(2, "pkg.mod")]),
        ("path/older\nprefix/pkg/module\n", ["/old", "pkg/mod"], [(1, "/old"), (2, "pkg/mod")]),
        ("prefix-x\nprefix-x2\n", ["-x"], [(1, "-x")]),
        pytest.param(
            "pkg[.]old\npkg\\.old\npkg\\\\.old\npkg[.]old[.]sub\n",
            ["pkg.old"],
            [(1, "pkg.old"), (2, "pkg.old"), (3, "pkg.old"), (4, "pkg.old")],
            id="escaped-dots",
        ),
        pytest.param(
            "pkg[.]older\nmypkg[.]old\npkg_old\n",
            ["pkg.old"],
            [],
            id="escaped-dot-boundaries",
        ),
    ],
)
def test_preview_leftover_pattern_boundaries(
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
    content: str,
    patterns: list[str],
    matches: list[tuple[int, str]],
) -> None:
    root = tmp_path / "target"
    root.mkdir()
    (root / "subject.py").write_bytes(b"foo\n")
    install_fake(
        tmp_path,
        monkeypatch,
        payload(
            edits=[{"path": "subject.py", "new_content": content}],
            base_hashes=hashes(root, "subject.py"),
            leftover_patterns=patterns,
        ),
    )
    with patch.dict(os.environ, isolated_git_environment(tmp_path), clear=True):
        result = preview(
            operation="rename-symbol",
            root=root,
            args_raw={"file": "subject.py", "symbol": "foo", "new_name": "foo_bar"},
            language_explicit="python",
            options_raw={},
            timeout=5,
            env={"SEM_REFACTOR_STATE_DIR": str(tmp_path / "state")},
        )
    warnings = cast(list[dict[str, object]], result["warnings"])
    assert [
        (warning["code"], warning["path"], warning["line"], warning["pattern"])
        for warning in warnings
    ] == [("LEFTOVER_REFERENCE", "subject.py", line, pattern) for line, pattern in matches]


@pytest.mark.parametrize("worktree", [False, True])
def test_preview_finds_leftovers_in_post_apply_files(
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
    capsys: pytest.CaptureFixture[str],
    worktree: bool,
) -> None:
    root = tmp_path / "target"
    root.mkdir()
    write = {
        "actual/a.py": b"retired\n",
        "move.py": b" move-only ",
        "edit_move.py": b"retired\n",
        "delete.py": b"retired\n",
        "tracked.txt": b"clean\n\r  old module\x0c" + b"x" * 210 + b"\r\n",
        "untracked.txt": b"  old  \r\n",
        "binary.txt": b"old\xff",
        "large.txt": b"old" + b"x" * 1048576,
        "node_modules/ignored.txt": b"old\n",
        "vendor/external.txt": b"old\n",
    }
    for path, data in write.items():
        file = root / path
        file.parent.mkdir(parents=True, exist_ok=True)
        file.write_bytes(data)
    (root / "alias").symlink_to(root / "actual", target_is_directory=True)
    (root / "link.txt").symlink_to(root / "tracked.txt")
    if worktree:
        subprocess.run(["git", "init", "-q", str(root)], check=True)
        (root / ".git/info/exclude").write_text("node_modules/\n")
        subprocess.run(
            ["git", "-C", str(root), "add", "--", "tracked.txt", "vendor/external.txt"], check=True
        )
    (root / "vendor").rename(tmp_path / "external")
    (root / "vendor").symlink_to(tmp_path / "external", target_is_directory=True)

    backend_warning = {"code": "BACKEND_NOTE", "message": "backend warning"}
    plan = payload(
        edits=[
            {"path": "alias/a.py", "new_content": "edited"},
            {"path": "edit_move.py", "new_content": "move-only"},
        ],
        moves=[
            {"from": "move.py", "to": "moved.py"},
            {"from": "edit_move.py", "to": "moved_edit.py"},
        ],
        deletes=[{"path": "delete.py"}],
        creates=[
            {"path": "created.py", "content": "old\n"},
            {"path": "large_new.py", "content": "é" * 524288 + "old"},
        ],
        base_hashes=hashes(root, "alias/a.py", "move.py", "edit_move.py", "delete.py"),
        warnings=[backend_warning],
        leftover_patterns=["", "module", "old", "edited", "move-only", "retired", "old"],
    )
    install_fake(tmp_path, monkeypatch, plan)
    status, envelope = invoke(
        capsys,
        "rename-symbol",
        "--root",
        str(root),
        "--file",
        "actual/a.py",
        "--symbol",
        "old",
        "--to",
        "new",
    )
    assert status == 0, envelope
    result = envelope["result"]
    warnings = result["warnings"]
    assert warnings[0] == backend_warning
    assert [(p["path"], p["line"], p["pattern"]) for p in warnings[1:]] == [
        ("actual/a.py", 1, "edited"),
        ("created.py", 1, "old"),
        ("moved.py", 1, "move-only"),
        ("moved_edit.py", 1, "move-only"),
        ("tracked.txt", 2, "module"),
        ("tracked.txt", 2, "old"),
        ("untracked.txt", 1, "old"),
    ]
    assert warnings[5] == {
        "code": "LEFTOVER_REFERENCE",
        "message": "Old reference 'module' remains",
        "path": "tracked.txt",
        "line": 2,
        "pattern": "module",
        "text": ("old module\x0c" + "x" * 210)[:200],
    }
    assert result["warnings_truncated"] == 0
    saved = json.loads(Path(result["diff_path"]).with_name("plan.json").read_bytes())
    assert saved["summary"]["warnings"] == warnings
    assert saved["warnings"] == plan["warnings"]
    assert (root / "actual" / "a.py").read_bytes() == write["actual/a.py"]
    assert (root / "move.py").exists() and not (root / "moved.py").exists()
    assert not (root / "created.py").exists()


def test_preview_counts_all_leftovers_before_truncating(
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
    capsys: pytest.CaptureFixture[str],
) -> None:
    root = tmp_path / "target"
    root.mkdir()
    (root / "a.py").write_text("old\n" * 23)
    install_fake(tmp_path, monkeypatch, payload(leftover_patterns=["old"]))
    status, envelope = invoke(
        capsys,
        "rename-symbol",
        "--root",
        str(root),
        "--file",
        "a.py",
        "--symbol",
        "old",
        "--to",
        "new",
    )
    assert status == 0, envelope
    result = envelope["result"]
    assert [warning["line"] for warning in result["warnings"]] == list(range(1, 21))
    assert result["warnings_truncated"] == 3


@pytest.mark.parametrize("patterns", [["old"], ["", ""]])
def test_git_listing_failure_reports_only_when_search_needed(
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
    capsys: pytest.CaptureFixture[str],
    patterns: list[str],
) -> None:
    root = tmp_path / "target"
    root.mkdir()
    subprocess.run(["git", "init", "-q", str(root)], check=True)
    (root / "a.py").write_bytes(b"old\n")
    args = (
        "rename-symbol",
        "--root",
        str(root),
        "--file",
        "a.py",
        "--symbol",
        "old",
        "--to",
        "new",
    )
    install_fake(
        tmp_path,
        monkeypatch,
        payload(leftover_patterns=patterns, creates=[{"path": "b.py", "content": "old"}]),
    )
    monkeypatch.setenv("PATH", str(tmp_path))
    status, envelope = invoke(capsys, *args)
    assert status == 0, envelope
    warnings = envelope["result"]["warnings"]
    assert warnings == (
        [
            {
                "code": "LEFTOVER_SCAN_UNAVAILABLE",
                "message": "Could not list target files; leftover references were not searched",
            }
        ]
        if "old" in patterns
        else []
    )


def test_preview_matches_case_alias_on_case_insensitive_filesystem(
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
    capsys: pytest.CaptureFixture[str],
) -> None:
    root = tmp_path / "target"
    root.mkdir()
    (root / "Actual.py").write_bytes(b"old\n")
    if not (root / "actual.py").exists():
        pytest.skip("Filesystem distinguishes path case")
    install_fake(
        tmp_path,
        monkeypatch,
        payload(
            edits=[{"path": "actual.py", "new_content": "remaining\n"}],
            base_hashes=hashes(root, "actual.py"),
            leftover_patterns=["old", "remaining"],
        ),
    )
    status, envelope = invoke(
        capsys,
        "rename-symbol",
        "--root",
        str(root),
        "--file",
        "Actual.py",
        "--symbol",
        "old",
        "--to",
        "new",
    )

    assert status == 0, envelope
    warnings = envelope["result"]["warnings"]
    assert [(warning["path"], warning["pattern"]) for warning in warnings] == [
        ("Actual.py", "remaining"),
    ]

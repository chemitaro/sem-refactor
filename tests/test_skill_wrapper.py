import os
import re
import subprocess
from pathlib import Path

import pytest

from sem_refactor.errors import ERROR_EXIT_CODES

ROOT = Path(__file__).resolve().parents[1]
SKILL = ROOT / "skills/semantic-refactoring"
WRAPPER = SKILL / "scripts/sem-refactor"
SYSTEM_PATH = "/usr/bin:/bin"


def test_skill_documents_the_verified_workflow() -> None:
    document = (SKILL / "SKILL.md").read_text(encoding="utf-8")
    assert len(document.splitlines()) <= 150
    header = re.match(r"\A---\n(.*?)\n---\n", document, re.S)
    assert header is not None
    assert re.search(r"^name: semantic-refactoring$", header[1], re.M)
    assert re.search(r"^description:[ \t]+\S", header[1], re.M)

    workflow = document.split("\n## Workflow\n", 1)[1].split("\n## ", 1)[0]
    steps = (
        r"(?<![\w-])move-file\b",
        r"`diff_path`",
        r"\bapply --root\b",
        r"`(?:pyright|tsc --noEmit)`",
        r"\brg -n\b",
    )
    positions: list[int] = []
    for step in steps:
        match = re.search(step, workflow)
        assert match is not None, step
        positions.append(match.start())
    assert positions == sorted(positions)

    codes = set(re.findall(r"`([A-Z][A-Z_]{3,})`", document))
    assert codes <= ERROR_EXIT_CODES.keys() | {
        "LEFTOVER_REFERENCE",
        "LEFTOVER_SCAN_UNAVAILABLE",
        "COMMENT_REMOVED",
    }
    for term in (
        "import_module",
        "mock.patch",
        "import.meta.glob",
        "vi.mock",
        "exports",
        "tsconfig",
    ):
        assert term in document
    for path in (ROOT / "skills").rglob("*"):
        if path.is_file():
            assert not any(
                prefix in path.read_bytes() for prefix in (b"/Users/", b"/Volumes/", b"/home/")
            )


@pytest.mark.parametrize("via_shell", [True, False])
def test_wrapper_forwards_arguments_and_process_results(tmp_path: Path, via_shell: bool) -> None:
    backend = tmp_path / "sem-refactor"
    backend.write_text("#!/bin/sh\nprintf '%s\\n' \"$@\"\nprintf 'diagnostic\\n' >&2\nexit 7\n")
    backend.chmod(0o755)
    alias = tmp_path / "wrapper alias"
    alias.symlink_to(WRAPPER.parent, target_is_directory=True)
    path = os.pathsep.join((str(WRAPPER.parent), str(alias), str(tmp_path), SYSTEM_PATH))
    command = ["/bin/sh", str(WRAPPER)] if via_shell else [str(WRAPPER)]
    result = subprocess.run(
        [*command, "with space", "", "--json"],
        env={**os.environ, "PATH": path},
        capture_output=True,
        text=True,
        timeout=5,
    )
    assert result.returncode == 7, result.stderr
    assert result.stdout == "with space\n\n--json\n"
    assert result.stderr == "diagnostic\n"


@pytest.mark.parametrize("include_wrapper", [False, True])
def test_wrapper_reports_missing_command(tmp_path: Path, include_wrapper: bool) -> None:
    alias = tmp_path / "alias"
    alias.symlink_to(WRAPPER.parent, target_is_directory=True)
    path = f"{WRAPPER.parent}:{alias}:{SYSTEM_PATH}" if include_wrapper else SYSTEM_PATH
    result = subprocess.run(
        [str(WRAPPER)], env={**os.environ, "PATH": path}, capture_output=True, text=True, timeout=5
    )
    assert result.returncode == 127
    assert result.stdout == ""
    assert "uv tool install git+https://github.com/chemitaro/sem-refactor" in result.stderr


def test_wrapper_is_executable_in_the_git_index() -> None:
    staged = subprocess.run(
        ["git", "ls-files", "--stage", "--", str(WRAPPER.relative_to(ROOT))],
        cwd=ROOT,
        check=True,
        capture_output=True,
        text=True,
    )
    assert staged.stdout.split()[0:1] == ["100755"]

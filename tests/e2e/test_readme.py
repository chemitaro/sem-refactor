"""Run the README against an external installation of committed HEAD.

The installation excludes uncommitted source changes. The shell blocks are
read from the README in the working tree.
"""

import hashlib
import json
import os
import shlex
import shutil
import subprocess
from collections.abc import Iterable, Iterator, Mapping
from pathlib import Path

import pytest
from readme_blocks import INSTALL_URL, extract_blocks
from readme_e2e_support import isolated_environment, require_tools, run_block
from typescript_support import tree_snapshot

if os.environ.get("SEM_REFACTOR_E2E") != "1":
    pytest.skip("Set SEM_REFACTOR_E2E=1 to run external installation", allow_module_level=True)

ROOT = Path(__file__).resolve().parents[2]
EXPECTED = ROOT / "tests/fixtures/e2e"
SKILL = Path("semantic-refactoring")
HOME_PATHS = (
    Path(".agents/skills") / SKILL,
    Path(".claude/skills") / SKILL,
    Path("sem-refactor-demo"),
)


def git(root: Path, env: Mapping[str, str], *args: str) -> str:
    return subprocess.run(
        ["git", *args],
        cwd=root,
        env=env,
        check=True,
        capture_output=True,
        text=True,
        timeout=60,
    ).stdout


def home_path_snapshot(path: Path) -> tuple[str | None, object]:
    link = os.readlink(path) if path.is_symlink() else None
    if path.is_dir():
        return link, tree_snapshot(path.resolve())
    if path.is_file():
        return link, path.read_bytes()
    return link, None


@pytest.fixture(scope="session")
def real_home() -> Path:
    # Session fixtures run before the function-scoped HOME override in conftest.py.
    return Path.home()


@pytest.fixture
def environment(tmp_path: Path, real_home: Path) -> Iterator[dict[str, str]]:
    env = isolated_environment(tmp_path / "readme", ROOT, os.environ)
    require_tools(env["PATH"])
    status = git(ROOT, env, "status", "--porcelain")
    original_home = {path: home_path_snapshot(real_home / path) for path in HOME_PATHS}
    yield env
    assert git(ROOT, env, "status", "--porcelain") == status
    assert {path: home_path_snapshot(real_home / path) for path in HOME_PATHS} == original_home


def assert_install(env: Mapping[str, str]) -> None:
    executable = shutil.which("sem-refactor", path=env["PATH"])
    assert executable is not None
    assert Path(executable).parent.resolve() == Path(env["UV_TOOL_BIN_DIR"]).resolve()
    tool_dir = Path(env["UV_TOOL_DIR"])
    for path in (
        "sem_refactor/backends/typescript/backend.mjs",
        "sem_refactor/_skill/semantic-refactoring/SKILL.md",
    ):
        assert any(file.is_file() for file in tool_dir.rglob(path)), f"Missing installed {path}"


def assert_skill(home: Path) -> None:
    installed = home / ".agents/skills" / SKILL
    linked = home / ".claude/skills" / SKILL
    assert linked.is_symlink()
    assert linked.resolve() == installed.resolve()
    assert (installed / "SKILL.md").read_bytes() == (linked / "SKILL.md").read_bytes()


def assert_doctor(stdout: str, language: str) -> None:
    report = json.loads(stdout)
    assert report["schema"] == "sem-refactor.cli/v1", report
    assert report["command"] == "doctor", report
    assert report["ok"] is True, report
    checks = [
        check for check in report["result"]["checks"] if check["language"] in (None, language)
    ]
    assert {check["language"] for check in checks} == {None, language}, report
    assert all(check["status"] != "error" for check in checks), checks


def ignored_paths(root: Path, env: Mapping[str, str]) -> list[str]:
    return [
        line
        for line in git(root, env, "status", "--porcelain", "--ignored").splitlines()
        if line.startswith("!! ")
    ]


def hashes(root: Path, paths: Iterable[str]) -> dict[str, str]:
    return {path: hashlib.sha256((root / path).read_bytes()).hexdigest() for path in paths}


def test_readme(environment: dict[str, str]) -> None:
    blocks = extract_blocks((ROOT / "README.md").read_text(encoding="utf-8"))
    revision = git(ROOT, environment, "rev-parse", "HEAD").strip()
    url = shlex.quote(f"git+{ROOT.as_uri()}@{revision}")
    install = blocks["install"].replace(INSTALL_URL, url, 1)
    run_block("install", install, environment)
    assert_install(environment)

    home = Path(environment["HOME"])
    state = Path(environment["SEM_REFACTOR_STATE_DIR"])
    run_block("skill", blocks["skill"], environment)
    assert_skill(home)

    for language in ("python", "typescript"):
        root = home / "sem-refactor-demo" / language
        setup, doctor, refactor, verify = (
            f"{language}-{step}" for step in ("setup", "doctor", "refactor", "verify")
        )
        run_block(setup, blocks[setup], environment)
        ignored_before = ignored_paths(root, environment)
        assert_doctor(run_block(doctor, blocks[doctor], environment), language)
        plans_before = set(state.glob("plans/*/plan.json"))
        run_block(refactor, blocks[refactor], environment)

        listed = git(
            root, environment, "ls-files", "-z", "--cached", "--others", "--exclude-standard"
        )
        actual = hashes(root, filter(None, listed.split("\0")))
        fixture = EXPECTED / language
        expected = hashes(
            fixture,
            (file.relative_to(fixture).as_posix() for file in fixture.rglob("*") if file.is_file()),
        )
        assert actual == expected, f"{language} fixture mismatch at {root}"
        assert ignored_paths(root, environment) == ignored_before
        plans_after = set(state.glob("plans/*/plan.json"))
        assert any(plan.is_file() for plan in plans_after - plans_before)
        run_block(verify, blocks[verify], environment)

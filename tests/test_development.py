import subprocess
import tomllib
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def test_development_workflow() -> None:
    config = tomllib.loads((ROOT / "pyproject.toml").read_text(encoding="utf-8"))
    assert config["project"]["dependencies"] == ["rope>=1.15,<2"]
    assert {dep.split(">=")[0] for dep in config["dependency-groups"]["dev"]} == {
        "ruff",
        "pyright",
        "pytest",
    }
    workflow = ROOT / ".github/workflows/ci.yml"
    assert workflow.is_file()
    ci = workflow.read_text(encoding="utf-8")
    for expected in (
        "pull_request:",
        "branches: [main]",
        "ubuntu-latest",
        "macos-latest",
        '"3.11"',
        '"3.14"',
        "uv sync --locked",
        "uv run ruff check",
        "uv run ruff format --check",
        "uv run pyright",
        "uv run pytest",
        "git diff --check",
    ):
        assert expected in ci
    readme = (ROOT / "README.md").read_text(encoding="utf-8")
    assert "\n## 開発\n" in readme
    assert subprocess.run(["sem-refactor", "--help"], capture_output=True).returncode == 0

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
        "actions/setup-node@",
        "node-version: 24",
        "pnpm/action-setup@",
        "package_json_file: backends/typescript/package.json",
        "pnpm install --frozen-lockfile",
        "pnpm run check",
        "pnpm run build",
        "git diff --exit-code -- src/sem_refactor/backends/typescript/backend.mjs",
        "uv build --wheel",
    ):
        assert expected in ci
    readme = (ROOT / "README.md").read_text(encoding="utf-8")
    assert "\n## 開発\n" in readme
    for expected in (
        "Node.js 20",
        "pnpm install --frozen-lockfile",
        "pnpm run check",
        "pnpm run build",
    ):
        assert expected in readme
    assert subprocess.run(["sem-refactor", "--help"], capture_output=True).returncode == 0


def test_readme_e2e_ci_job() -> None:
    ci = (ROOT / ".github/workflows/ci.yml").read_text(encoding="utf-8")
    _, heading, tail = ci.partition("\n  e2e:\n")
    assert heading
    job_lines: list[str] = []
    for line in tail.splitlines():
        if line and not line.startswith("    "):
            break
        job_lines.append(line)
    job = "\n".join(job_lines)
    for expected in (
        "ubuntu-latest",
        "macos-latest",
        "uv run pytest tests/e2e -v",
        'SEM_REFACTOR_E2E: "1"',
    ):
        assert expected in job

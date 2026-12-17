import re
import subprocess
from pathlib import Path

import pytest
from readme_blocks import BLOCK_NAMES, INSTALL_URL, extract_blocks

from sem_refactor.backend import REASON_HINTS
from sem_refactor.errors import ERROR_EXIT_CODES

ROOT = Path(__file__).resolve().parents[1]
SAMPLE_BLOCKS = {"install": f"uv tool install {INSTALL_URL}"}
SAMPLE_BLOCKS.update({name: f"echo {name}" for name in BLOCK_NAMES[1:]})
SAMPLE_README = "\n".join(
    f"<!-- e2e:{name} -->\n```sh\n{command}\n```\n" for name, command in SAMPLE_BLOCKS.items()
)


def test_extract_readme_blocks() -> None:
    assert list(extract_blocks(SAMPLE_README).items()) == list(SAMPLE_BLOCKS.items())


@pytest.mark.parametrize(
    ("readme", "error"),
    [
        (SAMPLE_README.replace("<!-- e2e:skill -->\n", ""), "block order"),
        (SAMPLE_README + "<!-- e2e:skill -->\n```sh\necho skill\n```\n", "block order"),
        (
            SAMPLE_README.replace("<!-- e2e:skill -->", "<!-- e2e:python-setup -->", 1).replace(
                "<!-- e2e:python-setup -->\n```sh\necho python-setup",
                "<!-- e2e:skill -->\n```sh\necho python-setup",
            ),
            "block order",
        ),
        (SAMPLE_README.replace("```sh", "```bash", 1), "closed sh fence"),
        (SAMPLE_README.replace("\n```\n", "\n", 1), "closed sh fence"),
        (SAMPLE_README.replace(INSTALL_URL, ""), "exactly once"),
        (SAMPLE_README + INSTALL_URL, "exactly once"),
        (SAMPLE_README.replace(INSTALL_URL, "") + INSTALL_URL, "exactly once"),
    ],
    ids=(
        "missing",
        "duplicate",
        "reordered",
        "non-sh",
        "unclosed",
        "no-url",
        "two-urls",
        "outside",
    ),
)
def test_invalid_readme_blocks(readme: str, error: str) -> None:
    with pytest.raises(ValueError, match=error):
        extract_blocks(readme)


SCOPE_TERMS = (
    "5.5",
    "5.1",
    "UNSUPPORTED_ENGINE",
    "Node.js 20",
    "TypeScript 7",
    "namespace package",
    ".pyi",
    "__init__.py",
    "UNSURE_REFERENCE",
    "PLAN_CONFLICT",
    "export default",
    "export *",
    "NFKC",
    "BOM",
    "MOVE_BREAKS_BARREL",
    "BARREL_NOT_VERIFIED",
    "--timeout",
    "advisory lock",
)


def test_readme_describes_python_nul_and_bom_behavior() -> None:
    readme = (ROOT / "README.md").read_text(encoding="utf-8")
    limitations = readme.split("\n## Supported scope and known limitations\n", 1)[1]
    python_scope = limitations.split("\n### Python\n", 1)[1].split("\n### TypeScript\n", 1)[0]
    scope = " ".join(python_scope.split())
    assert "`ENGINE_ERROR` on Python 3.11" not in scope
    assert "strip a UTF-8 BOM" not in scope
    nul_behavior = (
        "A Python source file containing NUL bytes is refused with "
        "`UNSUPPORTED_SYNTAX` when the operation needs to parse it."
    )
    assert nul_behavior in scope
    assert "A UTF-8 BOM at the start of a Python file is kept in rewritten content." in scope


def test_readme_quick_start() -> None:
    readme = (ROOT / "README.md").read_text(encoding="utf-8")
    blocks = extract_blocks(readme)
    assert "uv tool install" in blocks["install"]
    assert "sem-refactor install-skill" in blocks["skill"]
    assert "~/.claude/skills/semantic-refactoring" in blocks["skill"]
    for language in ("python", "typescript"):
        assert "sem-refactor doctor" in blocks[f"{language}-doctor"]
        for operation in ("rename-symbol", "move-file", "move-symbol", "apply"):
            assert f"sem-refactor {operation}" in blocks[f"{language}-refactor"]
    assert "python3 -m compileall" in blocks["python-verify"]
    assert "tsc --noEmit" in blocks["typescript-verify"]
    for term in (
        "Python 3.11",
        "uv",
        "Git",
        "jq",
        "Node.js 20",
        "npm",
        "plan_id",
        "diff_path",
        "warnings",
    ):
        assert term in readme
    assert "\n## 開発\n" in readme


def test_readme_supported_scope() -> None:
    readme = (ROOT / "README.md").read_text(encoding="utf-8")
    _, heading, tail = readme.partition("\n## Supported scope and known limitations\n")
    assert heading
    scope = tail.partition("\n## ")[0]
    for term in SCOPE_TERMS:
        assert term in scope
    assert "100 seconds" not in scope
    assert "can break even when the preview succeeds" not in scope
    assert "limited coverage for multiline imports" not in scope


def test_readme_agent_skill_explains_how_to_preserve_an_existing_installation() -> None:
    readme = (ROOT / "README.md").read_text(encoding="utf-8")
    _, heading, tail = readme.partition("\n## Agent Skill\n")
    assert heading
    section = tail.partition("\n## ")[0]
    blocks = extract_blocks(readme)
    assert tuple(blocks) == BLOCK_NAMES
    assert blocks["skill"] == (
        "sem-refactor install-skill\n"
        "mkdir -p ~/.claude/skills\n"
        "ln -sfn ~/.agents/skills/semantic-refactoring ~/.claude/skills/semantic-refactoring"
    )
    assert "ls -ld ~/.claude/skills/semantic-refactoring" in section
    assert "mv " in section
    assert "ln -sfn" in section


def _section(text: str, heading: str) -> str:
    _, found, tail = text.partition(f"\n{heading}\n")
    assert found, heading
    return tail.partition("\n## ")[0]


@pytest.mark.parametrize(
    ("path", "heading"),
    [
        ("README.md", "## Troubleshooting"),
        ("skills/semantic-refactoring/SKILL.md", "## Reading errors"),
    ],
)
def test_docs_explain_backup_corrupt(path: str, heading: str) -> None:
    section = _section((ROOT / path).read_text(encoding="utf-8"), heading)
    rows = [
        line for line in section.splitlines() if line.startswith("|") and "`BACKUP_CORRUPT`" in line
    ]
    assert len(rows) == 1
    for word in ("backup_dir", "unrestored", "git status"):
        assert word in rows[0]


def test_docs_have_no_machine_specific_paths() -> None:
    paths = [ROOT / "README.md", ROOT / "docs/reference.md"]
    paths.extend((ROOT / "skills/semantic-refactoring").rglob("*"))
    paths.extend((ROOT / "tests/fixtures/e2e").rglob("*"))
    for path in paths:
        if path.is_file():
            contents = path.read_bytes()
            for prefix in (b"/Users/", b"/Volumes/", b"/home/"):
                assert prefix not in contents, f"{path.relative_to(ROOT)} contains {prefix!r}"


def test_reference_matches_cli_help_and_errors() -> None:
    path = ROOT / "docs/reference.md"
    assert path.is_file()
    reference = path.read_text(encoding="utf-8")
    sections = dict(
        re.findall(r"^### ([a-z-]+)\n(.*?)(?=^#{2,3} |\Z)", reference, re.MULTILINE | re.DOTALL)
    )
    help_result = subprocess.run(
        ["sem-refactor", "--help"], check=True, capture_output=True, text=True
    )
    command_list = re.search(r"^\s+\{([a-z,-]+)\}", help_result.stdout, re.MULTILINE)
    assert command_list is not None
    assert set(sections) == set(command_list[1].split(","))
    for command, section in sections.items():
        result = subprocess.run(
            ["sem-refactor", command, "--help"], check=True, capture_output=True, text=True
        )
        flags = set(re.findall(r"--[a-z-]+", result.stdout)) - {"--help"}
        for flag in flags:
            assert f"`{flag}`" in section, f"{command} is missing {flag}"

    table = reference.split("\n## Error codes\n", 1)[1].split("\n## ", 1)[0]
    codes: dict[str, int] = {}
    for line in table.splitlines():
        if line.startswith("|"):
            _, code, status, *_ = line.split("|")
            if status.strip().isdecimal():
                codes[code.strip(" `")] = int(status)
    assert codes == ERROR_EXIT_CODES
    assert codes["MOVE_BREAKS_BARREL"] == 3
    warnings = reference.split("\n## Warnings\n", 1)[1].split("\n## ", 1)[0]
    assert "| `BARREL_NOT_VERIFIED` |" in warnings


def test_reference_documents_envelope_and_preview_keys() -> None:
    path = ROOT / "docs/reference.md"
    assert path.is_file()
    reference = path.read_text(encoding="utf-8")
    for heading, keys in (
        ("Output envelope", ("schema", "command", "ok", "result", "error")),
        ("Preview summary", ("plan_id", "operation", "language")),
    ):
        section = reference.split(f"\n## {heading}\n", 1)[1].split("\n## ", 1)[0]
        for key in keys:
            assert f"`{key}`" in section


def _subsection(text: str, heading: str) -> str:
    _, found, tail = text.partition(f"\n{heading}\n")
    assert found, heading
    return tail.partition("\n## ")[0].partition("\n### ")[0]


def test_skill_explains_sandbox_state_dir_formatting_and_string_paths() -> None:
    skill = (ROOT / "skills/semantic-refactoring/SKILL.md").read_text(encoding="utf-8")
    errors = _section(skill, "## Reading errors")
    rows = [
        line
        for line in errors.splitlines()
        if line.startswith("|") and "`STATE_DIR_UNWRITABLE`" in line
    ]
    assert len(rows) == 1
    assert "SEM_REFACTOR_STATE_DIR" in rows[0]

    workflow = _section(skill, "## Workflow")
    for word in ("--select I", "[.]", "\\.", "tuple", "Path(", "at least one"):
        assert word in workflow, word


def test_readme_records_rope_import_behavior_and_leftover_scope() -> None:
    readme = "\n" + _section(
        (ROOT / "README.md").read_text(encoding="utf-8"), "## Supported scope and known limitations"
    )
    python = _subsection(readme, "### Python")
    for word in ("pull_imports_to_top", "only a newline", "from pkg.old import rec", "--select I"):
        assert word in python, word

    general = _subsection(readme, "### General")
    for word in ("[.]", "\\.", "Path(", "tuples"):
        assert word in general, word


LAYOUT_REASONS = (
    "namespace_package",
    "destination_not_in_package",
    "source_not_in_package",
    "destination_inside_source",
)


def test_reference_lists_move_file_reason_hints() -> None:
    reference = (ROOT / "docs/reference.md").read_text(encoding="utf-8")
    table = _section(reference, "## Error hints by reason")
    reasons = {
        line.split("|")[1].strip(" `") for line in table.splitlines() if line.startswith("| `")
    }
    assert reasons == set(REASON_HINTS["move-file"]) | set(REASON_HINTS["move-symbol"])
    assert "move-file" in table
    assert "move-symbol" in table


def test_skill_reads_hints_and_explains_package_layout_refusals() -> None:
    skill = (ROOT / "skills/semantic-refactoring/SKILL.md").read_text(encoding="utf-8")
    errors = _section(skill, "## Reading errors")
    for word in ("error.hint", "details.reason", *LAYOUT_REASONS):
        assert word in errors, word
    rows = {
        code: line
        for line in errors.splitlines()
        if line.startswith("|")
        for code in ("UNSUPPORTED_TARGET", "DESTINATION_EXISTS")
        if f"`{code}`" in line
    }
    assert set(rows) == {"UNSUPPORTED_TARGET", "DESTINATION_EXISTS"}
    for line in rows.values():
        assert "error.hint" in line
    layout = errors.partition("\n### Package layout refusals\n")[2]
    assert layout, "Package layout refusals"
    for word in ("does not create", "on purpose", "two steps"):
        assert word in layout, word


def test_readme_points_to_reason_hints() -> None:
    readme = (ROOT / "README.md").read_text(encoding="utf-8")
    troubleshooting = _section(readme, "## Troubleshooting")
    row = next(
        line for line in troubleshooting.splitlines() if line.startswith("| `UNSUPPORTED_TARGET`")
    )
    assert "error.hint" in row and "details.reason" in row


def test_reference_explains_statement_comments_of_split_imports() -> None:
    reference = (ROOT / "docs/reference.md").read_text(encoding="utf-8")
    section = _section(reference, "### move-symbol")
    for word in ("opening parenthesis", "every statement", "COMMENT_REMOVED", "import_root"):
        assert word in section, word

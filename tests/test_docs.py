from pathlib import Path

import pytest
from readme_blocks import BLOCK_NAMES, INSTALL_URL, extract_blocks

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
    "100 seconds",
    "advisory lock",
)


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


def test_docs_have_no_machine_specific_paths() -> None:
    paths = [ROOT / "README.md"]
    paths.extend((ROOT / "skills/semantic-refactoring").rglob("*"))
    for path in paths:
        if path.is_file():
            contents = path.read_bytes()
            for prefix in (b"/Users/", b"/Volumes/", b"/home/"):
                assert prefix not in contents, f"{path.relative_to(ROOT)} contains {prefix!r}"

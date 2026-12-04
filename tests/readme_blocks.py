import re

INSTALL_URL = "git+https://github.com/chemitaro/sem-refactor"
BLOCK_NAMES = (
    "install",
    "skill",
    "python-setup",
    "python-doctor",
    "python-refactor",
    "python-verify",
    "typescript-setup",
    "typescript-doctor",
    "typescript-refactor",
    "typescript-verify",
)


def extract_blocks(readme: str) -> dict[str, str]:
    markers = list(re.finditer(r"^<!-- e2e:([^ \t\n]+) -->$", readme, re.MULTILINE))
    names = tuple(marker[1] for marker in markers)
    if names != BLOCK_NAMES:
        raise ValueError(f"Unexpected README e2e block order: {names!r}; expected {BLOCK_NAMES!r}")
    blocks: dict[str, str] = {}
    for index, marker in enumerate(markers):
        end = markers[index + 1].start() if index + 1 < len(markers) else len(readme)
        fence = re.match(
            r"\n```sh\n(.*?)^```[ \t]*$", readme[marker.end() : end], re.MULTILINE | re.DOTALL
        )
        if fence is None:
            raise ValueError(f"{marker[1]} must be followed by a closed sh fence")
        blocks[marker[1]] = fence[1].removesuffix("\n")
    if readme.count(INSTALL_URL) != 1 or INSTALL_URL not in blocks["install"]:
        raise ValueError("The install URL must appear exactly once, in the install block")
    return blocks

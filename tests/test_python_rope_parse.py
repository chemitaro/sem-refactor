import subprocess
from pathlib import Path
from typing import Any

import pytest
from test_preview import invoke

from sem_refactor.backend import REASON_HINTS

MODELS = "class VerifiedPrincipal:\n    pass\n\n\nclass Other:\n    pass\n"
DEPENDENCIES = '''from typing import Annotated

from pkg.models import VerifiedPrincipal


def Header(alias=None):
    return alias


def Depends(dependency=None):
    return dependency


def create() -> object:
    """同じapp rootに結び付いたHTTP依存を構成する。"""
    get_authority = object  # type: ignore[assignment]

    async def require_principal(
        authorization: Annotated[str | None, Header(alias="Authorization")] = None,
        authority: object = Depends(get_authority),  # ruff: ignore[B008]
    ) -> VerifiedPrincipal:
        """検証済みの主体だけを返す。"""
        return VerifiedPrincipal()

    return require_principal
'''
UNPARSABLE = 'async def f(x) -> H(k=":"):\n    return x\n'


def _target(tmp_path: Path, files: dict[str, str]) -> Path:
    root = tmp_path / "target"
    for path, content in {"pkg/__init__.py": "", "pkg/models.py": MODELS, **files}.items():
        (root / path).parent.mkdir(parents=True, exist_ok=True)
        (root / path).write_text(content, encoding="utf-8")
    subprocess.run(["git", "init", "-q", str(root)], check=True)
    subprocess.run(["git", "-C", str(root), "add", "."], check=True)
    return root


def _run(capsys: pytest.CaptureFixture[str], root: Path, *argv: str) -> dict[str, Any]:
    _, response = invoke(
        capsys, argv[0], "--root", str(root), "--source-root", ".", *argv[1:], "--json"
    )
    return response


RENAME = (
    "rename-symbol",
    "--file",
    "pkg/models.py",
    "--symbol",
    "VerifiedPrincipal",
    "--to",
    "Actor",
)
MOVE_SYMBOL = (
    "move-symbol",
    "--from",
    "pkg/models.py",
    "--symbol",
    "VerifiedPrincipal",
    "--to",
    "pkg/b.py",
)


def test_rename_reaches_names_in_annotated_parameters_with_keyword_defaults(
    tmp_path: Path, capsys: pytest.CaptureFixture[str]
) -> None:
    root = _target(tmp_path, {"pkg/deps.py": DEPENDENCIES})
    preview = _run(capsys, root, *RENAME)
    assert preview["ok"], preview
    status, applied = invoke(
        capsys, "apply", "--root", str(root), "--plan", preview["result"]["plan_id"], "--json"
    )
    assert status == 0 and applied["ok"], applied
    text = (root / "pkg/deps.py").read_text(encoding="utf-8")
    assert "VerifiedPrincipal" not in text
    assert ") -> Actor:" in text and "return Actor()" in text


def test_move_symbol_reads_annotated_parameters_with_keyword_defaults(
    tmp_path: Path, capsys: pytest.CaptureFixture[str]
) -> None:
    root = _target(tmp_path, {"pkg/deps.py": DEPENDENCIES, "pkg/b.py": ""})
    preview = _run(capsys, root, *MOVE_SYMBOL)
    assert preview["ok"], preview


@pytest.mark.parametrize(
    "argv",
    [
        RENAME,
        MOVE_SYMBOL,
        ("move-file", "--from", "pkg/models.py", "--to", "pkg/entities.py"),
    ],
)
def test_every_file_rope_cannot_parse_is_listed(
    tmp_path: Path, capsys: pytest.CaptureFixture[str], argv: tuple[str, ...]
) -> None:
    root = _target(
        tmp_path,
        {
            "pkg/b.py": "",
            "pkg/z_user.py": "from pkg.models import VerifiedPrincipal, Other\n" + UNPARSABLE,
            "pkg/a_user.py": "from pkg.models import VerifiedPrincipal, Other\n\n" + UNPARSABLE,
            "pkg/stub.pyi": "from pkg.models import VerifiedPrincipal\n" + UNPARSABLE,
        },
    )
    response = _run(capsys, root, *argv)
    assert not response["ok"] and response["result"] is None
    error = response["error"]
    assert error["code"] == "UNSUPPORTED_TARGET"
    details = error["details"]
    files = [(item["path"], item["line"], item["column"]) for item in details["files"]]
    assert files == [("pkg/a_user.py", 4, 12), ("pkg/stub.pyi", 3, 12), ("pkg/z_user.py", 3, 12)]
    assert all("cannot be matched" in item["message"] for item in details["files"])
    assert (details["reason"], details["path"], details["line"], details["column"]) == (
        "engine_cannot_parse",
        "pkg/a_user.py",
        4,
        12,
    )
    assert error["hint"] == REASON_HINTS[argv[0]]["engine_cannot_parse"]
    assert "details.files" in error["hint"]


def test_without_an_unparsable_original_the_engine_error_stays(tmp_path: Path) -> None:
    from rope.refactor import patchedast  # pyright: ignore[reportMissingTypeStubs]

    from sem_refactor.backends.python.engine import annotated_arguments, open_project
    from sem_refactor.backends.python.environment import resolve_environment
    from sem_refactor.backends.python.protocol import BackendError, Options
    from sem_refactor.backends.python.symbols import resolve_symbol

    root = _target(
        tmp_path, {"pkg/bad.py": "from pkg.models import VerifiedPrincipal\n" + UNPARSABLE}
    )
    environment = resolve_environment(root, Options(source_roots=(".",)))
    # The originals given to the scan parse fine, so the failure has another cause.
    with (
        annotated_arguments(lambda: {"pkg/bad.py": b"x = 1\n"}),
        open_project(root, environment) as project,
        pytest.raises(BackendError) as error,
    ):
        location = resolve_symbol(
            (root / "pkg/models.py").read_bytes(), "pkg/models.py", "VerifiedPrincipal", "Actor"
        )
        project.rename("pkg/models.py", location, "Actor")
    assert error.value.code == "ENGINE_ERROR"
    assert error.value.details["exception"] == patchedast.MismatchedTokenError.__name__


def test_scan_skips_a_file_that_fails_in_any_other_way(monkeypatch: pytest.MonkeyPatch) -> None:
    from sem_refactor.backends.python import engine

    position = engine._position  # pyright: ignore[reportPrivateUsage]

    def failing(path: str, content: bytes) -> dict[str, object] | None:
        if path == "pkg/b.py":
            raise RuntimeError("any per-file failure")
        return position(path, content)

    monkeypatch.setattr(engine, "_position", failing)
    bad = UNPARSABLE.encode()
    with engine.annotated_arguments(dict):
        files = engine._unparsable_files(  # pyright: ignore[reportPrivateUsage]
            {"pkg/a.py": bad, "pkg/b.py": bad, "pkg/c.py": bad}
        )
    assert [item["path"] for item in files] == ["pkg/a.py", "pkg/c.py"]


def test_scan_skips_files_that_rope_or_decoding_fail_differently() -> None:
    from sem_refactor.backends.python import engine

    bad = UNPARSABLE.encode()
    with engine.annotated_arguments(dict):
        files = engine._unparsable_files(  # pyright: ignore[reportPrivateUsage]
            {
                "pkg/a.py": bad,
                # Rope raises a plain ValueError for this format specification.
                "pkg/b.py": b'text = f"{1:\\x3e10}"\n',
                # The declared codec is not a text encoding, so the file cannot be decoded.
                "pkg/c.pyi": b"# coding: base64_codec\n",
                "pkg/d.py": bad,
            }
        )
    assert [item["path"] for item in files] == ["pkg/a.py", "pkg/d.py"]

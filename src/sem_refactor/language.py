import os
import posixpath
import stat
from collections.abc import Mapping
from pathlib import Path

from .boundary import check_paths, outside
from .errors import SemRefactorError
from .fsrules import fold_name, is_case_insensitive, relative_within, resolved_parent
from .listing import ListingUnavailable, list_files

EXTENSIONS = {
    ".py": "python",
    ".ts": "typescript",
    ".tsx": "typescript",
    ".js": "typescript",
    ".jsx": "typescript",
    ".mts": "typescript",
    ".cts": "typescript",
}
_PATH_ARGUMENTS = {
    "move-file": ("from", "to"),
    "move-symbol": ("from", "to"),
    "rename-symbol": ("file",),
}
_BACKEND_OPTIONS = {
    "source_roots": ("python", "--source-root"),
    "python_venv": ("python", "--python-venv"),
    "tsconfigs": ("typescript", "--tsconfig"),
}


def backend_options(
    language: str, values: Mapping[str, object], *, filter_other_languages: bool = False
) -> dict[str, object]:
    selected: dict[str, object] = {}
    for name, (owner, flag) in _BACKEND_OPTIONS.items():
        value = values.get(name)
        if value is None:
            continue
        if owner == language:
            selected[name] = value
        elif not filter_other_languages:
            raise SemRefactorError(
                "INVALID_ARGUMENT",
                f"{flag} is not available for {language}",
                details={"option": flag, "language": language},
            )
    return selected


def normalize_arg_path(root_real: Path, value: str) -> str:
    if not value or "\x00" in value or "\\" in value:
        raise outside(value, "not_normalized")
    if ".." in value.split("/"):
        raise outside(value, "parent_reference")
    path = posixpath.normpath(value)
    if posixpath.isabs(path):
        absolute = resolved_parent(root_real, path) / Path(path).name
        relative = relative_within(absolute, root_real)
        if relative is None:
            raise outside(value, "outside_root")
        path = relative.as_posix()
    if path == ".":
        raise SemRefactorError(
            "INVALID_ARGUMENT", "Path must name an entry under --root", details={"argument": value}
        )
    return path


def normalize_args(
    operation: str, root_real: Path, git_tops: tuple[Path, ...], args: Mapping[str, str]
) -> dict[str, str]:
    normalized: dict[str, str] = {}
    for name, value in args.items():
        if name in _PATH_ARGUMENTS[operation]:
            path = normalize_arg_path(root_real, value)
            check_paths(root_real, git_tops, [path], pre_paths=[path])
            normalized[name] = path
        else:
            if not value or "\x00" in value:
                raise SemRefactorError(
                    "INVALID_ARGUMENT",
                    "Expected a nonempty symbol name",
                    details={"argument": name},
                )
            normalized[name] = value
    return normalized


def _ambiguous(rel: str, languages: set[str], **details: object) -> SemRefactorError:
    return SemRefactorError(
        "LANGUAGE_AMBIGUOUS",
        "Cannot determine the backend language",
        hint="Specify --language explicitly.",
        details={"path": rel, "languages": sorted(languages), **details},
    )


def detect_language(
    root_real: Path, git_tops: tuple[Path, ...], rel: str, explicit: str | None
) -> str:
    if explicit is not None:
        return explicit
    path = root_real / rel
    try:
        is_directory = stat.S_ISDIR(path.lstat().st_mode)
    except (FileNotFoundError, NotADirectoryError):
        is_directory = False
    if not is_directory:
        language = EXTENSIONS.get(Path(rel).suffix)
        if language is not None:
            return language
        raise _ambiguous(rel, set())

    under_real = relative_within(Path(os.path.realpath(path)), root_real)
    if under_real is None:
        raise outside(rel, "outside_root")
    try:
        files = list_files(root_real, git_tops)
    except ListingUnavailable as exc:
        raise _ambiguous(rel, set(), reason="listing_unavailable") from exc
    insensitive = is_case_insensitive(root_real)
    prefix = fold_name(under_real.as_posix(), case_insensitive=insensitive) + "/"
    languages: set[str] = set()
    for file in files:
        if fold_name(file, case_insensitive=insensitive).startswith(prefix):
            language = EXTENSIONS.get(Path(file).suffix)
            if language is not None:
                languages.add(language)
    if len(languages) != 1:
        raise _ambiguous(rel, languages)
    return languages.pop()

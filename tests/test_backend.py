import fcntl
import importlib.util
import json
import os
import selectors
import signal
import subprocess
import sys
import time
from collections.abc import Mapping
from contextlib import suppress
from pathlib import Path
from typing import Never

import pytest
from fake_backend import HEARTBEAT_LIFETIME_SECONDS, command_for

from sem_refactor import backend, cli, state
from sem_refactor.errors import SemRefactorError

PROTOCOL = "sem-refactor.backend/v1"
BACKEND_STARTUP_TIMEOUT_SECONDS = 8
BACKEND_TIMEOUT_TEST_SECONDS = 5
BACKEND_SLEEP_SECONDS = 20
CHILD_EXIT_WAIT_SECONDS = 4


def test_backend_removes_work_directory_when_identity_capture_fails(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    root = (tmp_path / "target").resolve()
    root.mkdir()
    target = root / "a.py"
    target.write_bytes(b"original")
    state_dir = tmp_path / "state"
    parent = (state_dir / "tmp").resolve()
    identity = state.state_directory_identity

    def fail_new_work_directory(path: Path) -> tuple[int, int]:
        if path.parent == parent:
            assert path.is_dir()
            raise state.state_unwritable(path, OSError("cannot record work directory identity"))
        return identity(path)

    monkeypatch.setattr(state, "state_directory_identity", fail_new_work_directory)
    with pytest.raises(SemRefactorError) as error:
        backend.run_backend(
            language="python",
            operation="doctor",
            root_real=root,
            git_tops=(),
            args={},
            options={},
            state_dir=state_dir,
            timeout=2,
        )

    assert error.value.code == "STATE_DIR_UNWRITABLE"
    assert error.value.exit_code == 4
    assert list(parent.iterdir()) == []
    assert list(root.iterdir()) == [target]
    assert target.read_bytes() == b"original"


@pytest.mark.parametrize("timeout", [2.0, 1e308])
def test_backend_passes_remaining_timeout(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, timeout: float
) -> None:
    root = (tmp_path / "target").resolve()
    root.mkdir()
    fake_dir = tmp_path / "fake"
    command = command_for(
        fake_dir,
        response={"protocol": PROTOCOL, "ok": True, "checks": []},
        timeout_limit_ms=int(timeout) * 1000,
    )
    monkeypatch.setitem(backend.LAUNCHERS, "python", lambda: command)
    monkeypatch.setenv("SEM_REFACTOR_BACKEND_TIMEOUT_MS", "999999")

    backend.run_backend(
        language="python",
        operation="doctor",
        root_real=root,
        git_tops=(),
        args={},
        options={},
        state_dir=tmp_path / "state",
        timeout=timeout,
    )

    seen = json.loads((fake_dir / "observation.json").read_bytes())
    assert seen["timeout_in_range"] is True


def test_backend_uses_its_work_directory_as_tmpdir(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    root = (tmp_path / "target").resolve()
    root.mkdir()
    external_tmp = tmp_path / "external-tmp"
    external_tmp.mkdir()
    monkeypatch.setenv("TMPDIR", str(external_tmp))
    state_dir = tmp_path / "state"
    other_work = state_dir / "tmp" / "other-run"
    other_work.mkdir(parents=True)
    marker = other_work / "keep"
    marker.write_bytes(b"other invocation")
    fake_dir = tmp_path / "fake"
    command = command_for(
        fake_dir, check_tmpdir=True, response={"protocol": PROTOCOL, "ok": True, "checks": []}
    )
    monkeypatch.setitem(backend.LAUNCHERS, "python", lambda: command)

    backend.run_backend(
        language="python",
        operation="doctor",
        root_real=root,
        git_tops=(),
        args={},
        options={},
        state_dir=state_dir,
        timeout=10,
    )

    assert json.loads((fake_dir / "observation.json").read_bytes()) == {"tmpdir_matches_cwd": True}
    assert list(other_work.parent.iterdir()) == [other_work]
    assert marker.read_bytes() == b"other invocation"


@pytest.mark.parametrize(
    ("language", "operation", "args", "options"),
    [
        ("python", "move-file", {"from": "a.py", "to": "b.py"}, {}),
        (
            "python",
            "move-symbol",
            {"from": "a.py", "symbol": "f", "to": "b.py"},
            {"source_roots": ["src", "."], "python_venv": ".venv"},
        ),
        (
            "typescript",
            "rename-symbol",
            {"file": "a.ts", "symbol": "f", "new_name": "g"},
            {"tsconfigs": ["src/tsconfig.json", "tsconfig.json"]},
        ),
        ("typescript", "doctor", {}, {}),
    ],
)
def test_backend_receives_request_and_runs_outside_target(
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
    language: str,
    operation: str,
    args: dict[str, str],
    options: dict[str, object],
) -> None:
    root = (tmp_path / "target").resolve()
    root.mkdir()
    state_dir = tmp_path / "state"
    fake_dir = tmp_path / "fake"
    field = "checks" if operation == "doctor" else "plan"
    response: dict[str, object] = {
        "protocol": PROTOCOL,
        "ok": True,
        field: [] if field == "checks" else {},
    }
    command = command_for(fake_dir, response=response)
    monkeypatch.setitem(backend.LAUNCHERS, language, lambda: command)

    before = time.time_ns()
    reply = backend.run_backend(
        language=language,
        operation=operation,
        root_real=root,
        git_tops=(),
        args=args,
        options=options,
        state_dir=state_dir,
        timeout=10,
    )
    after = time.time_ns()

    seen = json.loads((fake_dir / "observation.json").read_bytes())
    request = seen["request"]
    assert before <= request["started_at_ns"] <= after
    assert request == {
        "protocol": PROTOCOL,
        "operation": operation,
        "root": str(root),
        "args": args,
        "options": options,
        "started_at_ns": request["started_at_ns"],
    }
    assert reply.request == request
    assert reply.response == response
    cwd = Path(seen["cwd"])
    assert cwd.parent == state_dir.resolve() / "tmp"
    assert not cwd.exists()
    assert list(root.iterdir()) == []


def test_backend_finishes_work_directory_cleanup_during_sigint(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    root = (tmp_path / "target").resolve()
    root.mkdir()
    state_dir = (tmp_path / "state").resolve()
    temporary = state_dir / "tmp"
    check_state_dir = state.check_state_dir
    cleaning = False
    interrupted = False

    def fail_launch() -> Never:
        nonlocal cleaning
        cleaning = True
        raise OSError("launcher stopped")

    def interrupt_cleanup(path: Path, root: Path, git_tops: tuple[Path, ...]) -> Path:
        nonlocal interrupted
        if cleaning and path.parent == temporary and not interrupted:
            interrupted = True
            signal.raise_signal(signal.SIGINT)
        return check_state_dir(path, root, git_tops)

    monkeypatch.setitem(backend.LAUNCHERS, "python", fail_launch)
    monkeypatch.setattr(state, "check_state_dir", interrupt_cleanup)
    with pytest.raises(KeyboardInterrupt):
        backend.run_backend(
            language="python",
            operation="doctor",
            root_real=root,
            git_tops=(),
            args={},
            options={},
            state_dir=state_dir,
            timeout=5,
        )

    assert interrupted
    assert list(temporary.iterdir()) == []


def test_backend_preserves_replacement_directory_on_failure(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    root = (tmp_path / "target").resolve()
    root.mkdir()
    state_dir = (tmp_path / "state").resolve()
    temporary = state_dir / "tmp"
    moved = tmp_path / "original-work"
    failure = OSError("launcher stopped")

    def replace_directory_and_fail() -> Never:
        (directory,) = temporary.iterdir()
        directory.rename(moved)
        directory.mkdir()
        (directory / "keep").write_bytes(b"replacement content")
        raise failure

    monkeypatch.setitem(backend.LAUNCHERS, "python", replace_directory_and_fail)
    with pytest.raises(OSError) as error:
        backend.run_backend(
            language="python",
            operation="doctor",
            root_real=root,
            git_tops=(),
            args={},
            options={},
            state_dir=state_dir,
            timeout=5,
        )

    assert error.value is failure
    assert moved.is_dir()
    (directory,) = temporary.iterdir()
    assert (directory / "keep").read_bytes() == b"replacement content"


def test_backend_cleans_work_directory_after_sigint_during_creation(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    root = (tmp_path / "target").resolve()
    root.mkdir()
    state_dir = tmp_path / "state"
    temporary = state_dir.resolve() / "tmp"
    make_state_directory = state.make_state_directory

    def mkdir_then_interrupt(
        path: Path, root: Path, git_tops: tuple[Path, ...], *, exist_ok: bool = True
    ) -> None:
        make_state_directory(path, root, git_tops, exist_ok=exist_ok)
        if path.parent == temporary:
            signal.raise_signal(signal.SIGINT)

    def unexpected_launch() -> Never:
        pytest.fail("backend was launched after SIGINT")

    monkeypatch.setattr(state, "make_state_directory", mkdir_then_interrupt)
    monkeypatch.setitem(backend.LAUNCHERS, "python", unexpected_launch)
    with pytest.raises(KeyboardInterrupt):
        backend.run_backend(
            language="python",
            operation="doctor",
            root_real=root,
            git_tops=(),
            args={},
            options={},
            state_dir=state_dir,
            timeout=5,
        )

    assert list(temporary.iterdir()) == []
    assert list(root.iterdir()) == []


@pytest.mark.parametrize(
    ("language", "command_kind", "reason"),
    [
        ("python", "missing", "exec_failed"),
        ("python", "non_executable", "exec_failed"),
        ("python", "default", "not_installed"),
        ("typescript", "default", "node_not_found"),
        ("typescript", "node_only", "not_installed"),
    ],
)
def test_backend_start_failure(
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
    language: str,
    command_kind: str,
    reason: str,
) -> None:
    root = (tmp_path / "target").resolve()
    root.mkdir()
    binary = tmp_path / "node"
    if command_kind in ("non_executable", "node_only"):
        binary.touch()
    if command_kind == "node_only":
        binary.chmod(0o700)
        monkeypatch.setattr(backend, "TYPESCRIPT_BACKEND", tmp_path / "missing.mjs")
    monkeypatch.setenv("PATH", str(tmp_path))
    if command_kind in ("missing", "non_executable"):
        monkeypatch.setitem(backend.LAUNCHERS, language, lambda: [str(binary)])
    if language == "python" and command_kind == "default":

        def missing_python_backend(_name: str) -> None:
            return None

        monkeypatch.setattr(importlib.util, "find_spec", missing_python_backend)

    with pytest.raises(SemRefactorError) as error:
        backend.run_backend(
            language=language,
            operation="doctor",
            root_real=root,
            git_tops=(),
            args={},
            options={},
            state_dir=tmp_path / "state",
            timeout=10,
        )
    assert error.value.code == "BACKEND_START_FAILED"
    assert error.value.details["reason"] == reason
    assert error.value.details["backend"] == {
        "language": language,
        "stderr_tail": "",
        "returncode": None,
    }
    assert list((tmp_path / "state" / "tmp").iterdir()) == []


def _wait_for_heartbeat_writer_to_stop(heartbeat: Path) -> None:
    assert heartbeat.stat().st_size > 0, "The backend child never wrote a heartbeat"
    deadline = time.monotonic() + CHILD_EXIT_WAIT_SECONDS
    # The child holds this lock for as long as it can write another heartbeat.
    # A delayed heartbeat from a live child cannot look like termination.
    with heartbeat.open("r+b") as stream:
        while True:
            try:
                fcntl.flock(stream, fcntl.LOCK_EX | fcntl.LOCK_NB)
                return
            except BlockingIOError:
                assert time.monotonic() < deadline, "Backend child still holds the heartbeat lock"
                time.sleep(0.02)


@pytest.mark.parametrize(
    ("detached", "sleep", "error_code"),
    [
        (False, BACKEND_SLEEP_SECONDS, "BACKEND_TIMEOUT"),
        (True, BACKEND_SLEEP_SECONDS, "BACKEND_TIMEOUT"),
        (True, 0, "BACKEND_PROTOCOL_ERROR"),
        (False, 0, None),
    ],
)
def test_backend_pipe_and_child_lifetime(
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
    detached: bool,
    sleep: int,
    error_code: str | None,
) -> None:
    root = (tmp_path / "target").resolve()
    root.mkdir()
    pid = tmp_path / "child.pid"
    heartbeat = tmp_path / "heartbeat"
    timeout = BACKEND_TIMEOUT_TEST_SECONDS if sleep else BACKEND_STARTUP_TIMEOUT_SECONDS
    # Leave room for scheduling and detached pipe draining. The backend's sleep and
    # the child's natural expiry must still fall outside their observation windows.
    elapsed_limit = timeout + (4 if detached else 2)
    assert not sleep or elapsed_limit < sleep
    assert elapsed_limit + CHILD_EXIT_WAIT_SECONDS < HEARTBEAT_LIFETIME_SECONDS
    command = command_for(
        tmp_path / "fake",
        response={"protocol": PROTOCOL, "ok": True, "checks": []},
        stderr="backend diagnostics",
        child={"pid": str(pid), "heartbeat": str(heartbeat), "detached": detached},
        sleep=sleep,
    )
    monkeypatch.setitem(backend.LAUNCHERS, "python", lambda: command)
    started = time.monotonic()
    try:

        def run() -> backend.BackendReply:
            return backend.run_backend(
                language="python",
                operation="doctor",
                root_real=root,
                git_tops=(),
                args={},
                options={},
                state_dir=tmp_path / "state",
                timeout=timeout,
            )

        if error_code is None:
            assert run().response["checks"] == []
        else:
            with pytest.raises(SemRefactorError) as error:
                run()
            assert error.value.code == error_code
            diagnostics = error.value.details["backend"]
            assert diagnostics == {
                "language": "python",
                "stderr_tail": "backend diagnostics",
                "returncode": None if sleep else 0,
            }
            if sleep:
                assert error.value.details["timeout"] == timeout
            else:
                assert error.value.details["reason"] == "pipe_not_closed"
                assert error.value.details["field"] == "stdout"
        assert time.monotonic() - started < elapsed_limit
        assert list((tmp_path / "state" / "tmp").iterdir()) == []
        if not detached:
            _wait_for_heartbeat_writer_to_stop(heartbeat)
    finally:
        if pid.exists():
            with suppress(ProcessLookupError):
                os.kill(int(pid.read_text(encoding="utf-8")), signal.SIGKILL)


@pytest.mark.parametrize(
    ("stdout", "status", "field"),
    [
        (b"", 0, "stdout"),
        (b"not JSON", 0, "stdout"),
        (b'{"protocol":"sem-refactor.backend/v1","ok":true,"checks":[]} junk', 0, "stdout"),
        (b"[]", 0, "stdout"),
        (b"\xff", 0, "stdout"),
        (b'{"protocol":"other","ok":true,"checks":[]}', 0, "protocol"),
        (b'{"protocol":"sem-refactor.backend/v1","checks":[]}', 0, "ok"),
        (b'{"protocol":"sem-refactor.backend/v1","ok":true,"checks":[],"extra":1}', 0, "response"),
        (b'{"protocol":"sem-refactor.backend/v1","ok":true,"checks":[]}', 1, "returncode"),
        (b'{"protocol":"sem-refactor.backend/v1","ok":false,"error":[]}', 0, "error"),
        (
            b'{"protocol":"sem-refactor.backend/v1","ok":false,"error":{"code":1,"message":"x"}}',
            0,
            "error.code",
        ),
        (
            b'{"protocol":"sem-refactor.backend/v1","ok":false,"error":{"code":"ENGINE_ERROR",'
            b'"message":1}}',
            0,
            "error.message",
        ),
        (
            b'{"protocol":"sem-refactor.backend/v1","ok":false,"error":{"code":"ENGINE_ERROR",'
            b'"message":"x","details":null}}',
            0,
            "error.details",
        ),
        (
            b'{"protocol":"sem-refactor.backend/v1","ok":false,"error":{"code":"ENGINE_ERROR",'
            b'"message":"x","hint":"x"}}',
            0,
            "error",
        ),
        (b'{"protocol":"sem-refactor.backend/v1","ok":true,"checks":NaN}', 0, "stdout"),
        (b'{"protocol":"sem-refactor.backend/v1","ok":true,"checks":Infinity}', 0, "stdout"),
        (b'{"protocol":"sem-refactor.backend/v1","ok":true,"checks":-Infinity}', 0, "stdout"),
        (
            rb'{"protocol":"sem-refactor.backend/v1","ok":false,"error":{"code":"ENGINE_ERROR",'
            rb'"message":"\ud800"}}',
            0,
            "stdout",
        ),
        (rb'{"protocol":"sem-refactor.backend/v1","ok":true,"checks":[{"\udfff":1}]}', 0, "stdout"),
    ],
)
def test_invalid_backend_response_has_protocol_diagnostics(
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
    stdout: bytes,
    status: int,
    field: str,
) -> None:
    root = (tmp_path / "target").resolve()
    root.mkdir()
    command = command_for(
        tmp_path / "fake",
        stdout_hex=stdout.hex(),
        stderr="x" * 8000 + "診" * 4000,
        returncode=status,
    )
    monkeypatch.setitem(backend.LAUNCHERS, "python", lambda: command)

    with pytest.raises(SemRefactorError) as error:
        backend.run_backend(
            language="python",
            operation="doctor",
            root_real=root,
            git_tops=(),
            args={},
            options={},
            state_dir=tmp_path / "state",
            timeout=10,
        )
    assert error.value.code == "BACKEND_PROTOCOL_ERROR"
    assert error.value.exit_code == 4
    assert error.value.details["field"] == field
    assert error.value.details["backend"] == {
        "language": "python",
        "stderr_tail": "診" * 4000,
        "returncode": status,
    }
    json.dumps(error.value.details, ensure_ascii=False, allow_nan=False).encode("utf-8")


@pytest.mark.parametrize(
    ("code", "exit_code"),
    [
        ("SYMBOL_NOT_FOUND", 3),
        ("SYMBOL_AMBIGUOUS", 3),
        ("DESTINATION_EXISTS", 3),
        ("NAME_CONFLICT", 3),
        ("UNSUPPORTED_SYNTAX", 3),
        ("UNSUPPORTED_TARGET", 3),
        ("INVALID_REQUEST", 3),
        ("UNSUPPORTED_ENGINE", 4),
        ("ENGINE_ERROR", 4),
        ("BACKEND_RACE", 4),
        ("PLAN_STALE", None),
        ("INTERNAL_ERROR", None),
        ("UNKNOWN_CODE", None),
    ],
)
@pytest.mark.parametrize("status", [0, 7])
def test_backend_error_code_mapping(
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
    code: str,
    exit_code: int | None,
    status: int,
) -> None:
    root = (tmp_path / "target").resolve()
    root.mkdir()
    command = command_for(
        tmp_path / "fake",
        response={
            "protocol": PROTOCOL,
            "ok": False,
            "error": {
                "code": code,
                "message": "problem",
                "details": {"extra": 1, "backend": "bad"},
            },
        },
        returncode=status,
        stderr="diagnostics",
    )
    monkeypatch.setitem(backend.LAUNCHERS, "python", lambda: command)

    with pytest.raises(SemRefactorError) as error:
        backend.run_backend(
            language="python",
            operation="move-file",
            root_real=root,
            git_tops=(),
            args={"from": "a.py", "to": "b.py"},
            options={},
            state_dir=tmp_path / "state",
            timeout=10,
        )
    assert error.value.details["backend"] == {
        "language": "python",
        "stderr_tail": "diagnostics",
        "returncode": status,
    }
    if exit_code is None:
        assert error.value.code == "BACKEND_PROTOCOL_ERROR"
        assert error.value.exit_code == 4
        assert error.value.details["backend_code"] == code
    else:
        assert error.value.code == code
        assert error.value.exit_code == exit_code
        assert error.value.message == "problem"
        assert error.value.details["extra"] == 1
        assert error.value.hint


@pytest.mark.parametrize(
    ("operation", "code", "reason", "expected_hint"),
    [
        pytest.param(
            "move-file",
            "UNSUPPORTED_TARGET",
            "namespace_package",
            "The source directory has no __init__.py, so it is a namespace package, which "
            "file moves do not support. sem-refactor does not create __init__.py for you: "
            "if the project should treat this directory as a regular package, add an "
            "empty __init__.py to it and preview again; if it is a namespace package on "
            "purpose, move it by hand.",
            id="namespace_package",
        ),
        pytest.param(
            "move-file",
            "UNSUPPORTED_TARGET",
            "destination_not_in_package",
            "An existing directory on the destination path (details.path) has no "
            "__init__.py, or the destination is the top level of a source folder. "
            "sem-refactor does not create __init__.py in an existing directory: if "
            "details.path is a package directory that should be a regular package, add an "
            "empty __init__.py to it and preview again. If details.path is a source "
            "folder, do not add __init__.py there; choose a destination inside a package.",
            id="destination_not_in_package",
        ),
        pytest.param(
            "move-file",
            "UNSUPPORTED_TARGET",
            "source_not_in_package",
            "A directory between the source folder and the source (details.path) has no "
            "__init__.py. sem-refactor does not create it for you: if that directory "
            "should be a regular package, add an empty __init__.py to it and preview "
            "again.",
            id="source_not_in_package",
        ),
        pytest.param(
            "move-symbol",
            "UNSUPPORTED_TARGET",
            "source_not_in_package",
            "A directory between the source folder and the source module (details.path) "
            "has no __init__.py, so the module's import name depends on how the code runs "
            "(for example pytest's rootdir and import mode, or sys.path), and sem-refactor "
            "cannot determine it safely. If the code imports the modules in "
            "details.import_root, the nearest such directory, by their names relative to "
            "it, as pytest's default prepend import mode does for test files, pass "
            "details.import_root with --source-root in addition to the source roots you "
            "already use (--source-root replaces the default source roots, so list them "
            "too) and preview again. If the directory should be a regular package, add an "
            "empty __init__.py to it instead.",
            id="move_symbol_source_not_in_package",
        ),
        pytest.param(
            "move-symbol",
            "UNSUPPORTED_TARGET",
            "destination_not_in_package",
            "A directory between the source folder and the destination (details.path) has "
            "no __init__.py. sem-refactor does not create it for you: if that directory "
            "should be a regular package, add an empty __init__.py to it and preview "
            "again; otherwise choose a destination inside a package.",
            id="move_symbol_destination_not_in_package",
        ),
        pytest.param(
            "move-file",
            "UNSUPPORTED_TARGET",
            "source_folder_is_package",
            "The source folder (details.path) itself contains __init__.py. Pass the "
            "directory above the top-level package with --source-root and preview again.",
            id="source_folder_is_package",
        ),
        pytest.param(
            "move-file",
            "INVALID_REQUEST",
            "destination_inside_source",
            "A package cannot move into itself. Move it in two steps: first to a free "
            "sibling path (for example pkg/a to pkg/b), then to the final destination "
            "(pkg/b to pkg/a/b). The second move creates the missing pkg/a/__init__.py. "
            "Preview and apply each step. The second move creates pkg/a/__init__.py only "
            "when pkg/a no longer exists; if pkg/a remains (for example with files "
            "sem-refactor does not read, such as __pycache__), add an empty __init__.py "
            "to it before the second move or remove the leftover files.",
            id="destination_inside_source",
        ),
        pytest.param(
            "move-file",
            "DESTINATION_EXISTS",
            "intermediate_exists",
            "This move changes both the directory and the name, and both one-step "
            "intermediate paths already exist. Move in two steps through a free path: "
            "rename first, then move the directory, or the reverse.",
            id="intermediate_exists",
        ),
        pytest.param(
            "move-file",
            "UNSUPPORTED_TARGET",
            "outside_source_folders",
            "The path is outside the Python source folders. Pass --source-root for the "
            "directory that contains the top-level package (repeat it for several) and "
            "preview again.",
            id="outside_source_folders",
        ),
        pytest.param(
            "move-file",
            "UNSUPPORTED_TARGET",
            "source_folder",
            "A source folder itself cannot move. Move the packages or modules inside it.",
            id="source_folder",
        ),
        pytest.param(
            "move-file",
            "UNSUPPORTED_TARGET",
            "init_module",
            "Move the package directory instead of its __init__.py, and do not use "
            "__init__.py as a destination file name.",
            id="init_module",
        ),
        pytest.param(
            "move-file",
            "UNSUPPORTED_TARGET",
            "not_a_module",
            "Pass a .py module or a package directory that contains __init__.py.",
            id="not_a_module",
        ),
        pytest.param(
            "move-file",
            "INVALID_REQUEST",
            "not_a_module_path",
            "The destination must be a .py path for a module or a directory path for a "
            "package, and each part must be a Python identifier that is not a keyword.",
            id="not_a_module_path",
        ),
        pytest.param(
            "move-file",
            "UNSUPPORTED_TARGET",
            "not_in_listing",
            "The source is excluded from the files sem-refactor reads (for example by "
            ".gitignore). Move it by hand, or stop excluding it and preview again.",
            id="not_in_listing",
        ),
        pytest.param(
            "move-file",
            "UNSUPPORTED_TARGET",
            "import_not_rewritten",
            "The engine left an import that still points at the old module (details.path, "
            "details.line), for example inside a function. Change that import to a "
            "module-level absolute import and preview again, or make the move by hand.",
            id="import_not_rewritten",
        ),
        pytest.param(
            "move-file",
            "UNSUPPORTED_TARGET",
            "relative_import_not_rewritten",
            "The engine left a relative import that would resolve differently after the "
            "move (details.path, details.line). Change it to an absolute import and "
            "preview again, or make the move by hand.",
            id="relative_import_not_rewritten",
        ),
        pytest.param("move-file", "UNSUPPORTED_TARGET", "unknown_reason", None, id="unknown"),
        pytest.param("move-file", "UNSUPPORTED_TARGET", None, None, id="missing"),
        pytest.param("move-file", "UNSUPPORTED_TARGET", 42, None, id="non-string"),
        pytest.param("move-symbol", "UNSUPPORTED_TARGET", "init_module", None, id="move-symbol"),
        pytest.param(
            "rename-symbol", "UNSUPPORTED_TARGET", "not_in_listing", None, id="rename-symbol"
        ),
    ],
)
def test_backend_selects_error_hint_by_operation_and_reason(
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
    operation: str,
    code: str,
    reason: str | int | None,
    expected_hint: str | None,
) -> None:
    root = (tmp_path / "target").resolve()
    root.mkdir()
    details: dict[str, object] = {"path": "pkg/a.py", "line": 7}
    if reason is not None:
        details["reason"] = reason
    command = command_for(
        tmp_path / "fake",
        response={
            "protocol": PROTOCOL,
            "ok": False,
            "error": {"code": code, "message": "problem", "details": details},
        },
        returncode=1,
    )
    monkeypatch.setitem(backend.LAUNCHERS, "python", lambda: command)

    with pytest.raises(SemRefactorError) as error:
        backend.run_backend(
            language="python",
            operation=operation,
            root_real=root,
            git_tops=(),
            args={},
            options={},
            state_dir=tmp_path / "state",
            timeout=10,
        )

    assert error.value.code == code
    assert error.value.exit_code == 3
    assert error.value.message == "problem"
    assert error.value.details == details | {
        "backend": {"language": "python", "stderr_tail": "", "returncode": 1}
    }
    assert error.value.hint == (backend.HINTS[code] if expected_hint is None else expected_hint)


def test_keyboard_interrupt_before_popen_returns_reaps_backend(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    root = (tmp_path / "target").resolve()
    root.mkdir()
    state_dir = tmp_path / "state"
    script = tmp_path / "sleeping_backend.py"
    script.write_text("import time\ntime.sleep(30)\n", encoding="utf-8")
    monkeypatch.setitem(backend.LAUNCHERS, "python", lambda: [sys.executable, "-B", str(script)])
    popen = subprocess.Popen
    original_handler = signal.getsignal(signal.SIGINT)
    process: subprocess.Popen[bytes] | None = None

    def interrupt_after_spawn(
        command: list[str],
        *,
        stdin: int,
        stdout: int,
        stderr: int,
        cwd: Path,
        env: Mapping[str, str],
        start_new_session: bool,
    ) -> subprocess.Popen[bytes]:
        nonlocal process
        process = popen(
            command,
            stdin=stdin,
            stdout=stdout,
            stderr=stderr,
            cwd=cwd,
            env=env,
            start_new_session=start_new_session,
        )
        os.kill(os.getpid(), signal.SIGINT)
        return process

    monkeypatch.setattr(backend.subprocess, "Popen", interrupt_after_spawn)
    try:
        with pytest.raises(KeyboardInterrupt):
            backend.run_backend(
                language="python",
                operation="doctor",
                root_real=root,
                git_tops=(),
                args={},
                options={},
                state_dir=state_dir,
                timeout=5,
            )
        assert process is not None
        with pytest.raises(ProcessLookupError):
            os.killpg(process.pid, 0)
        assert process.returncode == -signal.SIGKILL
        assert all(
            stream is not None and stream.closed
            for stream in (process.stdin, process.stdout, process.stderr)
        )
        assert list((state_dir / "tmp").iterdir()) == []
        assert signal.getsignal(signal.SIGINT) is original_handler
    finally:
        if process is not None:
            if process.returncode is None:
                with suppress(ProcessLookupError):
                    os.killpg(process.pid, signal.SIGKILL)
            for stream in (process.stdin, process.stdout, process.stderr):
                if stream is not None:
                    stream.close()
            process.wait()


def test_keyboard_interrupt_before_exchange_reaps_backend(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    root = (tmp_path / "target").resolve()
    root.mkdir()
    child_pid = tmp_path / "child.pid"
    heartbeat = tmp_path / "heartbeat"
    command = command_for(
        tmp_path / "fake",
        response={"protocol": PROTOCOL, "ok": True, "checks": []},
        child={"pid": str(child_pid), "heartbeat": str(heartbeat), "detached": False},
        sleep=30,
    )
    monkeypatch.setitem(backend.LAUNCHERS, "python", lambda: command)
    process: subprocess.Popen[bytes] | None = None

    def interrupt(
        started: subprocess.Popen[bytes], request: Mapping[str, object], deadline: float
    ) -> Never:
        nonlocal process
        process = started
        assert started.stdin is not None
        started.stdin.write(json.dumps(dict(request)).encode())
        started.stdin.close()
        while not heartbeat.exists() and time.monotonic() < deadline:
            time.sleep(0.01)
        assert heartbeat.exists()
        raise KeyboardInterrupt

    monkeypatch.setattr(backend, "_exchange", interrupt)
    try:
        with pytest.raises(KeyboardInterrupt):
            backend.run_backend(
                language="python",
                operation="doctor",
                root_real=root,
                git_tops=(),
                args={},
                options={},
                state_dir=tmp_path / "state",
                timeout=5,
            )
        assert process is not None
        assert process.returncode == -signal.SIGKILL
        with pytest.raises(ChildProcessError):
            os.waitpid(process.pid, os.WNOHANG)
        assert all(
            stream is not None and stream.closed
            for stream in (process.stdin, process.stdout, process.stderr)
        )
        before = heartbeat.stat().st_size
        time.sleep(0.2)
        assert heartbeat.stat().st_size == before
        assert list((tmp_path / "state" / "tmp").iterdir()) == []
    finally:
        if process is not None:
            if process.returncode is None:
                with suppress(ProcessLookupError):
                    os.killpg(process.pid, signal.SIGKILL)
            for stream in (process.stdin, process.stdout, process.stderr):
                if stream is not None:
                    stream.close()
            process.wait()
        if child_pid.exists():
            with suppress(ProcessLookupError):
                os.kill(int(child_pid.read_text(encoding="utf-8")), signal.SIGKILL)


def test_keyboard_interrupt_reports_internal_error_and_reaps_backend(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, capsys: pytest.CaptureFixture[str]
) -> None:
    root = (tmp_path / "target").resolve()
    root.mkdir()
    fake_dir = tmp_path / "fake"
    child_pid = tmp_path / "child.pid"
    heartbeat = tmp_path / "heartbeat"
    command = command_for(
        fake_dir,
        response={"protocol": PROTOCOL, "ok": True, "checks": []},
        child={"pid": str(child_pid), "heartbeat": str(heartbeat), "detached": False},
        sleep=4,
    )
    monkeypatch.setitem(backend.LAUNCHERS, "python", lambda: command)
    select = selectors.DefaultSelector.select

    def interrupt_when_running(
        selector: selectors.DefaultSelector, timeout: float | None = None
    ) -> list[tuple[selectors.SelectorKey, int]]:
        if heartbeat.exists():
            raise KeyboardInterrupt
        return select(selector, timeout)

    def invoke_backend(_root: str, _plan_id: str) -> None:
        backend.run_backend(
            language="python",
            operation="doctor",
            root_real=root,
            git_tops=(),
            args={},
            options={},
            state_dir=tmp_path / "state",
            timeout=10,
        )

    monkeypatch.setattr(selectors.DefaultSelector, "select", interrupt_when_running)
    monkeypatch.setattr(cli, "apply_plan", invoke_backend)
    observation = fake_dir / "observation.json"
    try:
        assert cli.main(["apply", "--root", str(root), "--plan", "unused"]) == 1
        captured = capsys.readouterr()
        envelope = json.loads(captured.out)
        assert envelope["error"]["code"] == "INTERNAL_ERROR"
        assert "KeyboardInterrupt" in captured.err
        process_pid = json.loads(observation.read_bytes())["pid"]
        with pytest.raises(ChildProcessError):
            os.waitpid(process_pid, os.WNOHANG)
        before = heartbeat.stat().st_size
        time.sleep(0.2)
        assert heartbeat.stat().st_size == before
        assert list((tmp_path / "state" / "tmp").iterdir()) == []
    finally:
        if observation.exists():
            process_pid = json.loads(observation.read_bytes())["pid"]
            with suppress(ChildProcessError):
                if os.waitpid(process_pid, os.WNOHANG) == (0, 0):
                    os.killpg(process_pid, signal.SIGKILL)
                    os.waitpid(process_pid, 0)
        if child_pid.exists():
            with suppress(ProcessLookupError):
                os.kill(int(child_pid.read_text(encoding="utf-8")), signal.SIGKILL)

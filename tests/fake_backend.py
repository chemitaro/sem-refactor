"""Scripted backend for integration tests, copied into each test's temporary directory."""

import json
import os
import shutil
import subprocess
import sys
import time
from pathlib import Path

HEARTBEAT_LIFETIME_SECONDS = 30

HEARTBEAT = f"""
import fcntl
import os
import sys
import time
from pathlib import Path

Path(sys.argv[1]).write_text(str(os.getpid()), encoding="utf-8")
deadline = time.monotonic() + {HEARTBEAT_LIFETIME_SECONDS}
with Path(sys.argv[2]).open("ab", buffering=0) as stream:
    fcntl.flock(stream, fcntl.LOCK_EX)
    while time.monotonic() < deadline:
        stream.write(b".")
        time.sleep(0.05)
"""


def command_for(directory: Path, **settings: object) -> list[str]:
    directory.mkdir()
    script = directory / "script.json"
    fake = directory / "fake_backend.py"
    shutil.copyfile(Path(__file__), fake)
    script.write_text(
        json.dumps({"observation": str(directory / "observation.json"), **settings}),
        encoding="utf-8",
    )
    return [sys.executable, "-I", "-B", str(fake), str(script)]


def main() -> None:
    script = json.loads(Path(sys.argv[1]).read_bytes())
    request = json.load(sys.stdin)
    observation = {"cwd": os.getcwd(), "pid": os.getpid(), "request": request}
    if script.get("check_tmpdir"):
        observation = {"tmpdir_matches_cwd": os.environ.get("TMPDIR") == os.getcwd()}
    if "timeout_limit_ms" in script:
        timeout = os.environ.get("SEM_REFACTOR_BACKEND_TIMEOUT_MS", "")
        observation["timeout_in_range"] = (
            timeout.isdecimal() and 0 < int(timeout) <= script["timeout_limit_ms"]
        )
    Path(script["observation"]).write_text(json.dumps(observation), encoding="utf-8")
    child = script.get("child")
    if child:
        subprocess.Popen(
            [sys.executable, "-I", "-B", "-c", HEARTBEAT, child["pid"], child["heartbeat"]],
            stdin=subprocess.DEVNULL,
            start_new_session=child["detached"],
        )
        heartbeat = Path(child["heartbeat"])
        deadline = time.monotonic() + 4
        while time.monotonic() < deadline:
            if heartbeat.exists() and heartbeat.stat().st_size > 0:
                break
            time.sleep(0.01)
    if "stdout_hex" in script:
        sys.stdout.buffer.write(bytes.fromhex(script["stdout_hex"]))
    else:
        print(json.dumps(script["response"]))
    sys.stderr.write(script.get("stderr", ""))
    sys.stderr.flush()
    time.sleep(script.get("sleep", 0))
    sys.exit(script.get("returncode", 0))


if __name__ == "__main__":
    main()

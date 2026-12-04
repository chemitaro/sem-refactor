from pathlib import Path
from typing import cast

import pytest

from sem_refactor import changeplan
from sem_refactor.errors import SemRefactorError

HASH = "sha256:" + "a" * 64


def payload(**changes: object) -> dict[str, object]:
    return {
        "edits": [],
        "moves": [],
        "creates": [],
        "deletes": [],
        "base_hashes": {},
        "warnings": [],
        "conflicts": [],
        **changes,
    }


@pytest.mark.parametrize(
    "invalid",
    [
        {},
        payload(extra=True),
        payload(edits=[{"path": "x", "new_content": 1}]),
        payload(edits=[{"path": "x", "new_content": "\ud800"}]),
        payload(moves=[{"from": "a", "to": 1}]),
        payload(creates=[{"path": "x", "content": "", "extra": True}]),
        payload(deletes=["x"]),
        payload(base_hashes={"x": "sha256:" + "A" * 64}),
        payload(warnings=[{"code": "c", "message": "m", "line": True}]),
        payload(warnings=[{"code": "c", "message": "m", "line": 0}]),
        payload(conflicts=["x"]),
        payload(leftover_patterns=[1]),
        payload(engine={"name": "engine"}),
    ],
)
def test_rejects_protocol_shape(invalid: object) -> None:
    with pytest.raises(SemRefactorError) as error:
        changeplan.parse_change_plan(invalid)
    assert error.value.code == "BACKEND_PROTOCOL_ERROR"
    assert isinstance(error.value.details["field"], str)


def test_parses_edit_followed_by_move(tmp_path: Path) -> None:
    plan = changeplan.parse_change_plan(
        payload(
            edits=[{"path": "a.py", "new_content": "名\r\n"}],
            moves=[{"from": "a.py", "to": "b.py"}],
            base_hashes={"a.py": HASH},
        )
    )
    changeplan.check_sources(tmp_path, plan)
    assert plan.pre_paths == ("a.py",)
    assert plan.edits[0].new_content == "名\r\n"
    assert plan.moves[0].destination == "b.py"


@pytest.mark.parametrize(
    "invalid",
    [
        payload(creates=[{"path": "x", "content": ""}, {"path": "x", "content": ""}]),
        payload(edits=[{"path": "x", "new_content": ""}], deletes=[{"path": "x"}]),
        payload(moves=[{"from": "x", "to": "y"}], deletes=[{"path": "x"}]),
        payload(edits=[{"path": "x", "new_content": ""}]),
        payload(
            edits=[{"path": "actual/x", "new_content": ""}],
            moves=[{"from": "alias/x", "to": "y"}],
            base_hashes={"actual/x": HASH, "alias/x": HASH},
        ),
    ],
)
def test_rejects_protocol_conditions(tmp_path: Path, invalid: object) -> None:
    (tmp_path / "actual").mkdir()
    (tmp_path / "alias").symlink_to("actual", target_is_directory=True)
    with pytest.raises(SemRefactorError) as error:
        changeplan.check_sources(tmp_path.resolve(), changeplan.parse_change_plan(invalid))
    assert error.value.code == "BACKEND_PROTOCOL_ERROR"


@pytest.mark.parametrize(
    ("invalid", "reason"),
    [
        (payload(creates=[{"path": "occupied", "content": ""}]), "destination_exists"),
        (payload(creates=[{"path": "occupied/leaf", "content": ""}]), "destination_exists"),
        (
            payload(
                creates=[{"path": "actual/x", "content": ""}, {"path": "alias/x", "content": ""}]
            ),
            "duplicate_destination",
        ),
        (
            payload(
                moves=[{"from": "occupied", "to": "new"}],
                creates=[{"path": "new", "content": ""}],
                base_hashes={"occupied": HASH},
            ),
            "duplicate_destination",
        ),
        (
            payload(creates=[{"path": "new", "content": ""}, {"path": "new/x", "content": ""}]),
            "destination_is_directory_of_other",
        ),
        (
            payload(
                moves=[{"from": "occupied", "to": "second"}, {"from": "second", "to": "occupied"}],
                base_hashes={"occupied": HASH, "second": HASH},
            ),
            "destination_exists",
        ),
        (
            payload(
                moves=[{"from": "occupied", "to": "second"}, {"from": "second", "to": "third"}],
                base_hashes={"occupied": HASH, "second": HASH},
            ),
            "destination_exists",
        ),
        (payload(conflicts=[{"path": "x", "explanation": "ambiguity"}]), "backend_conflict"),
    ],
)
def test_rejects_destination_conflicts(tmp_path: Path, invalid: object, reason: str) -> None:
    (tmp_path / "occupied").touch()
    (tmp_path / "second").touch()
    (tmp_path / "actual").mkdir()
    (tmp_path / "alias").symlink_to("actual", target_is_directory=True)

    with pytest.raises(SemRefactorError) as error:
        changeplan.check_destinations(tmp_path.resolve(), changeplan.parse_change_plan(invalid))
    assert error.value.code == "PLAN_CONFLICT"
    (conflict,) = cast(list[dict[str, object]], error.value.details["conflicts"])
    assert conflict["reason"] == reason
    if reason == "backend_conflict":
        assert conflict == {
            "path": "x",
            "reason": reason,
            "backend": {"path": "x", "explanation": "ambiguity"},
        }


def test_case_rules(tmp_path: Path) -> None:
    package = tmp_path / "pkg"
    package.mkdir()
    (package / "a.py").touch()
    (tmp_path / "source.py").touch()
    if not (tmp_path / "PKG").is_dir():
        pytest.skip("Filesystem distinguishes case")

    root = tmp_path.resolve()
    for source, destination in [("pkg/a.py", "pkg/A.py"), ("source.py", "PKG/a-new.py")]:
        plan = changeplan.parse_change_plan(
            payload(moves=[{"from": source, "to": destination}], base_hashes={source: HASH})
        )
        changeplan.check_destinations(root, plan)

    plan = changeplan.parse_change_plan(
        payload(moves=[{"from": "pkg/a.py", "to": "PKG/a.py"}], base_hashes={"pkg/a.py": HASH})
    )
    with pytest.raises(SemRefactorError) as error:
        changeplan.check_destinations(root, plan)
    assert error.value.details == {
        "conflicts": [{"path": "PKG/a.py", "reason": "case_only_directory_rename"}]
    }

    colliding_creates = changeplan.parse_change_plan(
        payload(creates=[{"path": "new.py", "content": ""}, {"path": "New.py", "content": ""}])
    )
    with pytest.raises(SemRefactorError) as error:
        changeplan.check_destinations(root, colliding_creates)
    assert error.value.details == {
        "conflicts": [{"path": "New.py", "reason": "duplicate_destination"}]
    }

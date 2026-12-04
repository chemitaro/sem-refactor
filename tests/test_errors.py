import pytest

from sem_refactor import errors


def test_error_table() -> None:
    expected = {
        1: "INTERNAL_ERROR",
        2: "INVALID_ARGUMENT LANGUAGE_AMBIGUOUS PLAN_NOT_FOUND",
        3: (
            "SYMBOL_NOT_FOUND SYMBOL_AMBIGUOUS DESTINATION_EXISTS NAME_CONFLICT MOVE_BREAKS_BARREL "
            "UNSUPPORTED_SYNTAX UNSUPPORTED_TARGET INVALID_REQUEST PLAN_STALE "
            "PLAN_CONFLICT PLAN_ALREADY_APPLIED PATH_OUTSIDE_ROOT PATH_IS_SYMLINK "
            "STATE_DIR_INSIDE_TARGET APPLY_LOCKED SKILL_CONFLICT SKILL_TARGET_UNSAFE"
        ),
        4: (
            "UNSUPPORTED_ENGINE ENGINE_ERROR BACKEND_RACE BACKEND_START_FAILED "
            "BACKEND_TIMEOUT BACKEND_PROTOCOL_ERROR STATE_DIR_UNWRITABLE"
        ),
        5: "APPLY_FAILED_ROLLED_BACK",
        6: "APPLY_FAILED_PARTIAL BACKUP_CORRUPT",
    }
    table = {code: status for status, codes in expected.items() for code in codes.split()}
    assert table == errors.ERROR_EXIT_CODES
    for code, status in table.items():
        assert errors.SemRefactorError(code, "message").exit_code == status
    with pytest.raises(ValueError):
        errors.SemRefactorError("UNKNOWN", "message")

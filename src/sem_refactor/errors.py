from collections.abc import Mapping
from types import MappingProxyType

ERROR_EXIT_CODES: Mapping[str, int] = MappingProxyType(
    {
        "INTERNAL_ERROR": 1,
        "INVALID_ARGUMENT": 2,
        "LANGUAGE_AMBIGUOUS": 2,
        "PLAN_NOT_FOUND": 2,
        "SYMBOL_NOT_FOUND": 3,
        "SYMBOL_AMBIGUOUS": 3,
        "DESTINATION_EXISTS": 3,
        "NAME_CONFLICT": 3,
        "MOVE_BREAKS_BARREL": 3,
        "UNSUPPORTED_SYNTAX": 3,
        "UNSUPPORTED_TARGET": 3,
        "INVALID_REQUEST": 3,
        "PLAN_STALE": 3,
        "PLAN_CONFLICT": 3,
        "PLAN_ALREADY_APPLIED": 3,
        "PATH_OUTSIDE_ROOT": 3,
        "PATH_IS_SYMLINK": 3,
        "STATE_DIR_INSIDE_TARGET": 3,
        "APPLY_LOCKED": 3,
        "SKILL_CONFLICT": 3,
        "SKILL_TARGET_UNSAFE": 3,
        "UNSUPPORTED_ENGINE": 4,
        "ENGINE_ERROR": 4,
        "BACKEND_RACE": 4,
        "BACKEND_START_FAILED": 4,
        "BACKEND_TIMEOUT": 4,
        "BACKEND_PROTOCOL_ERROR": 4,
        "STATE_DIR_UNWRITABLE": 4,
        "APPLY_FAILED_ROLLED_BACK": 5,
        "APPLY_FAILED_PARTIAL": 6,
        "BACKUP_CORRUPT": 6,
    }
)


class SemRefactorError(Exception):
    def __init__(
        self,
        code: str,
        message: str,
        *,
        hint: str | None = None,
        details: Mapping[str, object] | None = None,
    ) -> None:
        if code not in ERROR_EXIT_CODES:
            raise ValueError(f"Unknown error code: {code}")
        super().__init__(message)
        self.code = code
        self.message = message
        self.hint = hint
        self.details = dict(details or {})

    @property
    def exit_code(self) -> int:
        return ERROR_EXIT_CODES[self.code]

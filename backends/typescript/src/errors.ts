type ErrorCode =
  | "SYMBOL_NOT_FOUND"
  | "SYMBOL_AMBIGUOUS"
  | "DESTINATION_EXISTS"
  | "NAME_CONFLICT"
  | "MOVE_BREAKS_BARREL"
  | "UNSUPPORTED_SYNTAX"
  | "UNSUPPORTED_TARGET"
  | "INVALID_REQUEST"
  | "UNSUPPORTED_ENGINE"
  | "ENGINE_ERROR"
  | "BACKEND_RACE";

export class BackendError extends Error {
  constructor(
    readonly code: ErrorCode,
    message: string,
    readonly details: Record<string, unknown> = {},
  ) {
    super(message);
  }
}

export function invalid(field: string): never {
  throw new BackendError("INVALID_REQUEST", "Invalid backend request", {
    field,
  });
}

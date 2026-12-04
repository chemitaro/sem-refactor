export const backendTimeoutEnv = "SEM_REFACTOR_BACKEND_TIMEOUT_MS";

let deadline: number | undefined;

export function initializeDeadline(
  value = process.env[backendTimeoutEnv],
): void {
  deadline =
    value && /^[1-9][0-9]*$/.test(value)
      ? performance.now() + Number(value)
      : undefined;
}

export function requestTimeout(): number {
  if (deadline === undefined) return 100_000;
  return Math.min(
    2_147_483_647,
    Math.max(0, deadline - performance.now()) + 1000,
  );
}

import { readFileSync } from "node:fs";
import { BackendError, invalid } from "./errors.js";
import { parseRequest, protocol } from "./request.js";

async function main(): Promise<void> {
  let response: object;
  try {
    let input: Buffer;
    try {
      input = readFileSync(0);
    } catch {
      return invalid("stdin");
    }
    parseRequest(input);
    throw new BackendError(
      "UNSUPPORTED_TARGET",
      "Operation is not implemented",
      {
        reason: "not_implemented",
      },
    );
  } catch (error) {
    const failure =
      error instanceof BackendError
        ? error
        : new BackendError(
            "ENGINE_ERROR",
            error instanceof Error ? error.message : String(error),
          );
    if (!(error instanceof BackendError)) console.error(error);
    response = {
      protocol,
      ok: false,
      error: {
        code: failure.code,
        message: failure.message,
        details: failure.details,
      },
    };
  }
  await new Promise<void>((resolve, reject) => {
    process.stdout.write(`${JSON.stringify(response)}\n`, (error) => {
      if (error) reject(error);
      else resolve();
    });
  });
  process.exitCode = 1;
}

await main();

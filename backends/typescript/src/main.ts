import { readFileSync } from "node:fs";
import { initializeDeadline } from "./deadline.js";
import { doctor } from "./doctor.js";
import { BackendError, invalid } from "./errors.js";
import { moveFile } from "./movefile.js";
import { moveSymbol } from "./movesymbol.js";
import { rename } from "./rename.js";
import { parseRequest, protocol } from "./request.js";

async function main(): Promise<void> {
  initializeDeadline();
  let response: object;
  let exitCode = 0;
  try {
    let input: Buffer;
    try {
      input = readFileSync(0);
    } catch {
      return invalid("stdin");
    }
    const request = parseRequest(input);
    if (request.operation === "doctor") {
      response = { protocol, ok: true, checks: await doctor(request) };
    } else if (request.operation === "rename-symbol") {
      response = { protocol, ok: true, plan: await rename(request) };
    } else if (request.operation === "move-file") {
      response = { protocol, ok: true, plan: await moveFile(request) };
    } else {
      response = { protocol, ok: true, plan: await moveSymbol(request) };
    }
  } catch (error) {
    exitCode = 1;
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
  process.exitCode = exitCode;
}

await main();

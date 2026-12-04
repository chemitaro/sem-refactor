// Generated file. Rebuild with pnpm run build in backends/typescript.

// src/main.ts
import { readFileSync } from "node:fs";

// src/errors.ts
var BackendError = class extends Error {
  constructor(code, message, details = {}) {
    super(message);
    this.code = code;
    this.details = details;
  }
  code;
  details;
};
function invalid(field) {
  throw new BackendError("INVALID_REQUEST", "Invalid backend request", {
    field
  });
}

// src/request.ts
import { realpathSync, statSync } from "node:fs";
import { isAbsolute } from "node:path";
var protocol = "sem-refactor.backend/v1";
var argumentKeys = {
  "move-file": ["from", "to"],
  "move-symbol": ["from", "symbol", "to"],
  "rename-symbol": ["file", "symbol", "new_name"],
  doctor: []
};
function isObject(value) {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}
function hasKeys(value, keys) {
  return Object.keys(value).length === keys.length && keys.every((key) => Object.hasOwn(value, key));
}
function isNonemptyString(value) {
  return typeof value === "string" && value.length > 0;
}
function validateRoot(root) {
  if (typeof root !== "string" || !isAbsolute(root)) invalid("root");
  try {
    if (realpathSync(root) === root && statSync(root).isDirectory())
      return root;
  } catch {
    invalid("root");
  }
  return invalid("root");
}
function readStartedAt(source, parsed) {
  const field = "started_at_ns";
  if (typeof parsed !== "number" || !Number.isInteger(parsed) || parsed < 0)
    invalid(field);
  const tokens = /"(?:[^"\\]|\\.)*"|[{}[\]]/g;
  const integer = /\s*:\s*(\d+)\s*[,}]/y;
  let depth = 0;
  let timestamp;
  for (const match of source.matchAll(tokens)) {
    const token = match[0];
    if (token === "{" || token === "[") depth++;
    else if (token === "}" || token === "]") depth--;
    else if (depth === 1 && JSON.parse(token) === field) {
      const end = match.index + token.length;
      if (!/^\s*:/.test(source.slice(end))) continue;
      integer.lastIndex = end;
      const digits = integer.exec(source)?.[1];
      if (timestamp !== void 0 || token !== '"started_at_ns"' || digits === void 0) {
        invalid(field);
      }
      timestamp = BigInt(digits);
    }
  }
  return timestamp ?? invalid(field);
}
function parseRequest(input) {
  let source;
  let value;
  try {
    source = new TextDecoder("utf-8", { fatal: true, ignoreBOM: true }).decode(
      input
    );
    value = JSON.parse(source);
  } catch {
    return invalid("stdin");
  }
  if (!isObject(value)) invalid("stdin");
  const requestKeys = [
    "protocol",
    "operation",
    "root",
    "args",
    "options",
    "started_at_ns"
  ];
  for (const key of requestKeys) {
    if (!Object.hasOwn(value, key)) invalid(key);
  }
  for (const key of Object.keys(value)) {
    if (!requestKeys.includes(key)) invalid(key);
  }
  if (value.protocol !== protocol) invalid("protocol");
  const operation = value.operation;
  if (typeof operation !== "string" || !Object.hasOwn(argumentKeys, operation))
    invalid("operation");
  const root = validateRoot(value.root);
  const args = value.args;
  if (!isObject(args) || !hasKeys(args, argumentKeys[operation]))
    invalid("args");
  for (const [key, argument] of Object.entries(args)) {
    if (!isNonemptyString(argument)) invalid(`args.${key}`);
  }
  const options = value.options;
  if (!isObject(options)) invalid("options");
  for (const key of Object.keys(options)) {
    if (key !== "tsconfigs") invalid(`options.${key}`);
  }
  const tsconfigs = options.tsconfigs;
  if (tsconfigs !== void 0 && (!Array.isArray(tsconfigs) || !tsconfigs.every(isNonemptyString))) {
    invalid("options.tsconfigs");
  }
  const startedAtNs = readStartedAt(source, value.started_at_ns);
  return { operation, root, args, options, startedAtNs };
}

// src/main.ts
async function main() {
  let response;
  try {
    let input;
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
        reason: "not_implemented"
      }
    );
  } catch (error) {
    const failure = error instanceof BackendError ? error : new BackendError(
      "ENGINE_ERROR",
      error instanceof Error ? error.message : String(error)
    );
    if (!(error instanceof BackendError)) console.error(error);
    response = {
      protocol,
      ok: false,
      error: {
        code: failure.code,
        message: failure.message,
        details: failure.details
      }
    };
  }
  await new Promise((resolve, reject) => {
    process.stdout.write(`${JSON.stringify(response)}
`, (error) => {
      if (error) reject(error);
      else resolve();
    });
  });
  process.exitCode = 1;
}
await main();

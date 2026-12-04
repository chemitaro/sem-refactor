import { realpathSync, statSync } from "node:fs";
import { isAbsolute } from "node:path";
import { invalid } from "./errors.js";

export const protocol = "sem-refactor.backend/v1";

const argumentKeys = {
  "move-file": ["from", "to"],
  "move-symbol": ["from", "symbol", "to"],
  "rename-symbol": ["file", "symbol", "new_name"],
  doctor: [],
} as const;

type Operation = keyof typeof argumentKeys;
type Options = { tsconfigs?: string[] };
export type RequestFor<T extends Operation> = {
  operation: T;
  args: Record<(typeof argumentKeys)[T][number], string>;
  root: string;
  options: Options;
  startedAtNs: bigint;
};
type Request = { [T in Operation]: RequestFor<T> }[Operation];

function isObject(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

function hasKeys(
  value: Record<string, unknown>,
  keys: readonly string[],
): boolean {
  return (
    Object.keys(value).length === keys.length &&
    keys.every((key) => Object.hasOwn(value, key))
  );
}

function isNonemptyString(value: unknown): value is string {
  return typeof value === "string" && value.length > 0;
}

function validateRoot(root: unknown): string {
  if (typeof root !== "string" || !isAbsolute(root)) invalid("root");
  try {
    if (realpathSync(root) === root && statSync(root).isDirectory())
      return root;
  } catch {
    invalid("root");
  }
  return invalid("root");
}

function readStartedAt(source: string, parsed: unknown): bigint {
  const field = "started_at_ns";
  if (typeof parsed !== "number" || !Number.isInteger(parsed) || parsed < 0)
    invalid(field);

  // Walk the JSON tokens after JSON.parse has validated their syntax. Only a
  // top-level key can supply the timestamp, and duplicate keys are rejected.
  const tokens = /"(?:[^"\\]|\\.)*"|[{}[\]]/g;
  const integer = /\s*:\s*(\d+)\s*[,}]/y;
  let depth = 0;
  let timestamp: bigint | undefined;
  for (const match of source.matchAll(tokens)) {
    const token = match[0];
    if (token === "{" || token === "[") depth++;
    else if (token === "}" || token === "]") depth--;
    else if (depth === 1 && JSON.parse(token) === field) {
      const end = match.index + token.length;
      if (!/^\s*:/.test(source.slice(end))) continue;
      integer.lastIndex = end;
      const digits = integer.exec(source)?.[1];
      if (
        timestamp !== undefined ||
        token !== '"started_at_ns"' ||
        digits === undefined
      ) {
        invalid(field);
      }
      timestamp = BigInt(digits);
    }
  }
  return timestamp ?? invalid(field);
}

export function parseRequest(input: Uint8Array): Request {
  let source: string;
  let value: unknown;
  try {
    source = new TextDecoder("utf-8", { fatal: true, ignoreBOM: true }).decode(
      input,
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
    "started_at_ns",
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
  if (!isObject(args) || !hasKeys(args, argumentKeys[operation as Operation]))
    invalid("args");
  for (const [key, argument] of Object.entries(args)) {
    if (!isNonemptyString(argument)) invalid(`args.${key}`);
  }
  const options = value.options;
  if (!isObject(options)) invalid("options");
  for (const key of Object.keys(options)) {
    if (key !== "tsconfigs") invalid(`options.${key}`);
  }
  const tsconfigs: unknown = options.tsconfigs;
  if (
    tsconfigs !== undefined &&
    (!Array.isArray(tsconfigs) || !tsconfigs.every(isNonemptyString))
  ) {
    invalid("options.tsconfigs");
  }
  const startedAtNs = readStartedAt(source, value.started_at_ns);
  // The exact fields and string values were validated for this operation above.
  return { operation, root, args, options, startedAtNs } as Request;
}

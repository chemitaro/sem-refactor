import { mkdtempSync, realpathSync, rmSync, symlinkSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { afterAll, expect, test } from "vitest";
import { parseRequest, protocol } from "../src/request.js";

const root = realpathSync(mkdtempSync(join(tmpdir(), "sem-refactor-request-")));
afterAll(() => rmSync(root, { recursive: true, force: true }));

const request = {
  protocol,
  operation: "rename-symbol",
  root,
  args: { file: "a.ts", symbol: "before", new_name: "after" },
  options: {},
  started_at_ns: 0,
};

function parse(value: Record<string, unknown>) {
  return parseRequest(Buffer.from(JSON.stringify(value)));
}

test("reads an exact nanosecond timestamp above the safe-integer range", () => {
  const source = JSON.stringify(request).replace(
    '"started_at_ns":0',
    '"started_at_ns":9007199254740993',
  );
  expect(parseRequest(Buffer.from(source))).toMatchObject({
    startedAtNs: 9007199254740993n,
  });
});

test.each([
  ["root", "."],
  ["root", join(root, "missing")],
  ["operation", "unknown"],
  ["protocol", "sem-refactor.backend/v2"],
  ["options", { typo: [] }],
  ["options", { tsconfigs: "tsconfig.json" }],
  ["options", { tsconfigs: [1] }],
  ["options", { tsconfigs: [""] }],
  ["args", { file: "a.ts", symbol: "before", to: "after" }],
  ["args", { file: "a.ts", symbol: "before", new_name: "" }],
  ["started_at_ns", "0"],
  ["started_at_ns", -1],
  ["started_at_ns", 0.5],
  ["started_at_ns", undefined],
  ["extra", true],
])("rejects an invalid %s", (key, value) => {
  expect(() => parse({ ...request, [key]: value })).toThrow(
    expect.objectContaining({
      code: "INVALID_REQUEST",
    }),
  );
});

test("rejects a directory alias", () => {
  const alias = join(root, "alias");
  symlinkSync(root, alias, "dir");
  expect(() => parse({ ...request, root: alias })).toThrow(
    expect.objectContaining({
      code: "INVALID_REQUEST",
      details: { field: "root" },
    }),
  );
});

test.each([
  '0,"started_at_ns":1',
  '0,"started_at_ns":1e0',
  '0,"started_at_\\u006es":0',
  "1e0",
  "0.0",
  "-0",
])("rejects noncanonical or duplicate timestamp tokens (%s)", (tokens) => {
  const source = JSON.stringify(request).replace(
    '"started_at_ns":0',
    `"started_at_ns":${tokens}`,
  );
  expect(() => parseRequest(Buffer.from(source))).toThrow(
    expect.objectContaining({
      code: "INVALID_REQUEST",
      details: { field: "started_at_ns" },
    }),
  );
});

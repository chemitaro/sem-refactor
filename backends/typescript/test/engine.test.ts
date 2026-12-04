import { spawnSync } from "node:child_process";
import {
  mkdirSync,
  mkdtempSync,
  realpathSync,
  rmSync,
  writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { afterEach, beforeEach, expect, test } from "vitest";
import { resolveEngine, supportsNode } from "../src/engine.js";

let parent: string;
let root: string;
beforeEach(() => {
  parent = realpathSync(mkdtempSync(join(tmpdir(), "sem-engine-")));
  root = join(parent, "project");
  mkdirSync(root);
});
afterEach(() => rmSync(parent, { recursive: true, force: true }));

function writeEngine(
  directory: string,
  version = "6.0.3",
  server = true,
): string {
  const packageDir = join(directory, "node_modules/typescript");
  mkdirSync(join(packageDir, "lib"), { recursive: true });
  writeFileSync(
    join(packageDir, "package.json"),
    JSON.stringify({ name: "typescript", version }),
  );
  if (server) writeFileSync(join(packageDir, "lib/tsserver.js"), "");
  return packageDir;
}

test.each([
  ["19.9.0", false],
  ["20.0.0", true],
  ["24.21.0", true],
])("checks Node.js %s against the minimum", (version, supported) =>
  expect(supportsNode(version)).toBe(supported));

test("rejects an installation above the root unless it is in the Git worktree", () => {
  const packageDir = writeEngine(parent);
  const tsserverPath = join(packageDir, "lib/tsserver.js");
  expect(() => resolveEngine(root)).toThrow(
    expect.objectContaining({
      code: "UNSUPPORTED_ENGINE",
      details: { reason: "outside_root", path: tsserverPath },
    }),
  );
  expect(spawnSync("git", ["init", "-q", parent]).status).toBe(0);
  expect(resolveEngine(root)).toEqual({
    packageDir,
    tsserverPath,
    version: "6.0.3",
  });
});

test.each([
  ["5.0.4", true, "version"],
  ["7.0.2", true, "version"],
  ["6.0.3", false, "tsserver_missing"],
])("rejects unusable TypeScript %s (server present: %s)", (version, server, reason) => {
  writeEngine(root, version, server);
  expect(() => resolveEngine(root)).toThrow(
    expect.objectContaining({
      code: "UNSUPPORTED_ENGINE",
      details: expect.objectContaining({ reason }),
    }),
  );
});

test("distinguishes a missing installation", () => {
  expect(() => resolveEngine(root)).toThrow(
    expect.objectContaining({
      code: "UNSUPPORTED_ENGINE",
      details: { reason: "not_found" },
    }),
  );
});

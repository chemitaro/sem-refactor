import {
  mkdirSync,
  mkdtempSync,
  realpathSync,
  rmSync,
  symlinkSync,
  writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { afterEach, beforeEach, expect, test } from "vitest";
import { defaultConfigFor, discoverConfigs } from "../src/tsconfig.js";

let parent: string;
let root: string;
beforeEach(() => {
  parent = realpathSync(mkdtempSync(join(tmpdir(), "sem-config-")));
  root = join(parent, "project");
  mkdirSync(root);
});
afterEach(() => rmSync(parent, { recursive: true, force: true }));

function file(directory: string, name: string): string {
  const path = join(root, directory);
  mkdirSync(path, { recursive: true });
  const config = join(path, name);
  writeFileSync(config, "{}");
  return config;
}

test("discovers standard and named configurations without traversing skipped directories", () => {
  const explicit = file("src", "custom.json");
  file("", "tsconfig.base.json");
  file("src", "jsconfig.json");
  file("node_modules/dep", "tsconfig.json");
  file(".git", "tsconfig.json");
  const outside = file("../outside", "tsconfig.json");
  symlinkSync(join(outside, ".."), join(root, "linked"), "dir");

  expect(discoverConfigs(root, [explicit, "src/custom.json"])).toEqual([
    "src/custom.json",
    "src/jsconfig.json",
    "tsconfig.base.json",
  ]);
  for (const value of [
    outside,
    "src/../tsconfig.base.json",
    "linked/tsconfig.json",
    "src",
  ]) {
    expect(() => discoverConfigs(root, [value])).toThrow(
      expect.objectContaining({
        code: "INVALID_REQUEST",
        details: { tsconfig: value },
      }),
    );
  }
});

test("selects the nearest standard configuration and prefers tsconfig within a directory", () => {
  expect(() => defaultConfigFor(root, "src/index.ts")).toThrow(
    expect.objectContaining({
      code: "UNSUPPORTED_TARGET",
      details: { reason: "no_tsconfig" },
    }),
  );
  file("", "tsconfig.json");
  file("src", "jsconfig.json");
  expect(defaultConfigFor(root, "src/index.ts")).toBe("src/jsconfig.json");
  const selected = file("src", "tsconfig.json");
  expect(defaultConfigFor(root, "src/index.ts", [selected])).toBe(
    "src/tsconfig.json",
  );
  expect(() =>
    defaultConfigFor(root, "src/index.ts", ["tsconfig.json"]),
  ).toThrow(
    expect.objectContaining({
      code: "UNSUPPORTED_TARGET",
      details: {
        reason: "tsconfig_context_not_supported",
        tsconfigs: ["tsconfig.json"],
      },
    }),
  );
});

import { execFileSync } from "node:child_process";
import {
  existsSync,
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
import { planMovePaths } from "../src/paths.js";

let root: string;
beforeEach(() => {
  root = realpathSync(mkdtempSync(join(tmpdir(), "sem-move-paths-")));
});
afterEach(() => rmSync(root, { recursive: true, force: true }));

test("validates the shape of both paths before reading the source", () => {
  expect(() => planMovePaths(root, "missing.ts", "../out.ts")).toThrow(
    expect.objectContaining({
      code: "INVALID_REQUEST",
      details: { field: "to" },
    }),
  );
});

test("expands a directory into sorted file moves and reports empty subdirectories", () => {
  mkdirSync(join(root, "src/a/empty"), { recursive: true });
  writeFileSync(join(root, "src/z.ts"), "");
  writeFileSync(join(root, "src/a/main.ts"), "");
  expect(planMovePaths(root, "src", "lib")).toMatchObject({
    isDirectory: true,
    moves: [
      { from: "src/a/main.ts", to: "lib/a/main.ts" },
      { from: "src/z.ts", to: "lib/z.ts" },
    ],
    warnings: [{ code: "EMPTY_DIRECTORY_NOT_MOVED", path: "src/a/empty" }],
  });
});

test.each([
  ["/src/a.ts", "dest", "from"],
  ["src/./a.ts", "dest", "from"],
  ["src//a.ts", "dest", "from"],
  ["src", "src", "to"],
  ["src", "src/sub", "to"],
])("rejects noncanonical or overlapping paths %s -> %s", (from, to, field) => {
  expect(() => planMovePaths(root, from, to)).toThrow(
    expect.objectContaining({ code: "INVALID_REQUEST", details: { field } }),
  );
});

test.each([
  ["node_modules/a.ts", "new.ts", "node_modules/a.ts"],
  ["a.ts", "src/node_modules/new.ts", "src/node_modules/new.ts"],
])("rejects dependency paths %s -> %s", (from, to, path) => {
  expect(() => planMovePaths(root, from, to)).toThrow(
    expect.objectContaining({
      code: "UNSUPPORTED_TARGET",
      details: { reason: "outside_project", path },
    }),
  );
});

test("rejects a missing source, symlink, or FIFO as an invalid source", () => {
  writeFileSync(join(root, "regular.ts"), "");
  symlinkSync("regular.ts", join(root, "link.ts"));
  execFileSync("mkfifo", [join(root, "pipe")]);
  for (const from of ["missing.ts", "link.ts", "pipe"]) {
    expect(() => planMovePaths(root, from, "dest.ts")).toThrow(
      expect.objectContaining({
        code: "INVALID_REQUEST",
        details: { field: "from" },
      }),
    );
  }
});

test("rejects an empty tree and a tree containing a symlink", () => {
  mkdirSync(join(root, "src"));
  expect(() => planMovePaths(root, "src", "lib")).toThrow(
    expect.objectContaining({
      code: "UNSUPPORTED_TARGET",
      details: expect.objectContaining({ reason: "empty_directory" }),
    }),
  );
  symlinkSync("absent", join(root, "src/link"));
  expect(() => planMovePaths(root, "src", "lib")).toThrow(
    expect.objectContaining({
      code: "UNSUPPORTED_TARGET",
      details: { reason: "not_regular_file", path: "src/link" },
    }),
  );
});

test("finds occupied destinations and non-directory ancestors, including broken symlinks", () => {
  writeFileSync(join(root, "a.ts"), "");
  writeFileSync(join(root, "file"), "");
  mkdirSync(join(root, "dir"));
  symlinkSync("dir", join(root, "dir-link"));
  symlinkSync("file", join(root, "file-link"));
  symlinkSync("missing", join(root, "broken"));
  for (const to of [
    "file",
    "dir",
    "dir-link",
    "file-link",
    "broken",
    "file/a.ts",
    "file-link/a.ts",
    "broken/sub/a.ts",
  ]) {
    expect(() => planMovePaths(root, "a.ts", to)).toThrow(
      expect.objectContaining({
        code: "DESTINATION_EXISTS",
        details: { path: to },
      }),
    );
  }
  for (const to of ["dir/a.ts", "dir-link/a.ts", "missing/sub/a.ts"]) {
    expect(planMovePaths(root, "a.ts", to)).toMatchObject({
      moves: [{ from: "a.ts", to }],
    });
  }
});

test("allows a file's case-only rename but rejects a directory's on a case-insensitive filesystem", (context) => {
  writeFileSync(join(root, "Upper.ts"), "");
  if (!existsSync(join(root, "upper.ts"))) context.skip();
  expect(planMovePaths(root, "Upper.ts", "upper.ts")).toMatchObject({
    moves: [{ from: "Upper.ts", to: "upper.ts" }],
  });
  mkdirSync(join(root, "Dir"));
  writeFileSync(join(root, "Dir/file.ts"), "");
  expect(() => planMovePaths(root, "Dir", "dir")).toThrow(
    expect.objectContaining({
      code: "UNSUPPORTED_TARGET",
      details: expect.objectContaining({
        reason: "case_only_directory_rename",
      }),
    }),
  );
});

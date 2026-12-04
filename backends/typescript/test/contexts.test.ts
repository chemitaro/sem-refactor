import { createHash } from "node:crypto";
import {
  existsSync,
  mkdirSync,
  mkdtempSync,
  realpathSync,
  rmSync,
  writeFileSync,
} from "node:fs";
import { createRequire } from "node:module";
import { tmpdir } from "node:os";
import { dirname, join, resolve } from "node:path";
import { afterEach, beforeEach, expect, test } from "vitest";
import { SourceFiles } from "../src/changes.js";
import {
  assertEquivalentConfig,
  createWrapperConfig,
  fallbackWrapperConfig,
  mergeContextEdits,
  prepareContext,
  runInContexts,
  withContextDirectory,
} from "../src/contexts.js";

const sourceDir = resolve("project");
const wrapperDir = resolve("wrappers", "ctx-0");
const originalPath = join(sourceDir, "tsconfig.test.json");
const wrapperPath = join(wrapperDir, "tsconfig.json");
const original = {
  files: ["./src/a.ts"],
  include: ["src/**"],
  exclude: ["./dist"],
  references: [{ path: "./refs", extra: true }],
  compilerOptions: {
    baseUrl: ".",
    rootDirs: ["src", "test"],
    outDir: "dist",
    paths: { "@/*": ["./src/*"] },
  },
  compileOnSave: false,
};
const wrapper = {
  files: [join(sourceDir, "src/a.ts")],
  include: [join(sourceDir, "src/**")],
  exclude: [join(sourceDir, "dist")],
  references: [{ path: join(sourceDir, "refs"), extra: true }],
  compilerOptions: {
    baseUrl: sourceDir,
    rootDirs: [join(sourceDir, "src"), join(sourceDir, "test")],
    outDir: join(sourceDir, "dist"),
    paths: { "@/*": ["./src/*"] },
  },
  compileOnSave: false,
};

function compareConfig(actual: Record<string, unknown>): void {
  assertEquivalentConfig(
    "tsconfig.test.json",
    originalPath,
    original,
    wrapperPath,
    actual,
  );
}

test("compares path-valued options from the directory of each config", () => {
  expect(() => compareConfig(wrapper)).not.toThrow();
});

test.each([
  ["files", { ...wrapper, files: ["./src/a.ts"] }],
  [
    "compilerOptions.paths",
    {
      ...wrapper,
      compilerOptions: {
        ...wrapper.compilerOptions,
        paths: { "@/*": ["src/*"] },
      },
    },
  ],
  [
    "compilerOptions.strict",
    {
      ...wrapper,
      compilerOptions: { ...wrapper.compilerOptions, strict: false },
    },
  ],
  ["compileOnSave", { ...wrapper, compileOnSave: true }],
])("reports the differing config key %s", (key, actual) => {
  expect(() => compareConfig(actual)).toThrow(
    expect.objectContaining({
      code: "UNSUPPORTED_TARGET",
      details: {
        reason: "tsconfig_context_mismatch",
        tsconfig: "tsconfig.test.json",
        key,
      },
    }),
  );
});

test("wraps the original config and explicitly preserves project references", () => {
  expect(createWrapperConfig(originalPath, original)).toEqual({
    extends: originalPath,
    references: [{ path: join(sourceDir, "refs") }],
  });
  expect(createWrapperConfig(originalPath, {})).toEqual({
    extends: originalPath,
  });
});

let root: string;
beforeEach(() => {
  root = realpathSync(mkdtempSync(join(tmpdir(), "sem-context-test-")));
});
afterEach(() => rmSync(root, { recursive: true, force: true }));

function result(tsconfig: string, fileName: string, newText: string) {
  return {
    tsconfig,
    files: [
      {
        fileName,
        textChanges: [
          {
            start: { line: 1, offset: 1 },
            end: { line: 1, offset: 4 },
            newText,
          },
        ],
      },
    ],
  };
}

const digest = (text: string) =>
  createHash("sha256").update(text).digest("hex");

test("merges identical final contents and ignores unchanged or absent edits", () => {
  const fileName = join(root, "a.ts");
  writeFileSync(fileName, "old");
  expect(
    mergeContextEdits(root, new SourceFiles(root), [
      result("first.json", fileName, "new"),
      result("second.json", fileName, "old"),
      result("third.json", fileName, "new"),
      { tsconfig: "fourth.json", files: [] },
    ]),
  ).toEqual({
    edits: [{ path: "a.ts", new_content: "new" }],
    base_hashes: { "a.ts": `sha256:${digest("old")}` },
    conflicts: [],
  });
});

test("reports incompatible final contents by their first context", () => {
  const fileName = join(root, "a.ts");
  writeFileSync(fileName, "old");
  expect(
    mergeContextEdits(root, new SourceFiles(root), [
      result("z.json", fileName, "new"),
      result("a.json", fileName, "other"),
      result("b.json", fileName, "new"),
    ]),
  ).toEqual({
    edits: [],
    base_hashes: {},
    conflicts: [
      {
        path: "a.ts",
        reason: "context_mismatch",
        contexts: [
          { tsconfigs: ["z.json", "b.json"], sha256: digest("new") },
          { tsconfigs: ["a.json"], sha256: digest("other") },
        ],
      },
    ],
  });
});

test.each([
  ["../out.ts", "outside_project"],
  ["node_modules/dependency/index.ts", "outside_project"],
  ["missing.ts", "not_regular_file"],
])("rejects changes to unavailable project sources %s", (path, reason) => {
  expect(() =>
    mergeContextEdits(root, new SourceFiles(root), [
      result("tsconfig.json", resolve(root, path), "edited"),
    ]),
  ).toThrow(
    expect.objectContaining({
      code: "UNSUPPORTED_TARGET",
      details: expect.objectContaining({ reason }),
    }),
  );
});

test.each([
  ["5.1", "5.1.6"],
  ["5.9", "5.9.3"],
  ["6.0", "6.0.3"],
])(
  "loads the wrapped test configuration in tsserver %s (%s)",
  async (alias, version) => {
    const require = createRequire(import.meta.url);
    const tsserverPath = require.resolve(`typescript-${alias}/lib/tsserver.js`);
    const engine = {
      tsserverPath,
      packageDir: dirname(dirname(tsserverPath)),
      version,
    };
    mkdirSync(join(root, "src"));
    mkdirSync(join(root, "test"));
    const from = join(root, "src/util.ts");
    const testFile = join(root, "test/util.test.ts");
    writeFileSync(from, "export const util = 1;\n");
    writeFileSync(testFile, 'import { util } from "../src/util";\n');
    writeFileSync(join(root, "tsconfig.json"), '{"include":["src"]}');
    writeFileSync(
      join(root, "tsconfig.test.json"),
      '{"extends":"./tsconfig.json","include":["src","test"]}',
    );
    let workspace: string | undefined;
    const changes = await withContextDirectory(root, async (tempDir) => {
      workspace = tempDir;
      const base = await prepareContext(
        engine,
        root,
        "tsconfig.json",
        tempDir,
        0,
      );
      const wrapper = await prepareContext(
        engine,
        root,
        "tsconfig.test.json",
        tempDir,
        1,
      );
      expect(wrapper.warnings).toMatchObject([
        { code: "TSCONFIG_NOT_UPDATED", path: "tsconfig.test.json" },
      ]);
      return runInContexts(engine, root, [base, wrapper], (session) =>
        session.request("getEditsForFileRename", {
          oldFilePath: from,
          newFilePath: join(root, "src/lib/util.ts"),
        }),
      );
    });
    expect(
      changes.map(({ tsconfig, files }) => [
        tsconfig,
        files.map((file) => file.fileName),
      ]),
    ).toEqual([
      ["tsconfig.json", []],
      ["tsconfig.test.json", [testFile]],
    ]);
    expect(workspace).toBeDefined();
    if (workspace !== undefined) expect(existsSync(workspace)).toBe(false);
  },
  30_000,
);

test("pins the original files only for a config with files and no include key", () => {
  const files = ["./src/a.ts", join(sourceDir, "test/b.ts")];
  expect(
    fallbackWrapperConfig(originalPath, {
      files,
      references: [{ path: "./refs" }],
    }),
  ).toEqual({
    extends: originalPath,
    references: [{ path: join(sourceDir, "refs") }],
    files: [join(sourceDir, "src/a.ts"), join(sourceDir, "test/b.ts")],
  });
  expect(
    fallbackWrapperConfig(originalPath, { include: [], files }),
  ).toBeUndefined();
  expect(fallbackWrapperConfig(originalPath, {})).toBeUndefined();
});

test("discards only an edit to the context's wrapper before validating paths", () => {
  const outsideWrapper = resolve(root, "../ctx-1/tsconfig.json");
  const wrapperEdit = result("tsconfig.test.json", outsideWrapper, "new");
  expect(
    mergeContextEdits(root, new SourceFiles(root), [
      { ...wrapperEdit, wrapperPath: outsideWrapper },
    ]),
  ).toEqual({ edits: [], base_hashes: {}, conflicts: [] });
  expect(() =>
    mergeContextEdits(root, new SourceFiles(root), [
      { ...wrapperEdit, wrapperPath: resolve(root, "../ctx-2/tsconfig.json") },
    ]),
  ).toThrow(
    expect.objectContaining({
      code: "UNSUPPORTED_TARGET",
      details: { reason: "outside_project", path: outsideWrapper },
    }),
  );
});

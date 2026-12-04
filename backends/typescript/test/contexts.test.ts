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
  contextContains,
  createWrapperConfig,
  fallbackWrapperConfig,
  mergeContextEdits,
  prepareContext,
  runInContexts,
  unexpectedContextProjects,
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

function newFile(tsconfig: string, path: string, newText: string) {
  const position = { line: 0, offset: 0 };
  return {
    tsconfig,
    files: [
      {
        fileName: join(root, path),
        textChanges: [{ start: position, end: position, newText }],
      },
    ],
  };
}

test("creates a new file once when the contexts agree", () => {
  expect(
    mergeContextEdits(
      root,
      new SourceFiles(root),
      [
        newFile("first.json", "new.ts", "export {};\n"),
        newFile("second.json", "new.ts", "export {};\n"),
      ],
      ["new.ts"],
    ),
  ).toEqual({
    edits: [],
    creates: [{ path: "new.ts", content: "export {};\n" }],
    base_hashes: {},
    conflicts: [],
  });
  expect(existsSync(join(root, "new.ts"))).toBe(false);
});

test("reports disagreement on a new file and ignores an empty create", () => {
  expect(
    mergeContextEdits(
      root,
      new SourceFiles(root),
      [
        newFile("first.json", "new.ts", "first"),
        newFile("second.json", "new.ts", "second"),
        newFile("second.json", "empty.ts", ""),
      ],
      ["new.ts", "empty.ts"],
    ),
  ).toEqual({
    edits: [],
    creates: [],
    base_hashes: {},
    conflicts: [
      {
        path: "new.ts",
        reason: "context_mismatch",
        contexts: [
          { tsconfigs: ["first.json"], sha256: digest("first") },
          { tsconfigs: ["second.json"], sha256: digest("second") },
        ],
      },
    ],
  });
});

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
    creates: [],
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
    creates: [],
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
      return runInContexts(
        engine,
        root,
        [base, wrapper],
        async (session, context) => {
          expect(await contextContains(session, context, from)).toBe(true);
          expect(await contextContains(session, context, testFile)).toBe(
            context === wrapper,
          );
          return session.request("getEditsForFileRename", {
            oldFilePath: from,
            newFilePath: join(root, "src/lib/util.ts"),
          });
        },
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

test("detects the standard project loaded by opening a file in a wrapped context", async () => {
  const require = createRequire(import.meta.url);
  const tsserverPath = require.resolve("typescript/lib/tsserver.js");
  const engine = {
    tsserverPath,
    packageDir: dirname(dirname(tsserverPath)),
    version: "6.0.3",
  };
  const from = join(root, "a.ts");
  const standard = join(root, "tsconfig.json");
  writeFileSync(from, "export const value = 1;\n");
  writeFileSync(standard, '{"files":["a.ts"]}');
  writeFileSync(join(root, "tsconfig.other.json"), '{"files":["a.ts"]}');
  await expect(
    withContextDirectory(root, async (tempDir) => {
      const context = await prepareContext(
        engine,
        root,
        "tsconfig.other.json",
        tempDir,
        0,
      );
      return runInContexts(engine, root, [context], async (session) => {
        session.open({ file: from });
        return [];
      });
    }),
  ).rejects.toMatchObject({
    code: "ENGINE_ERROR",
    details: {
      reason: "context_mixed",
      tsconfig: "tsconfig.other.json",
      projects: [standard],
    },
  });
}, 30_000);

test("accepts the selected projects and references but rejects unrelated and inferred projects", () => {
  const projects = [
    "selected",
    "external",
    "direct",
    "transitive",
    "unrelated",
    "inferred",
  ].map((projectName) => ({
    info: { projectName, isInferred: projectName === "inferred" },
  }));
  expect(
    unexpectedContextProjects(projects, [
      "selected",
      "external",
      "direct",
      "transitive",
      "inferred",
    ]),
  ).toEqual(projects.slice(-2));
});

test.each([
  true,
  false,
])("checks transitive project references with valid leaf config=%s", async (valid) => {
  const require = createRequire(import.meta.url);
  const tsserverPath = require.resolve("typescript/lib/tsserver.js");
  const engine = {
    tsserverPath,
    packageDir: dirname(dirname(tsserverPath)),
    version: "6.0.3",
  };
  const leaf = join(root, "leaf", "leaf.ts");
  const leafConfig = join(root, "leaf", "tsconfig.json");
  for (const directory of ["middle", "leaf"]) mkdirSync(join(root, directory));
  writeFileSync(join(root, "main.ts"), "export const main = 1;\n");
  writeFileSync(
    join(root, "middle", "middle.ts"),
    "export const middle = 1;\n",
  );
  writeFileSync(leaf, "export const leaf = 1;\n");
  writeFileSync(
    join(root, "tsconfig.json"),
    '{"files":["main.ts"],"references":[{"path":"./middle"}]}',
  );
  writeFileSync(
    join(root, "middle", "tsconfig.json"),
    '{"files":["middle.ts"],"references":[{"path":"../leaf"}]}',
  );
  writeFileSync(
    leafConfig,
    JSON.stringify({
      files: ["leaf.ts"],
      compilerOptions: valid ? {} : { invalidOption: true },
    }),
  );
  const compute = withContextDirectory(root, async (tempDir) => {
    const context = await prepareContext(
      engine,
      root,
      "tsconfig.json",
      tempDir,
      0,
    );
    return runInContexts(engine, root, [context], async (session) => {
      session.open({ file: leaf });
      return [];
    });
  });
  if (valid) {
    await expect(compute).resolves.toMatchObject([
      { tsconfig: "tsconfig.json", files: [] },
    ]);
  } else {
    await expect(compute).rejects.toMatchObject({
      code: "ENGINE_ERROR",
      details: {
        reason: "context_mixed",
        projects: expect.arrayContaining([leafConfig]),
      },
    });
  }
}, 30_000);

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
  ).toEqual({ edits: [], creates: [], base_hashes: {}, conflicts: [] });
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

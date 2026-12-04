import { createHash } from "node:crypto";
import {
  mkdirSync,
  mkdtempSync,
  readFileSync,
  realpathSync,
  rmSync,
  statSync,
  writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import {
  basename,
  dirname,
  isAbsolute,
  join,
  relative,
  resolve,
} from "node:path";
import { isDeepStrictEqual } from "node:util";
import type { server } from "typescript";
import {
  applyEdits,
  baseHash,
  relativeEditPath,
  type SourceFiles,
  type TextEdit,
} from "./changes.js";
import { type Engine, engineBoundary, isWithin } from "./engine.js";
import { BackendError } from "./errors.js";
import type { PathWarning } from "./paths.js";
import { discoverConfigs, equivalentConfig, showConfig } from "./tsconfig.js";
import { type ProjectList, TsServer } from "./tsserver.js";

type ConfigDescription = Record<string, unknown>;

const pathOptions = new Set([
  "baseUrl",
  "rootDir",
  "rootDirs",
  "typeRoots",
  "outDir",
  "outFile",
  "declarationDir",
  "tsBuildInfoFile",
  "sourceRoot",
  "mapRoot",
]);

function absolutePath(dir: string, value: string): string {
  return isAbsolute(value) ? value : resolve(dir, value);
}

function absoluteOption(dir: string, value: unknown): unknown {
  const normalize = (item: unknown) =>
    typeof item === "string" ? absolutePath(dir, item) : item;
  return Array.isArray(value) ? value.map(normalize) : normalize(value);
}

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

function normalizedReferences(dir: string, references: readonly unknown[]) {
  return references.map((reference) =>
    isRecord(reference) && typeof reference.path === "string"
      ? { ...reference, path: absolutePath(dir, reference.path) }
      : reference,
  );
}

function configKeys(a: ConfigDescription, b: ConfigDescription): Set<string> {
  return new Set([...Object.keys(a), ...Object.keys(b)]);
}

function contextMismatch(tsconfig: string, key: string): never {
  throw new BackendError(
    "UNSUPPORTED_TARGET",
    "TypeScript configuration differs in its wrapper",
    { reason: "tsconfig_context_mismatch", tsconfig, key },
  );
}

export function assertEquivalentConfig(
  tsconfig: string,
  originalPath: string,
  original: ConfigDescription,
  wrapperPath: string,
  wrapper: ConfigDescription,
): void {
  const originalDir = dirname(originalPath);
  const wrapperDir = dirname(wrapperPath);
  for (const key of configKeys(original, wrapper)) {
    let a = original[key];
    let b = wrapper[key];
    if (key === "compilerOptions" && isRecord(a) && isRecord(b)) {
      for (const option of configKeys(a, b)) {
        const before = pathOptions.has(option)
          ? absoluteOption(originalDir, a[option])
          : a[option];
        const after = pathOptions.has(option)
          ? absoluteOption(wrapperDir, b[option])
          : b[option];
        if (!isDeepStrictEqual(before, after)) {
          contextMismatch(tsconfig, `compilerOptions.${option}`);
        }
      }
      continue;
    }
    if (key === "files" || key === "include" || key === "exclude") {
      a = absoluteOption(originalDir, a);
      b = absoluteOption(wrapperDir, b);
    } else if (key === "references") {
      if (Array.isArray(a)) a = normalizedReferences(originalDir, a);
      if (Array.isArray(b)) b = normalizedReferences(wrapperDir, b);
    }
    if (!isDeepStrictEqual(a, b)) contextMismatch(tsconfig, key);
  }
}

export function createWrapperConfig(
  configPath: string,
  config: ConfigDescription,
) {
  const references = Array.isArray(config.references)
    ? normalizedReferences(dirname(configPath), config.references).flatMap(
        (reference) =>
          isRecord(reference) && typeof reference.path === "string"
            ? [{ path: reference.path }]
            : [],
      )
    : [];
  return references.length
    ? { extends: configPath, references }
    : { extends: configPath };
}

export function fallbackWrapperConfig(
  configPath: string,
  config: ConfigDescription,
) {
  const { files } = config;
  if (
    Object.hasOwn(config, "include") ||
    !Array.isArray(files) ||
    !files.every((file): file is string => typeof file === "string")
  ) {
    return undefined;
  }
  return {
    ...createWrapperConfig(configPath, config),
    files: files.map((file) => absolutePath(dirname(configPath), file)),
  };
}

type ContextEdits = {
  wrapperPath?: string;
  tsconfig: string;
  files: readonly server.protocol.FileCodeEdits[];
};

type ContextConflict = {
  path: string;
  reason: "context_mismatch";
  contexts: { tsconfigs: string[]; sha256: string }[];
};

export function mergeContextEdits(
  root: string,
  sources: SourceFiles,
  results: readonly ContextEdits[],
  newFiles: readonly string[] = [],
) {
  const newPaths = new Set(newFiles);
  const alternatives = new Map<string, Map<string, string[]>>();
  for (const { tsconfig, files, wrapperPath } of results) {
    const contextEdits = new Map<string, TextEdit[]>();
    for (const { fileName, textChanges } of files) {
      if (wrapperPath !== undefined && equivalentConfig(wrapperPath, fileName))
        continue;
      const path = relativeEditPath(root, fileName);
      const edits = contextEdits.get(path) ?? [];
      for (const change of textChanges) edits.push(change);
      contextEdits.set(path, edits);
    }
    for (const [path, changes] of contextEdits) {
      const source = newPaths.has(path) ? undefined : sources.read(path);
      const previous = source?.text ?? "";
      // tsserver represents insertion into a new file as a 0:0 span.
      const normalized = source
        ? changes
        : changes.map((change) => {
            const { start, end } = change;
            if (
              start.line === 0 &&
              start.offset === 0 &&
              end.line === 0 &&
              end.offset === 0
            ) {
              const position = { line: 1, offset: 1 };
              return { ...change, start: position, end: position };
            }
            return change;
          });
      const contents = applyEdits(previous, normalized);
      if (contents === previous) continue;
      const fullContents = (source?.bom ?? "") + contents;
      const groups = alternatives.get(path) ?? new Map<string, string[]>();
      const tsconfigs = groups.get(fullContents) ?? [];
      tsconfigs.push(tsconfig);
      groups.set(fullContents, tsconfigs);
      alternatives.set(path, groups);
    }
  }

  const edits: { path: string; new_content: string }[] = [];
  const creates: { path: string; content: string }[] = [];
  const hashes: [string, string][] = [];
  const conflicts: ContextConflict[] = [];
  for (const [path, groups] of [...alternatives].sort(([a], [b]) =>
    a < b ? -1 : 1,
  )) {
    if (groups.size === 1) {
      for (const content of groups.keys()) {
        if (newPaths.has(path)) {
          creates.push({ path, content });
        } else {
          edits.push({ path, new_content: content });
          hashes.push([path, baseHash(sources.read(path).bytes)]);
        }
      }
    } else {
      conflicts.push({
        path,
        reason: "context_mismatch",
        contexts: Array.from(groups, ([contents, tsconfigs]) => ({
          tsconfigs,
          sha256: createHash("sha256").update(contents).digest("hex"),
        })),
      });
    }
  }
  return { edits, creates, base_hashes: Object.fromEntries(hashes), conflicts };
}

export type Context = {
  tsconfig: string;
  projectConfig: string;
  externalProject: string;
  warnings: PathWarning[];
};

export function selectContexts(root: string, explicit?: readonly string[]) {
  const configs = discoverConfigs(root, explicit);
  const selected = explicit
    ? [
        ...new Set(
          explicit.map((value) => relative(root, resolve(root, value))),
        ),
      ]
    : configs;
  if (!selected.length) {
    throw new BackendError(
      "UNSUPPORTED_TARGET",
      "No TypeScript configuration selected",
      {
        reason: "no_tsconfig",
      },
    );
  }
  const searched = new Set(selected);
  const warnings: PathWarning[] = configs
    .filter((path) => !searched.has(path))
    .sort()
    .map((path) => ({
      code: "TSCONFIG_NOT_SEARCHED",
      message: `References from ${path} were not searched`,
      path,
    }));
  return { configs, selected, warnings };
}

function assertTempOutside(root: string, boundary: string, path: string): void {
  const actual = realpathSync(path);
  if (isWithin(root, actual) || isWithin(boundary, actual)) {
    throw new BackendError(
      "ENGINE_ERROR",
      "Temporary directory is inside the target",
      {
        reason: "temp_inside_root",
        path: actual,
      },
    );
  }
}

export async function withContextDirectory<T>(
  root: string,
  run: (tempDir: string) => Promise<T>,
): Promise<T> {
  const boundary = engineBoundary(root);
  const base = realpathSync(tmpdir());
  assertTempOutside(root, boundary, base);
  const tempDir = mkdtempSync(join(base, "sem-refactor-ts-"));
  try {
    assertTempOutside(root, boundary, tempDir);
    return await run(tempDir);
  } finally {
    rmSync(tempDir, { recursive: true, force: true });
  }
}

export async function prepareContext(
  engine: Engine,
  root: string,
  tsconfig: string,
  tempDir: string,
  index: number,
): Promise<Context> {
  const originalPath = join(root, tsconfig);
  const directory = join(tempDir, `ctx-${index}`);
  const externalProject = join(directory, "external");
  mkdirSync(directory);
  if (["tsconfig.json", "jsconfig.json"].includes(basename(originalPath))) {
    return {
      tsconfig,
      projectConfig: originalPath,
      externalProject,
      warnings: [],
    };
  }

  const original = await showConfig(engine, root, originalPath);
  if ("error" in original) contextMismatch(tsconfig, "showConfig");
  const projectConfig = join(directory, "tsconfig.json");
  writeFileSync(
    projectConfig,
    JSON.stringify(createWrapperConfig(originalPath, original.config)),
  );
  let wrapped = await showConfig(engine, root, projectConfig);
  if ("error" in wrapped) {
    // The wrapper resolves an implicit include relative to its temporary directory.
    const fallback = fallbackWrapperConfig(originalPath, original.config);
    if (fallback) {
      writeFileSync(projectConfig, JSON.stringify(fallback));
      wrapped = await showConfig(engine, root, projectConfig);
    }
  }
  if ("error" in wrapped) contextMismatch(tsconfig, "showConfig");
  assertEquivalentConfig(
    tsconfig,
    originalPath,
    original.config,
    projectConfig,
    wrapped.config,
  );

  const warnings: PathWarning[] = [];
  if (/"(?:files|include|exclude)"/.test(readFileSync(originalPath, "utf8"))) {
    warnings.push({
      code: "TSCONFIG_NOT_UPDATED",
      message: `${tsconfig} is not updated for moved files`,
      path: tsconfig,
    });
  }
  return { tsconfig, projectConfig, externalProject, warnings };
}

function unexpectedProject(expected: string, actual: string | null): never {
  throw new BackendError(
    "ENGINE_ERROR",
    "tsserver selected an unexpected project",
    {
      reason: "unexpected_project",
      expected,
      actual,
    },
  );
}

async function verifyContext(
  session: TsServer,
  context: Context,
): Promise<void> {
  const { projectConfig, tsconfig } = context;
  let project: server.protocol.ProjectInfo;
  try {
    project = await session.request("projectInfo", {
      file: projectConfig,
      projectFileName: projectConfig,
      needFileNameList: false,
    });
  } catch (error) {
    if (
      error instanceof BackendError &&
      error.code === "ENGINE_ERROR" &&
      error.details.command === "projectInfo" &&
      error.details.reason === undefined
    ) {
      unexpectedProject(projectConfig, null);
    }
    throw error;
  }
  if (typeof project.configFileName !== "string")
    unexpectedProject(projectConfig, null);
  if (!equivalentConfig(projectConfig, project.configFileName)) {
    unexpectedProject(projectConfig, project.configFileName);
  }
  if (project.languageServiceDisabled === true) {
    throw new BackendError(
      "ENGINE_ERROR",
      "tsserver language service is disabled",
      {
        reason: "language_service_disabled",
        tsconfig,
      },
    );
  }
}

export async function contextContains(
  session: TsServer,
  { projectConfig }: Context,
  absolutePath: string,
): Promise<boolean> {
  const { fileNames } = await session.request("projectInfo", {
    file: projectConfig,
    projectFileName: projectConfig,
    needFileNameList: true,
  });
  if (
    !Array.isArray(fileNames) ||
    fileNames.some((file) => typeof file !== "string")
  ) {
    throw new BackendError(
      "ENGINE_ERROR",
      "Invalid tsserver project file list",
      {
        reason: "protocol",
      },
    );
  }
  return fileNames.some((file) => equivalentConfig(absolutePath, file));
}

export async function openContext(
  session: TsServer,
  context: Context,
): Promise<void> {
  await session.request("openExternalProject", {
    projectFileName: context.externalProject,
    rootFiles: [{ fileName: context.projectConfig }],
    options: {},
  });
  await verifyContext(session, context);
}

export function unexpectedContextProjects(
  projects: ProjectList,
  allowed: readonly string[],
): ProjectList {
  return projects.filter(
    ({ info }) =>
      info.isInferred ||
      !allowed.some((config) => equivalentConfig(config, info.projectName)),
  );
}

async function referencedConfigs(
  engine: Engine,
  root: string,
  original: string,
): Promise<string[]> {
  const pending = [original];
  const visited = new Set<string>();
  const references: string[] = [];
  for (const config of pending) {
    let actual: string;
    try {
      actual = realpathSync.native(config);
    } catch {
      return [];
    }
    if (visited.has(actual)) continue;
    visited.add(actual);
    const result = await showConfig(engine, root, config);
    if ("error" in result) return [];
    if (!Array.isArray(result.config.references)) continue;
    for (const ref of normalizedReferences(
      dirname(config),
      result.config.references,
    )) {
      if (!isRecord(ref) || typeof ref.path !== "string") return [];
      let path = ref.path;
      try {
        if (statSync(path).isDirectory()) path = join(path, "tsconfig.json");
      } catch {
        return [];
      }
      pending.push(path);
      references.push(path);
    }
  }
  return references;
}

async function verifyIsolation(
  session: TsServer,
  engine: Engine,
  root: string,
  context: Context,
): Promise<void> {
  const projects = await session.request("synchronizeProjectList", {
    knownProjects: [],
  });
  let unexpected = unexpectedContextProjects(projects, [
    context.projectConfig,
    context.externalProject,
  ]);
  if (unexpected.some(({ info }) => !info.isInferred)) {
    const references = await referencedConfigs(
      engine,
      root,
      join(root, context.tsconfig),
    );
    unexpected = unexpectedContextProjects(unexpected, references);
  }
  if (unexpected.length) {
    throw new BackendError(
      "ENGINE_ERROR",
      "tsserver loaded projects outside the selected context",
      {
        reason: "context_mixed",
        tsconfig: context.tsconfig,
        projects: unexpected.map(({ info }) => info.projectName),
      },
    );
  }
}

export async function runInContexts(
  engine: Engine,
  root: string,
  contexts: readonly Context[],
  compute: (
    session: TsServer,
    context: Context,
  ) => Promise<readonly server.protocol.FileCodeEdits[]>,
  formatOptions?: server.protocol.FormatCodeSettings,
): Promise<ContextEdits[]> {
  const results: ContextEdits[] = [];
  for (const context of contexts) {
    const session = await TsServer.start(
      engine,
      root,
      undefined,
      formatOptions,
    );
    try {
      await openContext(session, context);
      const files = await compute(session, context);
      await verifyIsolation(session, engine, root, context);
      results.push({
        tsconfig: context.tsconfig,
        files,
        wrapperPath:
          context.projectConfig === join(root, context.tsconfig)
            ? undefined
            : context.projectConfig,
      });
    } finally {
      await session.stop();
    }
  }
  return results;
}

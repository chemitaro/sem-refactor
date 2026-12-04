import { spawn } from "node:child_process";
import {
  type Dirent,
  lstatSync,
  readdirSync,
  realpathSync,
  statSync,
} from "node:fs";
import { dirname, join, relative, resolve, sep } from "node:path";
import { type Engine, engineEnvironment, isWithin } from "./engine.js";
import { BackendError } from "./errors.js";

function isRegularFile(path: string): boolean {
  return lstatSync(path, { throwIfNoEntry: false })?.isFile() ?? false;
}

export function discoverConfigs(
  root: string,
  explicit: readonly string[] = [],
): string[] {
  const checked = explicit.map((value) => {
    const absolute = resolve(root, value);
    if (
      !value.split(sep).includes("..") &&
      isWithin(root, absolute) &&
      isRegularFile(absolute) &&
      isWithin(root, realpathSync(absolute))
    ) {
      return relative(root, absolute);
    }
    throw new BackendError(
      "INVALID_REQUEST",
      "Invalid TypeScript configuration path",
      {
        tsconfig: value,
      },
    );
  });

  const configs: string[] = [];
  const pending = [root];
  for (
    let directory = pending.pop();
    directory !== undefined;
    directory = pending.pop()
  ) {
    let entries: Dirent[];
    try {
      entries = readdirSync(directory, { withFileTypes: true });
    } catch (error) {
      const code = (error as NodeJS.ErrnoException).code;
      if (
        code === "EACCES" ||
        code === "EPERM" ||
        code === "ENOENT" ||
        code === "ENOTDIR"
      ) {
        continue;
      }
      throw error;
    }
    for (const entry of entries) {
      const path = join(directory, entry.name);
      if (
        entry.isDirectory() &&
        entry.name !== ".git" &&
        entry.name !== "node_modules"
      ) {
        pending.push(path);
      } else if (
        entry.isFile() &&
        /^(?:tsconfig|jsconfig).*\.json$/.test(entry.name)
      ) {
        configs.push(relative(root, path));
      }
    }
  }
  return [...new Set([...checked, ...configs.sort()])];
}

export function defaultConfigFor(
  root: string,
  file: string,
  explicit?: readonly string[],
): string {
  let directory = dirname(resolve(root, file));
  while (isWithin(root, directory)) {
    for (const name of ["tsconfig.json", "jsconfig.json"]) {
      const path = join(directory, name);
      // tsserver follows a standard config's file symlink. Include that
      // config in preflight even when the directory walk excludes the link.
      if (!statSync(path, { throwIfNoEntry: false })?.isFile()) continue;
      const tsconfig = relative(root, path);
      if (
        explicit &&
        !explicit.some((value) => resolve(root, value) === path)
      ) {
        throw new BackendError(
          "UNSUPPORTED_TARGET",
          "The standard configuration must be selected",
          {
            reason: "tsconfig_context_not_supported",
            tsconfigs: explicit,
          },
        );
      }
      return tsconfig;
    }
    if (directory === root) break;
    directory = dirname(directory);
  }
  throw new BackendError(
    "UNSUPPORTED_TARGET",
    "No standard TypeScript configuration",
    {
      reason: "no_tsconfig",
    },
  );
}

export type PluginDeclaration =
  | { tsconfig: string; plugins: string[]; verified: true }
  | { tsconfig: string; plugins: []; verified: false; error: string };

type ConfigDescription = Record<string, unknown> & {
  compilerOptions?: { plugins?: { name?: unknown }[] };
  references?: { path?: unknown }[];
};

export async function showConfig(
  engine: Engine,
  root: string,
  path: string,
): Promise<{ config: ConfigDescription } | { error: string }> {
  const child = spawn(
    process.execPath,
    [join(engine.packageDir, "lib/tsc.js"), "--showConfig", "-p", path],
    {
      cwd: root,
      env: engineEnvironment(),
      stdio: ["ignore", "pipe", "pipe"],
    },
  );
  let stdout = "";
  let stderr = "";
  child.stdout.setEncoding("utf8").on("data", (chunk: string) => {
    stdout += chunk;
  });
  child.stderr.setEncoding("utf8").on("data", (chunk: string) => {
    stderr += chunk;
  });
  let failure: string | undefined;
  child.on("error", (error) => {
    failure = error.message;
  });
  const timer = setTimeout(() => {
    failure = "tsc --showConfig timed out";
    child.kill("SIGKILL");
  }, 60_000);
  const status = await new Promise<number | null>((done) =>
    child.once("close", done),
  );
  clearTimeout(timer);
  if (!failure && status === 0) {
    try {
      const config: unknown = JSON.parse(stdout);
      if (
        typeof config === "object" &&
        config !== null &&
        !Array.isArray(config)
      ) {
        return { config: config as ConfigDescription };
      }
    } catch {
      // Report the first line of invalid output alongside the configuration.
    }
  }
  return {
    error: (stdout || stderr || failure || "tsc --showConfig failed").split(
      /\r?\n/,
      1,
    )[0],
  };
}

function configMayExist(path: string): boolean {
  try {
    return statSync(path, { throwIfNoEntry: false }) !== undefined;
  } catch {
    return true;
  }
}

export async function findPluginDeclarations(
  engine: Engine,
  root: string,
  configs: readonly string[],
): Promise<PluginDeclaration[]> {
  const pending = configs.map((path) => resolve(root, path));
  const seen = new Set<string>();
  const declarations: PluginDeclaration[] = [];
  for (const path of pending) {
    if (seen.has(path)) continue;
    seen.add(path);
    const tsconfig = relative(root, path);
    const result = await showConfig(engine, root, path);
    if ("error" in result) {
      if (configMayExist(path)) {
        declarations.push({
          tsconfig,
          plugins: [],
          verified: false,
          error: result.error,
        });
      }
      continue;
    }
    const plugins = result.config.compilerOptions?.plugins;
    if (Array.isArray(plugins) && plugins.length > 0) {
      declarations.push({
        tsconfig,
        plugins: plugins.flatMap((plugin) =>
          typeof plugin?.name === "string" ? [plugin.name] : [],
        ),
        verified: true,
      });
    }
    for (const reference of result.config.references ?? []) {
      if (typeof reference?.path !== "string") continue;
      const target = resolve(dirname(path), reference.path);
      pending.push(
        statSync(target, { throwIfNoEntry: false })?.isDirectory()
          ? join(target, "tsconfig.json")
          : target,
      );
    }
  }
  return declarations;
}

export async function assertConfigsWithoutPlugins(
  engine: Engine,
  root: string,
  configs: readonly string[],
): Promise<void> {
  const declarations = await findPluginDeclarations(engine, root, configs);
  if (declarations.length) {
    const declared = declarations.some((config) => config.verified);
    throw new BackendError(
      "UNSUPPORTED_TARGET",
      declared
        ? "TypeScript language service plugins are declared"
        : "TypeScript configuration could not be verified",
      {
        reason: declared ? "language_service_plugins" : "tsconfig_unverifiable",
        configs: declarations,
      },
    );
  }
}

export function equivalentConfig(expected: string, actual: string): boolean {
  if (expected === actual) return true;
  if (expected.toLowerCase() !== actual.toLowerCase()) return false;
  try {
    return realpathSync.native(expected) === realpathSync.native(actual);
  } catch {
    return false;
  }
}

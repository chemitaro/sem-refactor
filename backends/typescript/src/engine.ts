import { spawnSync } from "node:child_process";
import { readFileSync, realpathSync, statSync } from "node:fs";
import { createRequire } from "node:module";
import { isAbsolute, join, relative, resolve, sep } from "node:path";
import { backendTimeoutEnv } from "./deadline.js";
import { BackendError } from "./errors.js";

export interface Engine {
  tsserverPath: string;
  packageDir: string;
  version: string;
}

export function supportsNode(version: string): boolean {
  return Number(version.split(".")[0]) >= 20;
}

export function isWithin(root: string, path: string): boolean {
  const rel = relative(root, path);
  return rel !== ".." && !rel.startsWith(`..${sep}`) && !isAbsolute(rel);
}

export function engineEnvironment(): NodeJS.ProcessEnv {
  return Object.fromEntries(
    Object.entries(process.env).filter(
      ([name]) => !name.startsWith("TSS_") && name !== backendTimeoutEnv,
    ),
  );
}

export function engineBoundary(root: string): string {
  const env = { ...process.env };
  delete env.GIT_DIR;
  delete env.GIT_WORK_TREE;
  const result = spawnSync(
    "git",
    ["-C", root, "rev-parse", "--show-toplevel"],
    {
      env,
      encoding: "utf8",
    },
  );
  if (result.status === 0) {
    try {
      const top = realpathSync(result.stdout.trimEnd());
      if (isWithin(top, root)) return top;
    } catch {
      // Use the requested root if Git's result cannot be resolved.
    }
  }
  return root;
}

function engineError(
  reason: string,
  details: Record<string, unknown> = {},
): never {
  throw new BackendError(
    "UNSUPPORTED_ENGINE",
    `TypeScript engine unavailable: ${reason}`,
    {
      reason,
      ...details,
    },
  );
}

export function resolveEngine(root: string): Engine {
  if (!supportsNode(process.versions.node)) {
    engineError("node_version", { node: process.versions.node });
  }
  const require = createRequire(join(root, "package.json"));
  let server: string;
  try {
    server = require.resolve("typescript/lib/tsserver.js");
  } catch (error) {
    if ((error as NodeJS.ErrnoException).code !== "MODULE_NOT_FOUND")
      throw error;
    let manifest: string;
    try {
      manifest = require.resolve("typescript/package.json");
    } catch (manifestError) {
      if ((manifestError as NodeJS.ErrnoException).code !== "MODULE_NOT_FOUND")
        throw manifestError;
      return engineError("not_found");
    }
    return engineError("tsserver_missing", { path: manifest });
  }

  const tsserverPath = realpathSync(server);
  if (!isWithin(engineBoundary(root), tsserverPath)) {
    engineError("outside_root", { path: tsserverPath });
  }
  const packageDir = resolve(tsserverPath, "../..");
  let manifest: { name?: unknown; version?: unknown } | undefined;
  try {
    manifest =
      JSON.parse(readFileSync(join(packageDir, "package.json"), "utf8")) ??
      undefined;
  } catch {
    return engineError("version", { version: null });
  }
  const version = manifest?.version;
  const parts =
    typeof version === "string" && /^(\d+)\.(\d+)\.\d+/.exec(version);
  const major = parts ? Number(parts[1]) : 0;
  const minor = parts ? Number(parts[2]) : 0;
  if (
    manifest?.name !== "typescript" ||
    typeof version !== "string" ||
    !(major === 6 || (major === 5 && minor >= 1))
  ) {
    return engineError("version", { version: version ?? null });
  }
  if (!statSync(tsserverPath, { throwIfNoEntry: false })?.isFile()) {
    engineError("tsserver_missing", { path: tsserverPath });
  }
  return { tsserverPath, packageDir, version };
}

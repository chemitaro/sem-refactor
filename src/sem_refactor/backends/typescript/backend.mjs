// Generated file. Rebuild with pnpm run build in backends/typescript.

// src/main.ts
import { readFileSync as readFileSync2 } from "node:fs";

// src/doctor.ts
import { relative as relative3 } from "node:path";

// src/engine.ts
import { spawnSync } from "node:child_process";
import { readFileSync, realpathSync, statSync } from "node:fs";
import { createRequire } from "node:module";
import { isAbsolute, join, relative, resolve, sep } from "node:path";

// src/errors.ts
var BackendError = class extends Error {
  constructor(code, message, details = {}) {
    super(message);
    this.code = code;
    this.details = details;
  }
  code;
  details;
};
function invalid(field) {
  throw new BackendError("INVALID_REQUEST", "Invalid backend request", {
    field
  });
}

// src/engine.ts
function supportsNode(version) {
  return Number(version.split(".")[0]) >= 20;
}
function isWithin(root, path) {
  const rel = relative(root, path);
  return rel !== ".." && !rel.startsWith(`..${sep}`) && !isAbsolute(rel);
}
function engineEnvironment() {
  return Object.fromEntries(
    Object.entries(process.env).filter(([name]) => !name.startsWith("TSS_"))
  );
}
function engineBoundary(root) {
  const env = { ...process.env };
  delete env.GIT_DIR;
  delete env.GIT_WORK_TREE;
  const result = spawnSync(
    "git",
    ["-C", root, "rev-parse", "--show-toplevel"],
    {
      env,
      encoding: "utf8"
    }
  );
  if (result.status === 0) {
    try {
      const top = realpathSync(result.stdout.trimEnd());
      if (isWithin(top, root)) return top;
    } catch {
    }
  }
  return root;
}
function engineError(reason, details = {}) {
  throw new BackendError(
    "UNSUPPORTED_ENGINE",
    `TypeScript engine unavailable: ${reason}`,
    {
      reason,
      ...details
    }
  );
}
function resolveEngine(root) {
  if (!supportsNode(process.versions.node)) {
    engineError("node_version", { node: process.versions.node });
  }
  const require2 = createRequire(join(root, "package.json"));
  let server;
  try {
    server = require2.resolve("typescript/lib/tsserver.js");
  } catch (error) {
    if (error.code !== "MODULE_NOT_FOUND")
      throw error;
    let manifest2;
    try {
      manifest2 = require2.resolve("typescript/package.json");
    } catch (manifestError) {
      if (manifestError.code !== "MODULE_NOT_FOUND")
        throw manifestError;
      return engineError("not_found");
    }
    return engineError("tsserver_missing", { path: manifest2 });
  }
  const tsserverPath = realpathSync(server);
  if (!isWithin(engineBoundary(root), tsserverPath)) {
    engineError("outside_root", { path: tsserverPath });
  }
  const packageDir = resolve(tsserverPath, "../..");
  let manifest;
  try {
    manifest = JSON.parse(readFileSync(join(packageDir, "package.json"), "utf8")) ?? void 0;
  } catch {
    return engineError("version", { version: null });
  }
  const version = manifest?.version;
  const parts = typeof version === "string" && /^(\d+)\.(\d+)\.\d+/.exec(version);
  const major = parts ? Number(parts[1]) : 0;
  const minor = parts ? Number(parts[2]) : 0;
  if (manifest?.name !== "typescript" || typeof version !== "string" || !(major === 6 || major === 5 && minor >= 1)) {
    return engineError("version", { version: version ?? null });
  }
  if (!statSync(tsserverPath, { throwIfNoEntry: false })?.isFile()) {
    engineError("tsserver_missing", { path: tsserverPath });
  }
  return { tsserverPath, packageDir, version };
}

// src/tsconfig.ts
import { spawn } from "node:child_process";
import { lstatSync, readdirSync, realpathSync as realpathSync2, statSync as statSync2 } from "node:fs";
import { dirname, join as join2, relative as relative2, resolve as resolve2, sep as sep2 } from "node:path";
function isRegularFile(path) {
  return lstatSync(path, { throwIfNoEntry: false })?.isFile() ?? false;
}
function discoverConfigs(root, explicit = []) {
  const checked = explicit.map((value) => {
    const absolute = resolve2(root, value);
    if (!value.split(sep2).includes("..") && isWithin(root, absolute) && isRegularFile(absolute) && isWithin(root, realpathSync2(absolute))) {
      return relative2(root, absolute);
    }
    throw new BackendError(
      "INVALID_REQUEST",
      "Invalid TypeScript configuration path",
      {
        tsconfig: value
      }
    );
  });
  const configs = [];
  const pending = [root];
  for (let directory = pending.pop(); directory !== void 0; directory = pending.pop()) {
    for (const entry of readdirSync(directory, { withFileTypes: true })) {
      const path = join2(directory, entry.name);
      if (entry.isDirectory() && entry.name !== ".git" && entry.name !== "node_modules") {
        pending.push(path);
      } else if (entry.isFile() && /^(?:tsconfig|jsconfig).*\.json$/.test(entry.name)) {
        configs.push(relative2(root, path));
      }
    }
  }
  return [.../* @__PURE__ */ new Set([...checked, ...configs.sort()])];
}
async function showConfig(engine, root, path) {
  const child = spawn(
    process.execPath,
    [join2(engine.packageDir, "lib/tsc.js"), "--showConfig", "-p", path],
    {
      cwd: root,
      env: engineEnvironment(),
      stdio: ["ignore", "pipe", "pipe"]
    }
  );
  let stdout = "";
  let stderr = "";
  child.stdout.setEncoding("utf8").on("data", (chunk) => {
    stdout += chunk;
  });
  child.stderr.setEncoding("utf8").on("data", (chunk) => {
    stderr += chunk;
  });
  let failure;
  child.on("error", (error) => {
    failure = error.message;
  });
  const timer = setTimeout(() => {
    failure = "tsc --showConfig timed out";
    child.kill("SIGKILL");
  }, 6e4);
  const status = await new Promise(
    (done) => child.once("close", done)
  );
  clearTimeout(timer);
  if (!failure && status === 0) {
    try {
      const config = JSON.parse(stdout);
      if (typeof config === "object" && config !== null && !Array.isArray(config)) {
        return { config };
      }
    } catch {
    }
  }
  return {
    error: (stdout || stderr || failure || "tsc --showConfig failed").split(
      /\r?\n/,
      1
    )[0]
  };
}
function configMayExist(path) {
  try {
    return statSync2(path, { throwIfNoEntry: false }) !== void 0;
  } catch {
    return true;
  }
}
async function findPluginDeclarations(engine, root, configs) {
  const pending = configs.map((path) => resolve2(root, path));
  const seen = /* @__PURE__ */ new Set();
  const declarations = [];
  for (const path of pending) {
    if (seen.has(path)) continue;
    seen.add(path);
    const tsconfig = relative2(root, path);
    const result = await showConfig(engine, root, path);
    if ("error" in result) {
      if (configMayExist(path)) {
        declarations.push({
          tsconfig,
          plugins: [],
          verified: false,
          error: result.error
        });
      }
      continue;
    }
    const plugins = result.config.compilerOptions?.plugins;
    if (Array.isArray(plugins) && plugins.length > 0) {
      declarations.push({
        tsconfig,
        plugins: plugins.flatMap(
          (plugin) => typeof plugin?.name === "string" ? [plugin.name] : []
        ),
        verified: true
      });
    }
    for (const reference of result.config.references ?? []) {
      if (typeof reference?.path !== "string") continue;
      const target = resolve2(dirname(path), reference.path);
      pending.push(
        statSync2(target, { throwIfNoEntry: false })?.isDirectory() ? join2(target, "tsconfig.json") : target
      );
    }
  }
  return declarations;
}

// src/doctor.ts
var nodeHint = "Install Node.js 20 or later.";
var installHint = "Install typescript 5.1\u20136.x in the target project (e.g. `npm install -D typescript@6`).";
var versionHint = "Use typescript >=5.1 <7 (TypeScript 7 native builds do not ship lib/tsserver.js).";
var pluginsHint = "Commands stop on projects whose tsconfig declares compilerOptions.plugins.";
var configHint = "Fix the tsconfig so that `tsc --showConfig -p <tsconfig>` succeeds; commands stop until then.";
async function doctor({
  root,
  options
}) {
  const message = `Node.js v${process.versions.node}`;
  const node = supportsNode(process.versions.node) ? { id: "node", status: "ok", message } : { id: "node", status: "error", message, hint: nodeHint };
  let engine;
  let tsserver;
  try {
    engine = resolveEngine(root);
    const boundary = isWithin(root, engine.tsserverPath) ? root : engineBoundary(root);
    tsserver = {
      id: "tsserver",
      status: "ok",
      message: `${relative3(boundary, engine.tsserverPath)} (TypeScript ${engine.version})`
    };
  } catch (error) {
    const details = error instanceof BackendError ? error.details : {};
    const hint = details.reason === "node_version" ? nodeHint : details.reason === "version" || details.reason === "tsserver_missing" ? versionHint : installHint;
    const found = [details.version, details.path].filter(
      (entry) => typeof entry === "string"
    );
    tsserver = {
      id: "tsserver",
      status: "error",
      hint,
      message: [
        String(error instanceof Error ? error.message : error),
        ...found
      ].join(" ")
    };
  }
  const configs = discoverConfigs(root, options.tsconfigs);
  const tsconfig = configs.length ? { id: "tsconfig", status: "ok", message: configs.join(", ") } : {
    id: "tsconfig",
    status: "warning",
    message: "No TypeScript configuration found",
    hint: "Add a tsconfig.json or jsconfig.json to the target project."
  };
  const plugins = await checkPlugins(engine, root, configs);
  return [node, tsserver, tsconfig, plugins];
}
async function checkPlugins(engine, root, configs) {
  const id = "tsconfig_plugins";
  if (engine === void 0) {
    return {
      id,
      status: "warning",
      message: "skipped: tsserver is not available",
      hint: installHint
    };
  }
  try {
    const declarations = await findPluginDeclarations(engine, root, configs);
    if (!declarations.length)
      return { id, status: "ok", message: "No plugin declarations found" };
    const message = declarations.map(
      (config) => `${config.tsconfig}: ${config.verified ? config.plugins.join(", ") : config.error}`
    ).join("; ");
    const hint = declarations.some((config) => config.verified) ? pluginsHint : configHint;
    return { id, status: "warning", message, hint };
  } catch (error) {
    return { id, status: "warning", message: String(error), hint: configHint };
  }
}

// src/request.ts
import { realpathSync as realpathSync3, statSync as statSync3 } from "node:fs";
import { isAbsolute as isAbsolute2 } from "node:path";
var protocol = "sem-refactor.backend/v1";
var argumentKeys = {
  "move-file": ["from", "to"],
  "move-symbol": ["from", "symbol", "to"],
  "rename-symbol": ["file", "symbol", "new_name"],
  doctor: []
};
function isObject(value) {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}
function hasKeys(value, keys) {
  return Object.keys(value).length === keys.length && keys.every((key) => Object.hasOwn(value, key));
}
function isNonemptyString(value) {
  return typeof value === "string" && value.length > 0;
}
function validateRoot(root) {
  if (typeof root !== "string" || !isAbsolute2(root)) invalid("root");
  try {
    if (realpathSync3(root) === root && statSync3(root).isDirectory())
      return root;
  } catch {
    invalid("root");
  }
  return invalid("root");
}
function readStartedAt(source, parsed) {
  const field = "started_at_ns";
  if (typeof parsed !== "number" || !Number.isInteger(parsed) || parsed < 0)
    invalid(field);
  const tokens = /"(?:[^"\\]|\\.)*"|[{}[\]]/g;
  const integer = /\s*:\s*(\d+)\s*[,}]/y;
  let depth = 0;
  let timestamp;
  for (const match of source.matchAll(tokens)) {
    const token = match[0];
    if (token === "{" || token === "[") depth++;
    else if (token === "}" || token === "]") depth--;
    else if (depth === 1 && JSON.parse(token) === field) {
      const end = match.index + token.length;
      if (!/^\s*:/.test(source.slice(end))) continue;
      integer.lastIndex = end;
      const digits = integer.exec(source)?.[1];
      if (timestamp !== void 0 || token !== '"started_at_ns"' || digits === void 0) {
        invalid(field);
      }
      timestamp = BigInt(digits);
    }
  }
  return timestamp ?? invalid(field);
}
function parseRequest(input) {
  let source;
  let value;
  try {
    source = new TextDecoder("utf-8", { fatal: true, ignoreBOM: true }).decode(
      input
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
    "started_at_ns"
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
  if (!isObject(args) || !hasKeys(args, argumentKeys[operation]))
    invalid("args");
  for (const [key, argument] of Object.entries(args)) {
    if (!isNonemptyString(argument)) invalid(`args.${key}`);
  }
  const options = value.options;
  if (!isObject(options)) invalid("options");
  for (const key of Object.keys(options)) {
    if (key !== "tsconfigs") invalid(`options.${key}`);
  }
  const tsconfigs = options.tsconfigs;
  if (tsconfigs !== void 0 && (!Array.isArray(tsconfigs) || !tsconfigs.every(isNonemptyString))) {
    invalid("options.tsconfigs");
  }
  const startedAtNs = readStartedAt(source, value.started_at_ns);
  return { operation, root, args, options, startedAtNs };
}

// src/main.ts
async function main() {
  let response;
  let exitCode = 0;
  try {
    let input;
    try {
      input = readFileSync2(0);
    } catch {
      return invalid("stdin");
    }
    const request = parseRequest(input);
    if (request.operation === "doctor") {
      response = { protocol, ok: true, checks: await doctor(request) };
    } else {
      throw new BackendError(
        "UNSUPPORTED_TARGET",
        "Operation is not implemented",
        {
          reason: "not_implemented"
        }
      );
    }
  } catch (error) {
    exitCode = 1;
    const failure = error instanceof BackendError ? error : new BackendError(
      "ENGINE_ERROR",
      error instanceof Error ? error.message : String(error)
    );
    if (!(error instanceof BackendError)) console.error(error);
    response = {
      protocol,
      ok: false,
      error: {
        code: failure.code,
        message: failure.message,
        details: failure.details
      }
    };
  }
  await new Promise((resolve3, reject) => {
    process.stdout.write(`${JSON.stringify(response)}
`, (error) => {
      if (error) reject(error);
      else resolve3();
    });
  });
  process.exitCode = exitCode;
}
await main();

// Generated file. Rebuild with pnpm run build in backends/typescript.

// src/main.ts
import { readFileSync as readFileSync4 } from "node:fs";

// src/deadline.ts
var backendTimeoutEnv = "SEM_REFACTOR_BACKEND_TIMEOUT_MS";
var deadline;
function initializeDeadline(value = process.env[backendTimeoutEnv]) {
  deadline = value && /^[1-9][0-9]*$/.test(value) ? performance.now() + Number(value) : void 0;
}
function requestTimeout() {
  if (deadline === void 0) return 1e5;
  return Math.min(
    2147483647,
    Math.max(0, deadline - performance.now()) + 1e3
  );
}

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
    Object.entries(process.env).filter(
      ([name]) => !name.startsWith("TSS_") && name !== backendTimeoutEnv
    )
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
import {
  lstatSync,
  readdirSync,
  realpathSync as realpathSync2,
  statSync as statSync2
} from "node:fs";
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
    let entries;
    try {
      entries = readdirSync(directory, { withFileTypes: true });
    } catch (error) {
      const code = error.code;
      if (code === "EACCES" || code === "EPERM" || code === "ENOENT" || code === "ENOTDIR") {
        continue;
      }
      throw error;
    }
    for (const entry of entries) {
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
async function assertConfigsWithoutPlugins(engine, root, configs) {
  const declarations = await findPluginDeclarations(engine, root, configs);
  if (declarations.length) {
    const declared = declarations.some((config) => config.verified);
    throw new BackendError(
      "UNSUPPORTED_TARGET",
      declared ? "TypeScript language service plugins are declared" : "TypeScript configuration could not be verified",
      {
        reason: declared ? "language_service_plugins" : "tsconfig_unverifiable",
        configs: declarations
      }
    );
  }
}
function equivalentConfig(expected, actual) {
  if (expected === actual) return true;
  if (expected.toLowerCase() !== actual.toLowerCase()) return false;
  try {
    return realpathSync2.native(expected) === realpathSync2.native(actual);
  } catch {
    return false;
  }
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

// src/movefile.ts
import { join as join6, posix } from "node:path";

// src/changes.ts
import { createHash } from "node:crypto";
import {
  closeSync,
  constants,
  fstatSync,
  lstatSync as lstatSync2,
  openSync,
  readFileSync as readFileSync2,
  realpathSync as realpathSync3
} from "node:fs";
import { isAbsolute as isAbsolute2, join as join3, relative as relative4, sep as sep3 } from "node:path";
function relativeEditPath(root, fileName) {
  const path = relative4(root, fileName);
  if (!isAbsolute2(fileName) || !path || path.startsWith("..") || isAbsolute2(path) || path.split(sep3).includes("node_modules")) {
    throw new BackendError(
      "UNSUPPORTED_TARGET",
      "Edit would modify a file outside the project",
      { reason: "outside_project", path: fileName }
    );
  }
  return path;
}
function readBytes(root, rel) {
  const path = join3(root, rel);
  try {
    if (!isWithin(root, realpathSync3(path)))
      throw new Error("Source is outside root");
    const fd = openSync(
      path,
      constants.O_RDONLY | constants.O_NOFOLLOW | constants.O_NONBLOCK
    );
    try {
      if (!fstatSync(fd).isFile())
        throw new Error("Source is not a regular file");
      return readFileSync2(fd);
    } finally {
      closeSync(fd);
    }
  } catch {
    throw new BackendError(
      "UNSUPPORTED_TARGET",
      "Cannot read a regular source file",
      {
        reason: "not_regular_file",
        path: rel
      }
    );
  }
}
function hashFile(root, rel) {
  return baseHash(readBytes(root, rel));
}
function baseHash(bytes) {
  return `sha256:${createHash("sha256").update(bytes).digest("hex")}`;
}
function readSource(root, rel) {
  const bytes = readBytes(root, rel);
  try {
    const contents = new TextDecoder("utf-8", {
      fatal: true,
      ignoreBOM: true
    }).decode(bytes);
    const bom = contents.startsWith("\uFEFF") ? "\uFEFF" : "";
    return { text: contents.slice(bom.length), bom, bytes };
  } catch {
    throw new BackendError("UNSUPPORTED_TARGET", "Source is not UTF-8", {
      reason: "not_utf8",
      path: rel
    });
  }
}
function lineBounds(text) {
  const lines = [];
  let start = 0;
  for (const match of text.matchAll(/\r\n|[\r\n\u2028\u2029]/g)) {
    lines.push({ start, end: match.index });
    start = match.index + match[0].length;
  }
  lines.push({ start, end: text.length });
  return lines;
}
function offsetAt(lines, { line, offset }) {
  const range = lines[line - 1];
  if (!Number.isInteger(line) || !Number.isInteger(offset) || !range || offset < 1 || offset > range.end - range.start + 1) {
    throw new BackendError(
      "ENGINE_ERROR",
      "tsserver location is outside the source",
      {
        reason: "bad_location",
        line,
        offset
      }
    );
  }
  return range.start + offset - 1;
}
function toOffset(text, location) {
  return offsetAt(lineBounds(text), location);
}
function applyEdits(text, edits) {
  const lines = lineBounds(text);
  const offsets = edits.map(({ start, end, newText }) => ({
    start: offsetAt(lines, start),
    end: offsetAt(lines, end),
    newText
  })).sort((a, b) => a.start - b.start || a.end - b.end);
  const parts = [];
  let previous;
  let position = 0;
  for (const edit of offsets) {
    const sameRange = previous?.start === edit.start && previous.end === edit.end;
    if (sameRange && previous?.newText === edit.newText) continue;
    if (edit.end < edit.start) {
      throw new BackendError(
        "ENGINE_ERROR",
        "tsserver edit has a reversed range",
        { reason: "bad_location" }
      );
    }
    if (sameRange || position > edit.start) {
      throw new BackendError("ENGINE_ERROR", "tsserver edits overlap", {
        reason: "overlapping_edits"
      });
    }
    parts.push(text.slice(position, edit.start), edit.newText);
    position = edit.end;
    previous = edit;
  }
  parts.push(text.slice(position));
  return parts.join("");
}
var SourceFiles = class {
  constructor(root) {
    this.root = root;
  }
  root;
  sources = /* @__PURE__ */ new Map();
  read(path) {
    const cached = this.sources.get(path);
    if (cached) return cached;
    const source = readSource(this.root, path);
    this.sources.set(path, source);
    return source;
  }
  buildEdits(fileEdits) {
    const edits = [];
    const hashes = [];
    for (const path of [...fileEdits.keys()].sort()) {
      const file = this.read(path);
      const editsForFile = fileEdits.get(path) ?? [];
      const contents = applyEdits(file.text, editsForFile);
      if (contents === file.text) continue;
      edits.push({ path, new_content: file.bom + contents });
      hashes.push([path, baseHash(file.bytes)]);
    }
    return { edits, base_hashes: Object.fromEntries(hashes) };
  }
};
function assertUnchanged(root, paths, startedAtNs) {
  for (const path of paths) {
    try {
      const stat = lstatSync2(join3(root, path), { bigint: true });
      if (stat.isFile() && stat.mtimeNs < startedAtNs && stat.ctimeNs < startedAtNs)
        continue;
    } catch {
    }
    throw new BackendError(
      "BACKEND_RACE",
      "Source changed while planning the edit",
      { path }
    );
  }
}

// src/contexts.ts
import { createHash as createHash2 } from "node:crypto";
import {
  mkdirSync,
  mkdtempSync,
  readFileSync as readFileSync3,
  realpathSync as realpathSync4,
  rmSync,
  statSync as statSync3,
  writeFileSync
} from "node:fs";
import { tmpdir } from "node:os";
import {
  basename,
  dirname as dirname2,
  isAbsolute as isAbsolute3,
  join as join4,
  relative as relative5,
  resolve as resolve3
} from "node:path";
import { isDeepStrictEqual } from "node:util";

// src/tsserver.ts
import { spawn as spawn2 } from "node:child_process";
function protocolError(message) {
  return new BackendError("ENGINE_ERROR", message, { reason: "protocol" });
}
var FrameReader = class {
  header = Buffer.alloc(0);
  chunks = [];
  remaining = 0;
  push(chunk) {
    const frames = [];
    while (chunk.length > 0) {
      if (this.remaining === 0) {
        const input = Buffer.concat([this.header, chunk]);
        const split = input.indexOf("\r\n\r\n");
        if (split < 0) {
          if (input.length > 64)
            throw protocolError("Invalid tsserver frame header");
          this.header = input;
          break;
        }
        const header = input.subarray(0, split).toString("latin1");
        const length = /^Content-Length: (\d+)$/.exec(header);
        this.remaining = Number(length?.[1]);
        if (!Number.isSafeInteger(this.remaining) || this.remaining <= 0) {
          throw protocolError("Invalid tsserver Content-Length");
        }
        this.header = Buffer.alloc(0);
        chunk = input.subarray(split + 4);
      }
      const used = Math.min(chunk.length, this.remaining);
      this.chunks.push(chunk.subarray(0, used));
      this.remaining -= used;
      chunk = chunk.subarray(used);
      if (this.remaining === 0) {
        const body = Buffer.concat(this.chunks);
        this.chunks = [];
        try {
          frames.push(
            JSON.parse(new TextDecoder("utf-8", { fatal: true }).decode(body))
          );
        } catch {
          throw protocolError("Invalid tsserver frame body");
        }
      }
    }
    return frames;
  }
};
function isProjectList(body) {
  return Array.isArray(body) && body.every((entry) => {
    if (typeof entry !== "object" || entry === null || !("info" in entry))
      return false;
    const { info } = entry;
    return typeof info === "object" && info !== null && "projectName" in info && typeof info.projectName === "string" && "isInferred" in info && typeof info.isInferred === "boolean";
  });
}
function isLocation(value) {
  return typeof value === "object" && value !== null && "line" in value && typeof value.line === "number" && Number.isInteger(value.line) && value.line > 0 && "offset" in value && typeof value.offset === "number" && Number.isInteger(value.offset) && value.offset > 0;
}
function isSemanticDiagnostics(body) {
  return Array.isArray(body) && body.every((entry) => {
    return typeof entry === "object" && entry !== null && "start" in entry && isLocation(entry.start) && "end" in entry && isLocation(entry.end) && "code" in entry && Number.isInteger(entry.code) && "text" in entry && typeof entry.text === "string" && "category" in entry && (entry.category === "error" || entry.category === "warning" || entry.category === "suggestion" || entry.category === "message");
  });
}
var TsServer = class _TsServer {
  constructor(engine, root, requestTimeoutMs) {
    this.requestTimeoutMs = requestTimeoutMs;
    const child = spawn2(
      process.execPath,
      [
        engine.tsserverPath,
        "--disableAutomaticTypingAcquisition",
        "--suppressDiagnosticEvents",
        "--noGetErrOnBackgroundUpdate",
        "--locale",
        "en"
      ],
      { cwd: root, env: engineEnvironment(), stdio: ["pipe", "pipe", "pipe"] }
    );
    this.child = child;
    this.exited = new Promise((resolve5) => {
      child.once("exit", () => {
        this.fail(this.exitError());
        resolve5();
      });
      child.once("close", () => {
        this.fail(this.exitError());
        resolve5();
      });
    });
    child.on("error", () => this.fail(this.exitError()));
    child.stdin.on("error", () => this.fail(this.exitError()));
    child.stdout.on("end", () => this.fail(this.exitError()));
    child.stdout.on("error", () => this.fail(this.exitError()));
    child.stdout.on("data", (data) => {
      if (this.failure) return;
      try {
        for (const frame of this.frames.push(data)) this.accept(frame);
      } catch (error) {
        this.fail(
          error instanceof BackendError ? error : protocolError(String(error))
        );
      }
    });
    child.stderr.setEncoding("utf8").on("data", (data) => {
      this.stderr = (this.stderr + data).slice(-4e3);
    });
  }
  requestTimeoutMs;
  child;
  exited;
  pending = /* @__PURE__ */ new Map();
  frames = new FrameReader();
  sequence = 0;
  stderr = "";
  failure;
  stopping;
  static async start(engine, root, requestTimeoutMs, formatOptions) {
    const server = new _TsServer(engine, root, requestTimeoutMs);
    try {
      await server.request("configure", {
        ...formatOptions === void 0 ? {} : { formatOptions },
        preferences: {
          providePrefixAndSuffixTextForRename: true,
          allowTextChangesInNewFiles: true
        }
      });
      return server;
    } catch (error) {
      await server.stop();
      throw error;
    }
  }
  exitError() {
    return new BackendError("ENGINE_ERROR", "tsserver exited", {
      reason: "exited",
      exit_code: this.child.exitCode,
      signal: this.child.signalCode,
      stderr_tail: this.stderr
    });
  }
  fail(error) {
    this.failure ??= error;
    for (const entry of this.pending.values()) {
      clearTimeout(entry.timer);
      entry.reject(this.failure);
    }
    this.pending.clear();
  }
  accept(frame) {
    if (typeof frame !== "object" || frame === null || !("type" in frame)) {
      throw protocolError("Invalid tsserver message");
    }
    if (frame.type === "event") return;
    if (frame.type !== "response" || !("request_seq" in frame) || typeof frame.request_seq !== "number" || !("success" in frame) || typeof frame.success !== "boolean") {
      throw protocolError("Invalid tsserver response");
    }
    const seq = frame.request_seq;
    const entry = this.pending.get(seq);
    if (!entry) return;
    this.pending.delete(seq);
    clearTimeout(entry.timer);
    const { command } = entry;
    if (frame.success) {
      const body = "body" in frame ? frame.body : void 0;
      if (command === "configure" || command === "openExternalProject" || command === "updateOpen") {
        entry.resolve(void 0);
      } else if (command === "synchronizeProjectList" && !isProjectList(body)) {
        entry.reject(protocolError("Invalid tsserver project list"));
      } else if (command === "semanticDiagnosticsSync" && !isSemanticDiagnostics(body)) {
        entry.reject(protocolError("Invalid tsserver semantic diagnostics"));
      } else if (typeof body !== "object" || body === null || (command === "getEditsForFileRename" || command === "selectionRange" || command === "getApplicableRefactors") && !Array.isArray(body)) {
        entry.reject(
          protocolError(`Missing tsserver response body for ${command}`)
        );
      } else {
        entry.resolve(body);
      }
    } else {
      const message = "message" in frame && typeof frame.message === "string" ? frame.message : "";
      const unsupported = message.startsWith("Unrecognized JSON command");
      entry.reject(
        unsupported ? new BackendError(
          "UNSUPPORTED_ENGINE",
          "tsserver does not recognize the command",
          {
            reason: "unsupported_command",
            command
          }
        ) : new BackendError("ENGINE_ERROR", "tsserver rejected the command", {
          command,
          message
        })
      );
    }
  }
  write(seq, command, args) {
    this.child.stdin.write(
      `${JSON.stringify({ seq, type: "request", command, arguments: args })}
`
    );
  }
  open(args) {
    if (this.failure) throw this.failure;
    this.write(++this.sequence, "open", args);
  }
  request(command, args) {
    return new Promise((resolve5, reject) => {
      if (this.failure || this.stopping) {
        reject(this.failure ?? this.exitError());
        return;
      }
      const seq = ++this.sequence;
      const timer = setTimeout(() => {
        this.pending.delete(seq);
        reject(
          new BackendError("ENGINE_ERROR", "tsserver did not respond", {
            reason: "no_response",
            command
          })
        );
      }, this.requestTimeoutMs ?? requestTimeout());
      this.pending.set(seq, { command, resolve: resolve5, reject, timer });
      this.write(seq, command, args);
    });
  }
  stop() {
    this.stopping ??= this.stopChild();
    return this.stopping;
  }
  async stopChild() {
    if (this.child.exitCode !== null || this.child.signalCode !== null || this.child.pid === void 0) {
      await this.exited;
      return;
    }
    if (this.child.stdin.writable)
      this.write(++this.sequence, "exit", void 0);
    let timer;
    await Promise.race([
      this.exited,
      new Promise((resolve5) => {
        timer = setTimeout(resolve5, 2e3);
      })
    ]);
    clearTimeout(timer);
    if (this.child.exitCode === null && this.child.signalCode === null)
      this.child.kill("SIGKILL");
    await this.exited;
  }
};

// src/contexts.ts
var pathOptions = /* @__PURE__ */ new Set([
  "baseUrl",
  "rootDir",
  "rootDirs",
  "typeRoots",
  "outDir",
  "outFile",
  "declarationDir",
  "tsBuildInfoFile",
  "sourceRoot",
  "mapRoot"
]);
function absolutePath(dir, value) {
  return isAbsolute3(value) ? value : resolve3(dir, value);
}
function absoluteOption(dir, value) {
  const normalize = (item) => typeof item === "string" ? absolutePath(dir, item) : item;
  return Array.isArray(value) ? value.map(normalize) : normalize(value);
}
function isRecord(value) {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}
function normalizedReferences(dir, references) {
  return references.map(
    (reference) => isRecord(reference) && typeof reference.path === "string" ? { ...reference, path: absolutePath(dir, reference.path) } : reference
  );
}
function configKeys(a, b) {
  return /* @__PURE__ */ new Set([...Object.keys(a), ...Object.keys(b)]);
}
function contextMismatch(tsconfig, key) {
  throw new BackendError(
    "UNSUPPORTED_TARGET",
    "TypeScript configuration differs in its wrapper",
    { reason: "tsconfig_context_mismatch", tsconfig, key }
  );
}
function assertEquivalentConfig(tsconfig, originalPath, original, wrapperPath, wrapper) {
  const originalDir = dirname2(originalPath);
  const wrapperDir = dirname2(wrapperPath);
  for (const key of configKeys(original, wrapper)) {
    let a = original[key];
    let b = wrapper[key];
    if (key === "compilerOptions" && isRecord(a) && isRecord(b)) {
      for (const option of configKeys(a, b)) {
        const before = pathOptions.has(option) ? absoluteOption(originalDir, a[option]) : a[option];
        const after = pathOptions.has(option) ? absoluteOption(wrapperDir, b[option]) : b[option];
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
function createWrapperConfig(configPath, config) {
  const references = Array.isArray(config.references) ? normalizedReferences(dirname2(configPath), config.references).flatMap(
    (reference) => isRecord(reference) && typeof reference.path === "string" ? [{ path: reference.path }] : []
  ) : [];
  return references.length ? { extends: configPath, references } : { extends: configPath };
}
function fallbackWrapperConfig(configPath, config) {
  const { files } = config;
  if (Object.hasOwn(config, "include") || !Array.isArray(files) || !files.every((file) => typeof file === "string")) {
    return void 0;
  }
  return {
    ...createWrapperConfig(configPath, config),
    files: files.map((file) => absolutePath(dirname2(configPath), file))
  };
}
function mergeContextEdits(root, sources, results, newFiles = []) {
  const newPaths = new Set(newFiles);
  const alternatives = /* @__PURE__ */ new Map();
  for (const { tsconfig, files, wrapperPath } of results) {
    const contextEdits = /* @__PURE__ */ new Map();
    for (const { fileName, textChanges } of files) {
      if (wrapperPath !== void 0 && equivalentConfig(wrapperPath, fileName))
        continue;
      const path = relativeEditPath(root, fileName);
      const edits2 = contextEdits.get(path) ?? [];
      for (const change of textChanges) edits2.push(change);
      contextEdits.set(path, edits2);
    }
    for (const [path, changes] of contextEdits) {
      const source = newPaths.has(path) ? void 0 : sources.read(path);
      const previous = source?.text ?? "";
      const normalized = source ? changes : changes.map((change) => {
        const { start, end } = change;
        if (start.line === 0 && start.offset === 0 && end.line === 0 && end.offset === 0) {
          const position = { line: 1, offset: 1 };
          return { ...change, start: position, end: position };
        }
        return change;
      });
      const contents = applyEdits(previous, normalized);
      if (contents === previous) continue;
      const fullContents = (source?.bom ?? "") + contents;
      const groups = alternatives.get(path) ?? /* @__PURE__ */ new Map();
      const tsconfigs = groups.get(fullContents) ?? [];
      tsconfigs.push(tsconfig);
      groups.set(fullContents, tsconfigs);
      alternatives.set(path, groups);
    }
  }
  const edits = [];
  const creates = [];
  const hashes = [];
  const conflicts = [];
  for (const [path, groups] of [...alternatives].sort(
    ([a], [b]) => a < b ? -1 : 1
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
          sha256: createHash2("sha256").update(contents).digest("hex")
        }))
      });
    }
  }
  return { edits, creates, base_hashes: Object.fromEntries(hashes), conflicts };
}
function selectContexts(root, explicit) {
  const configs = discoverConfigs(root, explicit);
  const selected = explicit ? [
    ...new Set(
      explicit.map((value) => relative5(root, resolve3(root, value)))
    )
  ] : configs;
  if (!selected.length) {
    throw new BackendError(
      "UNSUPPORTED_TARGET",
      "No TypeScript configuration selected",
      {
        reason: "no_tsconfig"
      }
    );
  }
  const searched = new Set(selected);
  const warnings = configs.filter((path) => !searched.has(path)).sort().map((path) => ({
    code: "TSCONFIG_NOT_SEARCHED",
    message: `References from ${path} were not searched`,
    path
  }));
  return { configs, selected, warnings };
}
function assertTempOutside(root, boundary, path) {
  const actual = realpathSync4(path);
  if (isWithin(root, actual) || isWithin(boundary, actual)) {
    throw new BackendError(
      "ENGINE_ERROR",
      "Temporary directory is inside the target",
      {
        reason: "temp_inside_root",
        path: actual
      }
    );
  }
}
async function withContextDirectory(root, run) {
  const boundary = engineBoundary(root);
  const base = realpathSync4(tmpdir());
  assertTempOutside(root, boundary, base);
  const tempDir = mkdtempSync(join4(base, "sem-refactor-ts-"));
  try {
    assertTempOutside(root, boundary, tempDir);
    return await run(tempDir);
  } finally {
    rmSync(tempDir, { recursive: true, force: true });
  }
}
async function prepareContext(engine, root, tsconfig, tempDir, index) {
  const originalPath = join4(root, tsconfig);
  const directory = join4(tempDir, `ctx-${index}`);
  const externalProject = join4(directory, "external");
  mkdirSync(directory);
  if (["tsconfig.json", "jsconfig.json"].includes(basename(originalPath))) {
    return {
      tsconfig,
      projectConfig: originalPath,
      externalProject,
      warnings: []
    };
  }
  const original = await showConfig(engine, root, originalPath);
  if ("error" in original) contextMismatch(tsconfig, "showConfig");
  const projectConfig = join4(directory, "tsconfig.json");
  writeFileSync(
    projectConfig,
    JSON.stringify(createWrapperConfig(originalPath, original.config))
  );
  let wrapped = await showConfig(engine, root, projectConfig);
  if ("error" in wrapped) {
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
    wrapped.config
  );
  const warnings = [];
  if (/"(?:files|include|exclude)"/.test(readFileSync3(originalPath, "utf8"))) {
    warnings.push({
      code: "TSCONFIG_NOT_UPDATED",
      message: `${tsconfig} is not updated for moved files`,
      path: tsconfig
    });
  }
  return { tsconfig, projectConfig, externalProject, warnings };
}
function unexpectedProject(expected, actual) {
  throw new BackendError(
    "ENGINE_ERROR",
    "tsserver selected an unexpected project",
    {
      reason: "unexpected_project",
      expected,
      actual
    }
  );
}
async function verifyContext(session, context) {
  const { projectConfig, tsconfig } = context;
  let project;
  try {
    project = await session.request("projectInfo", {
      file: projectConfig,
      projectFileName: projectConfig,
      needFileNameList: false
    });
  } catch (error) {
    if (error instanceof BackendError && error.code === "ENGINE_ERROR" && error.details.command === "projectInfo" && error.details.reason === void 0) {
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
        tsconfig
      }
    );
  }
}
async function contextContains(session, { projectConfig }, absolutePath2) {
  const { fileNames } = await session.request("projectInfo", {
    file: projectConfig,
    projectFileName: projectConfig,
    needFileNameList: true
  });
  if (!Array.isArray(fileNames) || fileNames.some((file) => typeof file !== "string")) {
    throw new BackendError(
      "ENGINE_ERROR",
      "Invalid tsserver project file list",
      {
        reason: "protocol"
      }
    );
  }
  return fileNames.some((file) => equivalentConfig(absolutePath2, file));
}
async function openContext(session, context) {
  await session.request("openExternalProject", {
    projectFileName: context.externalProject,
    rootFiles: [{ fileName: context.projectConfig }],
    options: {}
  });
  await verifyContext(session, context);
}
function unexpectedContextProjects(projects, allowed) {
  return projects.filter(
    ({ info }) => info.isInferred || !allowed.some((config) => equivalentConfig(config, info.projectName))
  );
}
async function referencedConfigs(engine, root, original) {
  const pending = [original];
  const visited = /* @__PURE__ */ new Set();
  const references = [];
  for (const config of pending) {
    let actual;
    try {
      actual = realpathSync4.native(config);
    } catch {
      return [];
    }
    if (visited.has(actual)) continue;
    visited.add(actual);
    const result = await showConfig(engine, root, config);
    if ("error" in result) return [];
    if (!Array.isArray(result.config.references)) continue;
    for (const ref of normalizedReferences(
      dirname2(config),
      result.config.references
    )) {
      if (!isRecord(ref) || typeof ref.path !== "string") return [];
      let path = ref.path;
      try {
        if (statSync3(path).isDirectory()) path = join4(path, "tsconfig.json");
      } catch {
        return [];
      }
      pending.push(path);
      references.push(path);
    }
  }
  return references;
}
async function verifyIsolation(session, engine, root, context) {
  const projects = await session.request("synchronizeProjectList", {
    knownProjects: []
  });
  let unexpected = unexpectedContextProjects(projects, [
    context.projectConfig,
    context.externalProject
  ]);
  if (unexpected.some(({ info }) => !info.isInferred)) {
    const references = await referencedConfigs(
      engine,
      root,
      join4(root, context.tsconfig)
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
        projects: unexpected.map(({ info }) => info.projectName)
      }
    );
  }
}
async function runInContexts(engine, root, contexts, compute, formatOptions) {
  const results = [];
  for (const context of contexts) {
    const session = await TsServer.start(
      engine,
      root,
      void 0,
      formatOptions
    );
    try {
      await openContext(session, context);
      const files = await compute(session, context);
      await verifyIsolation(session, engine, root, context);
      results.push({
        tsconfig: context.tsconfig,
        files,
        wrapperPath: context.projectConfig === join4(root, context.tsconfig) ? void 0 : context.projectConfig
      });
    } finally {
      await session.stop();
    }
  }
  return results;
}

// src/paths.ts
import {
  lstatSync as lstatSync3,
  readdirSync as readdirSync2,
  realpathSync as realpathSync5,
  statSync as statSync4
} from "node:fs";
import { isAbsolute as isAbsolute4, join as join5 } from "node:path";
function planMovePaths(root, from, to) {
  for (const [field, path] of Object.entries({ from, to })) {
    if (isAbsolute4(path) || path.split("/").some((part) => ["", ".", ".."].includes(part))) {
      invalid(field);
    }
  }
  if (from === to || to.startsWith(`${from}/`)) invalid("to");
  for (const path of [from, to]) {
    if (path.split("/").includes("node_modules")) {
      throw new BackendError(
        "UNSUPPORTED_TARGET",
        "Move is outside the project",
        {
          reason: "outside_project",
          path
        }
      );
    }
  }
  const source = readMoveSource(root, from);
  const isDirectory = source.isDirectory();
  const moves = [];
  const warnings = [];
  if (isDirectory) {
    collectMoves(root, from, to, moves, warnings);
    if (moves.length === 0) {
      throw new BackendError(
        "UNSUPPORTED_TARGET",
        "Directory has no files to move",
        {
          reason: "empty_directory",
          path: from
        }
      );
    }
    moves.sort((a, b) => a.from < b.from ? -1 : a.from > b.from ? 1 : 0);
    warnings.sort((a, b) => a.path < b.path ? -1 : a.path > b.path ? 1 : 0);
  } else {
    moves.push({ from, to });
  }
  assertMissingDestination(root, to, from, source);
  if (isDirectory) {
    for (const move of moves) assertMissingDestination(root, move.to);
  }
  return { isDirectory, moves, warnings };
}
function readMoveSource(root, from) {
  const absolute = join5(root, from);
  try {
    const stats = lstatSync3(absolute, { bigint: true });
    if ((stats.isFile() || stats.isDirectory()) && isWithin(root, realpathSync5(absolute))) {
      return stats;
    }
  } catch {
    return invalid("from");
  }
  return invalid("from");
}
function collectMoves(root, from, to, moves, warnings) {
  for (const entry of readdirSync2(join5(root, from), { withFileTypes: true })) {
    const path = `${from}/${entry.name}`;
    const destination = `${to}/${entry.name}`;
    if (entry.isFile()) {
      moves.push({ from: path, to: destination });
    } else if (entry.isDirectory()) {
      const previous = moves.length;
      collectMoves(root, path, destination, moves, warnings);
      if (moves.length === previous) {
        warnings.push({
          code: "EMPTY_DIRECTORY_NOT_MOVED",
          message: `Empty directory ${path} is not moved`,
          path
        });
      }
    } else {
      throw new BackendError(
        "UNSUPPORTED_TARGET",
        "Move source is not a regular file",
        {
          reason: "not_regular_file",
          path
        }
      );
    }
  }
}
function assertDestinationParents(root, to) {
  const parts = to.split("/");
  let parent = root;
  for (const part of parts.slice(0, -1)) {
    parent = join5(parent, part);
    const entry = lstatSync3(parent, { throwIfNoEntry: false });
    if (!entry) return;
    if (entry.isDirectory()) continue;
    if (entry.isSymbolicLink()) {
      try {
        if (statSync4(parent).isDirectory()) continue;
      } catch {
      }
    }
    destinationExists(to);
  }
}
function assertMissingDestination(root, to, from, source) {
  assertDestinationParents(root, to);
  const target = lstatSync3(join5(root, to), {
    bigint: true,
    throwIfNoEntry: false
  });
  if (!target) return;
  if (source && target.dev === source.dev && target.ino === source.ino) {
    if (source.isDirectory()) {
      throw new BackendError(
        "UNSUPPORTED_TARGET",
        "Case-only directory moves are unsupported",
        {
          reason: "case_only_directory_rename",
          path: to
        }
      );
    }
    if (from !== void 0 && from !== to && from.normalize("NFC").toLowerCase() === to.normalize("NFC").toLowerCase() && realpathSync5.native(join5(root, from)) === realpathSync5.native(join5(root, to))) {
      return;
    }
  }
  destinationExists(to);
}
function destinationExists(path) {
  throw new BackendError(
    "DESTINATION_EXISTS",
    "Move destination already exists",
    { path }
  );
}

// src/movefile.ts
function addSuffix(patterns, path) {
  const parts = path.split("/");
  if (parts.length >= 2) patterns.push(parts.slice(-2).join("/"));
}
function pathPatterns(path, isDirectory) {
  const patterns = [path];
  if (isDirectory) {
    addSuffix(patterns, path);
  } else {
    const stem = path.slice(0, path.length - posix.extname(path).length);
    patterns.push(stem);
    addSuffix(patterns, stem);
    const parent = posix.dirname(stem);
    if (posix.basename(stem) === "index" && parent !== ".") {
      patterns.push(parent);
      addSuffix(patterns, parent);
    }
  }
  return [
    ...new Set(
      patterns.map(
        (pattern) => pattern.includes("/") ? pattern : `/${pattern}`
      )
    )
  ];
}
function leftoverPatterns(from, to, isDirectory) {
  const newPatterns = pathPatterns(to, isDirectory);
  return pathPatterns(from, isDirectory).filter(
    (oldPattern) => !newPatterns.some((pattern) => pattern.includes(oldPattern))
  );
}
async function moveFile({
  root,
  args: { from, to },
  options,
  startedAtNs
}) {
  const paths = planMovePaths(root, from, to);
  const engine = resolveEngine(root);
  const { configs, selected, warnings } = selectContexts(
    root,
    options.tsconfigs
  );
  await assertConfigsWithoutPlugins(engine, root, configs);
  const plan = await withContextDirectory(root, async (tempDir) => {
    const contexts = [];
    for (const [index, tsconfig] of selected.entries()) {
      contexts.push(
        await prepareContext(engine, root, tsconfig, tempDir, index)
      );
    }
    const results = await runInContexts(
      engine,
      root,
      contexts,
      async (session) => {
        const files = await session.request("getEditsForFileRename", {
          oldFilePath: join6(root, from),
          newFilePath: join6(root, to)
        });
        for (const file of files) {
          if ("isNewFile" in file && file.isNewFile === true) {
            throw new BackendError(
              "ENGINE_ERROR",
              "tsserver proposed a new file",
              {
                reason: "unexpected_new_file",
                path: file.fileName
              }
            );
          }
        }
        return files;
      }
    );
    const changes = mergeContextEdits(root, new SourceFiles(root), results);
    const hashes = new Map(Object.entries(changes.base_hashes));
    for (const move of paths.moves) {
      if (!hashes.has(move.from))
        hashes.set(move.from, hashFile(root, move.from));
    }
    return {
      edits: changes.edits,
      moves: paths.moves,
      creates: [],
      deletes: [],
      base_hashes: Object.fromEntries(hashes),
      warnings: [
        ...warnings,
        ...contexts.flatMap((context) => context.warnings),
        ...paths.warnings
      ],
      conflicts: changes.conflicts,
      leftover_patterns: leftoverPatterns(from, to, paths.isDirectory),
      engine: { name: "tsserver", version: engine.version }
    };
  });
  assertUnchanged(root, Object.keys(plan.base_hashes), startedAtNs);
  return plan;
}

// src/movesymbol.ts
import { lstatSync as lstatSync5, realpathSync as realpathSync7 } from "node:fs";
import { basename as basename2, isAbsolute as isAbsolute6, join as join9, relative as relative8 } from "node:path";

// src/format.ts
import { dirname as dirname3, join as join7, relative as relative6, resolve as resolve4, sep as sep4 } from "node:path";
function readText(sources, path) {
  try {
    return sources.read(path).text;
  } catch {
    return "";
  }
}
function inferIndentation(text) {
  let width = Infinity;
  let indented = 0;
  let tabs = 0;
  for (const line of text.split(/\r?\n/)) {
    const indent = /^[ \t]+/.exec(line)?.[0];
    const rest = line.trimStart();
    if (!indent || !rest || rest.startsWith("*")) continue;
    indented++;
    if (indent.startsWith("	")) {
      tabs++;
    } else {
      const spaces = indent.indexOf("	");
      width = Math.min(width, spaces === -1 ? indent.length : spaces);
    }
  }
  if (tabs > indented / 2) return "tab";
  return width >= 2 && width <= 8 ? width : void 0;
}
function globRegex(glob) {
  let pattern = "";
  const tokens = /\*\*\/|\*\*|\*|\?|\{[^{}]*\}|\[[^\]]*\]|./gu;
  for (const [token] of glob.matchAll(tokens)) {
    if (token === "**/") pattern += "(?:.*/)?";
    else if (token === "**") pattern += ".*";
    else if (token === "*") pattern += "[^/]*";
    else if (token === "?") pattern += "[^/]";
    else if (token.startsWith("{") && token.endsWith("}")) {
      const alternatives = token.slice(1, -1).split(",");
      if (alternatives.length < 2) throw new Error("Unsupported glob");
      pattern += `(?:${alternatives.map(globRegex).join("|")})`;
    } else if (token.startsWith("[") && token.endsWith("]")) {
      const body = token.slice(1, -1);
      const negated = body.startsWith("!");
      const characters = negated ? body.slice(1) : body;
      if (!characters || characters.includes("\\"))
        throw new Error("Unsupported glob");
      pattern += "(?!/)[" + (negated ? "^" : "") + characters.replace(/\^/g, "\\^") + "]";
    } else {
      if ("[]{}\\".includes(token)) throw new Error("Unsupported glob");
      pattern += token.replace(/[.+^$()|]/g, "\\$&");
    }
  }
  return pattern;
}
function matchesSection(glob, path) {
  if (!glob) return false;
  try {
    const prefix = glob.includes("/") ? "" : "(?:.*/)?";
    return new RegExp(
      `^${prefix}${globRegex(glob.replace(/^\//, ""))}$`,
      "u"
    ).test(path);
  } catch {
    return false;
  }
}
function positiveInteger(value) {
  const size = Number(value);
  return /^\d+$/.test(value) && Number.isSafeInteger(size) && size > 0 ? size : void 0;
}
function parseEditorConfig(text, path) {
  const settings = {};
  let stop = false;
  let preamble = true;
  let matches = false;
  for (const raw of text.split(/\r?\n/)) {
    const line = raw.trim();
    if (line.startsWith("[")) {
      preamble = false;
      matches = line.endsWith("]") && matchesSection(line.slice(1, -1), path);
      continue;
    }
    const property = /^([a-z_]+)\s*=\s*(\S+)$/i.exec(line);
    if (!property) continue;
    const key = property[1].toLowerCase();
    const value = property[2].toLowerCase();
    if (preamble && key === "root" && (value === "true" || value === "false"))
      stop = value === "true";
    if (!matches) continue;
    if (key === "indent_style" && (value === "tab" || value === "space")) {
      settings.indentStyle = value;
    } else if (key === "indent_size" || key === "tab_width") {
      const size = positiveInteger(value);
      if (key === "indent_size" && (size !== void 0 || value === "tab"))
        settings.indentSize = size ?? "tab";
      if (key === "tab_width" && size !== void 0) settings.tabWidth = size;
    }
  }
  return { settings, stop };
}
function editorConfigOptions(root, from, sources) {
  const file = resolve4(root, from);
  let settings = {};
  for (let directory = dirname3(file); isWithin(root, directory); directory = dirname3(directory)) {
    const config = join7(relative6(root, directory), ".editorconfig");
    const path = relative6(directory, file).split(sep4).join("/");
    const { settings: current, stop } = parseEditorConfig(
      readText(sources, config),
      path
    );
    settings = { ...current, ...settings };
    if (stop || directory === root || directory === dirname3(directory)) break;
  }
  const indentSize = settings.indentSize === "tab" ? settings.tabWidth : settings.indentSize;
  return {
    indentSize,
    tabSize: settings.tabWidth ?? indentSize,
    convertTabsToSpaces: settings.indentStyle === void 0 ? void 0 : settings.indentStyle === "space"
  };
}
function inferFormatOptions(root, from, to, existing, sources = new SourceFiles(root)) {
  const text = readText(sources, from);
  const indent = inferIndentation(text) ?? (existing ? inferIndentation(readText(sources, to)) : void 0);
  const options = {};
  if (typeof indent === "number") {
    options.indentSize = options.tabSize = indent;
    options.convertTabsToSpaces = true;
  } else {
    const config = editorConfigOptions(root, from, sources);
    if (indent === "tab") {
      options.indentSize = config.indentSize ?? 4;
      options.tabSize = config.tabSize ?? 4;
      options.convertTabsToSpaces = false;
    } else {
      if (config.indentSize !== void 0)
        options.indentSize = config.indentSize;
      if (config.tabSize !== void 0) options.tabSize = config.tabSize;
      if (config.convertTabsToSpaces !== void 0)
        options.convertTabsToSpaces = config.convertTabsToSpaces;
    }
  }
  if (text.includes("{}") && !text.includes("{ }")) {
    return {
      ...options,
      insertSpaceAfterOpeningAndBeforeClosingEmptyBraces: false
    };
  }
  return Object.keys(options).length ? options : void 0;
}
function normalizeCreatedFile(content) {
  const bom = content.startsWith("\uFEFF") ? "\uFEFF" : "";
  const text = content.slice(bom.length).replace(/^(?:[^\S\r\n]*\r?\n)+/, "");
  const directives = /^(?:[^\S\r\n]*(?:"(?:[^"\\\r\n]|\\[^\r\n])*"|'(?:[^'\\\r\n]|\\[^\r\n])*')[^\S\r\n]*;?[^\S\r\n]*\r?\n)*/.exec(
    text
  )?.[0] ?? "";
  const rest = text.slice(directives.length);
  if (!/^import\b/.test(rest)) return bom + text;
  const normalized = rest.replace(
    /(\r?\n[^\S\r\n]*\r?\n)(?:[^\S\r\n]*\r?\n)*/,
    "$1"
  );
  return bom + directives + normalized;
}
function normalizeSourceEnding(original, result) {
  const contentEnd = result.trimEnd().length;
  let newline = result.indexOf("\n", contentEnd);
  if (!original.endsWith("\n")) {
    if (contentEnd === 0) return "";
    if (newline === -1) return result;
    return result.slice(
      0,
      result[newline - 1] === "\r" ? newline - 1 : newline
    );
  }
  const originalContentEnd = original.trimEnd().length;
  const originalBreaks = original.slice(originalContentEnd).match(/\n/g)?.length ?? 0;
  const limit = originalBreaks - Number(originalContentEnd > 0) + Number(contentEnd > 0);
  if (limit === 0) return "";
  for (let count = 1; count < limit && newline !== -1; count++) {
    newline = result.indexOf("\n", newline + 1);
  }
  return newline === -1 ? result : result.slice(0, newline + 1);
}

// src/rename.ts
import { lstatSync as lstatSync4, realpathSync as realpathSync6 } from "node:fs";
import { isAbsolute as isAbsolute5, join as join8, relative as relative7, sep as sep5 } from "node:path";
var topLevelKinds = /* @__PURE__ */ new Set([
  "class",
  "interface",
  "type",
  "enum",
  "function",
  "const",
  "let",
  "var",
  "module"
]);
var ownerKinds = /* @__PURE__ */ new Set(["class", "interface", "enum"]);
var memberKinds = /* @__PURE__ */ new Set([
  "method",
  "property",
  "getter",
  "setter",
  "enum member"
]);
var kindsByScope = {
  top: topLevelKinds,
  owner: ownerKinds,
  member: memberKinds
};
var reserved = new Set(
  "await break case catch class const continue debugger default delete do else enum export extends false finally for function if implements import in instanceof interface let new null package private protected public return static super switch this throw true try typeof var void while with yield".split(" ")
);
function isIdentifier(name) {
  return /^[\p{ID_Start}$_][\p{ID_Continue}$\u200C\u200D]*$/u.test(name) && !reserved.has(name);
}
function describe(node) {
  return { kind: node.kind, line: node.spans[0].start.line };
}
function select(items, name, scope, operation = "rename") {
  const kinds = kindsByScope[scope];
  const matches = items.filter(
    (item) => item.text === name && kinds.has(item.kind)
  );
  if (matches.length === 1) return matches[0];
  if (matches.length === 2 && scope === "member" && matches.some((item) => item.kind === "getter") && matches.some((item) => item.kind === "setter")) {
    return matches[0];
  }
  if (matches.length > 1) {
    throw new BackendError(
      "SYMBOL_AMBIGUOUS",
      "Multiple TypeScript declarations match the symbol",
      {
        candidates: matches.map((item) => ({
          ...describe(item),
          kindModifiers: item.kindModifiers
        }))
      }
    );
  }
  if (scope !== "owner" && items.some((item) => item.text === name && item.kind === "alias")) {
    throw new BackendError(
      "UNSUPPORTED_TARGET",
      `TypeScript aliases are not ${operation} targets`,
      {
        reason: "alias"
      }
    );
  }
  throw new BackendError(
    "SYMBOL_NOT_FOUND",
    "TypeScript symbol was not found",
    { symbol: name }
  );
}
function renameLocation(tree, names, newName) {
  let scope = tree.childItems ?? [];
  if (names.length === 2) {
    scope = select(scope, names[0], "owner").childItems ?? [];
    if (names[1] === "constructor") {
      throw new BackendError(
        "UNSUPPORTED_TARGET",
        "A constructor cannot be renamed",
        {
          reason: "constructor"
        }
      );
    }
  }
  const target = select(
    scope,
    names[names.length - 1],
    names.length === 2 ? "member" : "top"
  );
  if (!target.nameSpan) {
    throw new BackendError(
      "UNSUPPORTED_TARGET",
      "TypeScript did not report a name location",
      {
        reason: "no_name_span"
      }
    );
  }
  const existing = scope.find((item) => item.text === newName);
  if (existing) {
    throw new BackendError(
      "NAME_CONFLICT",
      "New name already exists in the declaration scope",
      {
        existing: describe(existing)
      }
    );
  }
  return target.nameSpan.start;
}
function requestedFile(root, file) {
  if (isAbsolute5(file) || file.split(sep5).includes("..")) invalid("file");
  const path = join8(root, file);
  try {
    if (lstatSync4(path).isFile() && isWithin(root, realpathSync6(path)))
      return path;
  } catch {
    return invalid("file");
  }
  return invalid("file");
}
function renameEdits(path, text, locations, { oldName, newName, scope }) {
  return locations.map(({ start, end, prefixText = "", suffixText = "" }) => {
    if (scope === "member" || suffixText === "") {
      return { start, end, newText: prefixText + newName + suffixText };
    }
    if (prefixText === "" && suffixText === `: ${oldName}` && text.slice(toOffset(text, start), toOffset(text, end)) === oldName) {
      return { start, end, newText: `${oldName}: ${newName}` };
    }
    throw new BackendError(
      "UNSUPPORTED_TARGET",
      "Unexpected tsserver rename suffix",
      {
        reason: "unexpected_rename_text",
        path,
        line: start.line,
        suffix_text: suffixText
      }
    );
  });
}
async function rename({
  root,
  args,
  options,
  startedAtNs
}) {
  const file = requestedFile(root, args.file);
  const rel = relative7(root, file);
  const names = args.symbol.split(".");
  if (names.length > 2 || names.some((name) => name === "")) invalid("symbol");
  const oldName = names[names.length - 1];
  if (!isIdentifier(args.new_name) || args.new_name === oldName)
    invalid("new_name");
  if (rel.split(sep5).includes("node_modules")) {
    throw new BackendError(
      "UNSUPPORTED_TARGET",
      "Source is in a dependency directory",
      {
        reason: "outside_project",
        path: file
      }
    );
  }
  const engine = resolveEngine(root);
  const { configs, selected, warnings } = selectContexts(
    root,
    options.tsconfigs
  );
  await assertConfigsWithoutPlugins(engine, root, configs);
  const plan = await withContextDirectory(root, async (tempDir) => {
    const contexts = [];
    for (const [index, tsconfig] of selected.entries()) {
      contexts.push(
        await prepareContext(engine, root, tsconfig, tempDir, index)
      );
    }
    const sources = new SourceFiles(root);
    let containsSource = false;
    const results = await runInContexts(
      engine,
      root,
      contexts,
      async (session, context) => {
        if (!await contextContains(session, context, file)) return [];
        containsSource = true;
        const projectFileName = context.projectConfig;
        const tree = await session.request("navtree", {
          file,
          projectFileName
        });
        const position = renameLocation(tree, names, args.new_name);
        const result = await session.request("rename", {
          file,
          projectFileName,
          ...position,
          findInStrings: false,
          findInComments: false
        });
        if (!result.info.canRename) {
          throw new BackendError(
            "UNSUPPORTED_TARGET",
            "TypeScript cannot rename the symbol",
            {
              reason: "cannot_rename",
              message: result.info.localizedErrorMessage
            }
          );
        }
        return result.locs.map(({ file: fileName, locs }) => {
          const path = relativeEditPath(root, fileName);
          return {
            fileName,
            textChanges: renameEdits(path, sources.read(path).text, locs, {
              oldName,
              newName: args.new_name,
              scope: names.length === 1 ? "top" : "member"
            })
          };
        });
      }
    );
    if (!containsSource) {
      throw new BackendError(
        "UNSUPPORTED_TARGET",
        "No selected TypeScript context contains the source file",
        {
          reason: "file_not_in_context",
          file: rel,
          tsconfigs: selected
        }
      );
    }
    const changes = mergeContextEdits(root, sources, results);
    return {
      ...changes,
      moves: [],
      deletes: [],
      warnings,
      leftover_patterns: [oldName],
      engine: { name: "tsserver", version: engine.version }
    };
  });
  assertUnchanged(root, Object.keys(plan.base_hashes), startedAtNs);
  return plan;
}

// src/verifyreferences.ts
function diagnosticKey({ code, text }) {
  return JSON.stringify([code, text]);
}
function firstNewError(before, after, createsFile) {
  const counts = /* @__PURE__ */ new Map();
  for (const diagnostic of before) {
    const key = diagnosticKey(diagnostic);
    counts.set(key, (counts.get(key) ?? 0) + 1);
  }
  const ordered = [...after].sort(
    (a, b) => a.start.line - b.start.line || a.start.offset - b.start.offset
  );
  for (const diagnostic of ordered) {
    const key = diagnosticKey(diagnostic);
    const count = counts.get(key) ?? 0;
    if (count > 0) {
      counts.set(key, count - 1);
    } else if (diagnostic.category === "error" && // tsserver cannot resolve a virtual file in a directory that does not yet exist.
    !(createsFile && (diagnostic.code === 2307 || diagnostic.code === 2792))) {
      return diagnostic;
    }
  }
}
async function verifyRemainingReferences(engine, root, context, files, contents, createsFile) {
  let session;
  try {
    const active = await TsServer.start(engine, root);
    session = active;
    const diagnostics = (file) => active.request("semanticDiagnosticsSync", {
      file,
      projectFileName: context.projectConfig,
      includeLinePosition: false
    });
    await openContext(session, context);
    const before = /* @__PURE__ */ new Map();
    for (const file of files) before.set(file, await diagnostics(file));
    await session.request("updateOpen", {
      openFiles: Array.from(contents, ([file, fileContent]) => ({
        file,
        fileContent,
        projectRootPath: root
      }))
    });
    let broken;
    for (const file of files) {
      const after = await diagnostics(file);
      const diagnostic = firstNewError(
        before.get(file) ?? [],
        after,
        createsFile
      );
      if (diagnostic) broken ??= { status: "broken", file, diagnostic };
    }
    return broken ?? { status: "verified" };
  } catch (error) {
    if (error instanceof BackendError && (error.code === "ENGINE_ERROR" || error.code === "UNSUPPORTED_ENGINE")) {
      return { status: "unverified" };
    }
    throw error;
  } finally {
    await session?.stop();
  }
}

// src/movesymbol.ts
function validateMoveSymbol(root, { from, to, symbol }) {
  for (const [field, path] of Object.entries({ from, to })) {
    const parts = path.split("/");
    if (isAbsolute6(path) || parts.some((part) => ["", ".", ".."].includes(part))) {
      invalid(field);
    }
    if (parts.includes("node_modules")) {
      throw new BackendError(
        "UNSUPPORTED_TARGET",
        "Move is outside the project",
        {
          reason: "outside_project",
          path
        }
      );
    }
    if (!/\.(?:ts|tsx|mts|cts|js|jsx)$/.test(path) || /\.d\.(?:ts|mts|cts)$/.test(path)) {
      invalid(field);
    }
  }
  if (!isIdentifier(symbol)) invalid("symbol");
  const file = join9(root, from);
  const target = join9(root, to);
  let source;
  try {
    source = lstatSync5(file, { bigint: true });
    if (!source.isFile() || !isWithin(root, realpathSync7.native(file)))
      invalid("from");
  } catch {
    invalid("from");
  }
  if (from === to) invalid("to");
  assertDestinationParents(root, to);
  try {
    const destination = lstatSync5(target, {
      bigint: true,
      throwIfNoEntry: false
    });
    if (destination) {
      const actual = realpathSync7.native(target);
      if (!destination.isFile() || !isWithin(root, actual) || basename2(actual) !== basename2(to) || source.dev === destination.dev && source.ino === destination.ino) {
        invalid("to");
      }
    }
    return { file, target, existing: destination !== void 0 };
  } catch {
    return invalid("to");
  }
}
var minimumVersion = "5.5.0";
function supportsMoveSymbol(version) {
  const [major, minor] = version.split(".").map(Number);
  return major > 5 || major === 5 && minor >= 5;
}
function compare(a, b) {
  return a.line - b.line || a.offset - b.offset;
}
function unsupportedDeclaration() {
  throw new BackendError(
    "UNSUPPORTED_TARGET",
    "TypeScript declaration cannot be moved",
    {
      reason: "unsupported_declaration"
    }
  );
}
function selectMoveRange(ranges, items, selected) {
  let range = ranges[0];
  if (!range?.parent) unsupportedDeclaration();
  while (range.parent?.parent) range = range.parent;
  const { start, end } = range.textSpan;
  const names = items.filter((item) => {
    const span = item.spans[0];
    return item !== selected && item.kind !== "alias" && span !== void 0 && compare(start, span.start) <= 0 && compare(span.end, end) <= 0;
  }).map((item) => item.text);
  if (names.length) {
    throw new BackendError(
      "UNSUPPORTED_TARGET",
      "The statement declares more than one symbol",
      {
        reason: "multiple_declarations",
        names: [selected.text, ...names]
      }
    );
  }
  return range.textSpan;
}
function withoutComments(text) {
  const tokens = /"(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*'|`(?:\\.|[^`\\])*`|\\.|\/\*[\s\S]*?\*\/|\/\/[^\r\n\u2028\u2029]*/g;
  return text.replace(tokens, (token) => token.startsWith("/") ? " " : token);
}
function rejectDefaultExport(head) {
  if (/\bdefault\b/.test(withoutComments(head))) {
    throw new BackendError(
      "UNSUPPORTED_TARGET",
      "A default export cannot be moved",
      {
        reason: "default_export"
      }
    );
  }
}
function overlaps(change, span) {
  return compare(change.start, change.end) < 0 && compare(change.start, span.end) < 0 && compare(span.start, change.end) < 0;
}
function remainingReferenceFiles(root, sources, candidates, files) {
  const remaining = /* @__PURE__ */ new Set();
  for (const { file, contextStart, contextEnd } of candidates) {
    if (remaining.has(file)) continue;
    const changes = files.filter(({ fileName }) => equivalentConfig(file, fileName)).flatMap(({ textChanges }) => textChanges);
    if (changes.length === 0) {
      remaining.add(file);
      continue;
    }
    if (!contextStart || !contextEnd) continue;
    const { text } = sources.read(relativeEditPath(root, file));
    const declaration = withoutComments(
      text.slice(toOffset(text, contextStart), toOffset(text, contextEnd))
    ).trimStart();
    if (/^(?:import|export)\b/.test(declaration) && !changes.some(
      (change) => overlaps(change, { start: contextStart, end: contextEnd })
    )) {
      remaining.add(file);
    }
  }
  return [...remaining].sort();
}
function verifyUpdatedReferences(references, files) {
  for (const ref of references) {
    const updated = files.some(
      ({ fileName, textChanges }) => equivalentConfig(ref.file, fileName) && textChanges.some((change) => overlaps(change, ref))
    );
    if (!updated) {
      throw new BackendError(
        "UNSUPPORTED_TARGET",
        "TypeScript did not update a reference to the moved symbol",
        {
          reason: "reference_not_updated",
          path: ref.path,
          line: ref.start.line
        }
      );
    }
  }
}
function moveNotApplicable(message) {
  throw new BackendError(
    "UNSUPPORTED_TARGET",
    "TypeScript cannot move the symbol",
    {
      reason: "move_not_applicable",
      message
    }
  );
}
var refactor = "Move to file";
async function moveSymbol({
  root,
  args,
  options,
  startedAtNs
}) {
  const { from, to, symbol } = args;
  const { file, target, existing } = validateMoveSymbol(root, args);
  const engine = resolveEngine(root);
  if (!supportsMoveSymbol(engine.version)) {
    throw new BackendError(
      "UNSUPPORTED_ENGINE",
      "Moving a symbol requires TypeScript 5.5 or newer",
      {
        reason: "move_symbol_version",
        version: engine.version,
        minimum: minimumVersion
      }
    );
  }
  const { configs, selected, warnings } = selectContexts(
    root,
    options.tsconfigs
  );
  await assertConfigsWithoutPlugins(engine, root, configs);
  const result = await withContextDirectory(root, async (tempDir) => {
    const contexts = [];
    for (const [index, tsconfig] of selected.entries()) {
      contexts.push(
        await prepareContext(engine, root, tsconfig, tempDir, index)
      );
    }
    const sources = new SourceFiles(root);
    const references = /* @__PURE__ */ new Map();
    const candidates = /* @__PURE__ */ new Map();
    let containsSource = false;
    const results = await runInContexts(
      engine,
      root,
      contexts,
      async (session, context) => {
        if (!await contextContains(session, context, file)) return [];
        containsSource = true;
        if (existing && !await contextContains(session, context, target)) {
          throw new BackendError(
            "UNSUPPORTED_TARGET",
            "The destination is outside the selected context",
            {
              reason: "target_not_in_context",
              tsconfig: context.tsconfig,
              path: to
            }
          );
        }
        const projectFileName = context.projectConfig;
        const tree = await session.request("navtree", {
          file,
          projectFileName
        });
        const items = tree.childItems ?? [];
        const declaration = select(items, symbol, "top", "move");
        const { nameSpan, spans } = declaration;
        if (!nameSpan || spans.length !== 1) unsupportedDeclaration();
        const source = sources.read(from).text;
        rejectDefaultExport(
          source.slice(
            toOffset(source, spans[0].start),
            toOffset(source, nameSpan.start)
          )
        );
        if (existing) {
          const destination = await session.request("navtree", {
            file: target,
            projectFileName
          });
          const existingSymbol = destination.childItems?.find(
            (item) => item.text === symbol
          );
          if (existingSymbol) {
            throw new BackendError(
              "DESTINATION_EXISTS",
              "The destination already declares the name",
              {
                path: to,
                existing: describe(existingSymbol)
              }
            );
          }
        }
        const ranges = await session.request("selectionRange", {
          file,
          projectFileName,
          locations: [nameSpan.start]
        });
        const { start, end } = selectMoveRange(ranges, items, declaration);
        const range = {
          file,
          projectFileName,
          startLine: start.line,
          startOffset: start.offset,
          endLine: end.line,
          endOffset: end.offset
        };
        const refactors = await session.request("getApplicableRefactors", {
          ...range,
          triggerReason: "invoked",
          includeInteractiveActions: true
        });
        if (!refactors.some(
          (candidate) => candidate.name === refactor && candidate.actions.some(
            (action) => action.name === refactor && action.notApplicableReason === void 0
          )
        )) {
          moveNotApplicable();
        }
        const { refs } = await session.request("references", {
          file,
          projectFileName,
          ...nameSpan.start
        });
        if (!Array.isArray(refs)) {
          throw new BackendError(
            "ENGINE_ERROR",
            "Invalid tsserver references",
            { reason: "protocol" }
          );
        }
        const contextCandidates = refs.filter(
          (ref) => !equivalentConfig(file, ref.file) && !equivalentConfig(target, ref.file)
        );
        candidates.set(context.tsconfig, contextCandidates);
        const contextReferences = [];
        for (const ref of contextCandidates) {
          if (ref.isDefinition !== false || !ref.contextStart || !ref.contextEnd)
            continue;
          const path = relativeEditPath(root, ref.file);
          const { text } = sources.read(path);
          const declaration2 = withoutComments(
            text.slice(
              toOffset(text, ref.contextStart),
              toOffset(text, ref.contextEnd)
            )
          ).trimStart();
          if (/^export\b/.test(declaration2) && /\bfrom\s*["']/.test(declaration2) && text.slice(toOffset(text, ref.start), toOffset(text, ref.end)) === symbol) {
            contextReferences.push({
              path,
              file: ref.file,
              start: ref.start,
              end: ref.end
            });
          }
        }
        references.set(context.tsconfig, contextReferences);
        const response = await session.request("getEditsForRefactor", {
          ...range,
          refactor,
          action: refactor,
          interactiveRefactorArguments: { targetFile: target }
        });
        if (response.notApplicableReason !== void 0)
          moveNotApplicable(response.notApplicableReason);
        for (const edit of response.edits) {
          if ("isNewFile" in edit && edit.isNewFile === true && (existing || !equivalentConfig(target, edit.fileName))) {
            throw new BackendError(
              "ENGINE_ERROR",
              "tsserver proposed an unexpected new file",
              {
                reason: "unexpected_new_file",
                path: relative8(root, edit.fileName)
              }
            );
          }
        }
        return response.edits;
      },
      inferFormatOptions(root, from, to, existing, sources)
    );
    if (!containsSource) {
      throw new BackendError(
        "UNSUPPORTED_TARGET",
        "No selected TypeScript context contains the source file",
        {
          reason: "file_not_in_context",
          file: from,
          tsconfigs: selected
        }
      );
    }
    const changes = mergeContextEdits(
      root,
      sources,
      results,
      existing ? [] : [to]
    );
    for (const { tsconfig, files } of results) {
      verifyUpdatedReferences(references.get(tsconfig) ?? [], files);
    }
    if (changes.conflicts.length === 0) {
      const created = changes.creates.find(({ path }) => path === to);
      if (created) created.content = normalizeCreatedFile(created.content);
      const sourceIndex = changes.edits.findIndex(({ path }) => path === from);
      if (sourceIndex !== -1) {
        const sourceEdit = changes.edits[sourceIndex];
        const { text, bom } = sources.read(from);
        const normalized = normalizeSourceEnding(
          text,
          sourceEdit.new_content.slice(bom.length)
        );
        if (normalized === text) changes.edits.splice(sourceIndex, 1);
        else sourceEdit.new_content = bom + normalized;
      }
    }
    if (changes.conflicts.length === 0 && (!changes.edits.some(({ path }) => path === from) || !(existing ? changes.edits : changes.creates).some(
      ({ path }) => path === to
    ))) {
      throw new BackendError(
        "ENGINE_ERROR",
        "tsserver did not edit both sides of the move",
        {
          reason: "incomplete_move"
        }
      );
    }
    let barrelError2;
    const unverifiedPaths = /* @__PURE__ */ new Set();
    if (changes.conflicts.length === 0) {
      const contents = new Map(
        changes.edits.map(({ path, new_content }) => [
          join9(root, path),
          new_content
        ])
      );
      for (const { path, content } of changes.creates)
        contents.set(join9(root, path), content);
      for (const [index, { tsconfig, files }] of results.entries()) {
        const remaining = remainingReferenceFiles(
          root,
          sources,
          candidates.get(tsconfig) ?? [],
          files
        );
        if (remaining.length === 0) continue;
        const verification = await verifyRemainingReferences(
          engine,
          root,
          contexts[index],
          remaining,
          contents,
          changes.creates.length > 0
        );
        if (verification.status === "broken") {
          const { file: file2, diagnostic } = verification;
          barrelError2 = new BackendError(
            "MOVE_BREAKS_BARREL",
            "The move introduces a TypeScript error in a remaining reference",
            {
              path: relativeEditPath(root, file2),
              line: diagnostic.start.line,
              code: diagnostic.code,
              message: diagnostic.text,
              tsconfig
            }
          );
          break;
        }
        if (verification.status === "unverified") {
          for (const file2 of remaining)
            unverifiedPaths.add(relativeEditPath(root, file2));
        }
      }
    }
    return {
      plan: {
        ...changes,
        moves: [],
        deletes: [],
        warnings: [
          ...warnings,
          ...existing ? [] : contexts.flatMap((context) => context.warnings),
          ...Array.from(unverifiedPaths, (path) => ({
            code: "BARREL_NOT_VERIFIED",
            message: `TypeScript could not verify remaining references in ${path}`,
            path
          }))
        ],
        leftover_patterns: [],
        engine: { name: "tsserver", version: engine.version }
      },
      barrelError: barrelError2
    };
  });
  const { plan, barrelError } = result;
  assertUnchanged(root, Object.keys(plan.base_hashes), startedAtNs);
  if (barrelError) throw barrelError;
  return plan;
}

// src/request.ts
import { realpathSync as realpathSync8, statSync as statSync5 } from "node:fs";
import { isAbsolute as isAbsolute7 } from "node:path";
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
  if (typeof root !== "string" || !isAbsolute7(root)) invalid("root");
  try {
    if (realpathSync8(root) === root && statSync5(root).isDirectory())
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
  initializeDeadline();
  let response;
  let exitCode = 0;
  try {
    let input;
    try {
      input = readFileSync4(0);
    } catch {
      return invalid("stdin");
    }
    const request = parseRequest(input);
    if (request.operation === "doctor") {
      response = { protocol, ok: true, checks: await doctor(request) };
    } else if (request.operation === "rename-symbol") {
      response = { protocol, ok: true, plan: await rename(request) };
    } else if (request.operation === "move-file") {
      response = { protocol, ok: true, plan: await moveFile(request) };
    } else {
      response = { protocol, ok: true, plan: await moveSymbol(request) };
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
  await new Promise((resolve5, reject) => {
    process.stdout.write(`${JSON.stringify(response)}
`, (error) => {
      if (error) reject(error);
      else resolve5();
    });
  });
  process.exitCode = exitCode;
}
await main();

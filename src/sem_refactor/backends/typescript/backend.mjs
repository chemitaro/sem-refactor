// Generated file. Rebuild with pnpm run build in backends/typescript.

// src/main.ts
import { readFileSync as readFileSync3 } from "node:fs";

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
function defaultConfigFor(root, file, explicit) {
  let directory = dirname(resolve2(root, file));
  while (isWithin(root, directory)) {
    for (const name of ["tsconfig.json", "jsconfig.json"]) {
      const path = join2(directory, name);
      if (!statSync2(path, { throwIfNoEntry: false })?.isFile()) continue;
      const tsconfig = relative2(root, path);
      if (explicit && !explicit.some((value) => resolve2(root, value) === path)) {
        throw new BackendError(
          "UNSUPPORTED_TARGET",
          "The standard configuration must be selected",
          {
            reason: "tsconfig_context_not_supported",
            tsconfigs: explicit
          }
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
      reason: "no_tsconfig"
    }
  );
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

// src/rename.ts
import { lstatSync as lstatSync3, realpathSync as realpathSync4 } from "node:fs";
import { isAbsolute as isAbsolute3, join as join4, relative as relative5, sep as sep4 } from "node:path";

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
    this.exited = new Promise((resolve3) => {
      child.once("exit", () => {
        this.fail(this.exitError());
        resolve3();
      });
      child.once("close", () => {
        this.fail(this.exitError());
        resolve3();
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
  static async start(engine, root, requestTimeoutMs = 1e5) {
    const server = new _TsServer(engine, root, requestTimeoutMs);
    try {
      await server.request("configure", {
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
      if (command === "configure" || command === "openExternalProject") {
        entry.resolve(void 0);
      } else if (typeof body !== "object" || body === null || command === "getEditsForFileRename" && !Array.isArray(body)) {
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
    return new Promise((resolve3, reject) => {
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
      }, this.requestTimeoutMs);
      this.pending.set(seq, { command, resolve: resolve3, reject, timer });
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
      new Promise((resolve3) => {
        timer = setTimeout(resolve3, 2e3);
      })
    ]);
    clearTimeout(timer);
    if (this.child.exitCode === null && this.child.signalCode === null)
      this.child.kill("SIGKILL");
    await this.exited;
  }
};

// src/rename.ts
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
function select(items, name, scope) {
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
      "TypeScript aliases are not rename targets",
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
  if (isAbsolute3(file) || file.split(sep4).includes("..")) invalid("file");
  const path = join4(root, file);
  try {
    if (lstatSync3(path).isFile() && isWithin(root, realpathSync4(path)))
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
function editsFromRename(root, sources, locations, names) {
  const edits = /* @__PURE__ */ new Map();
  for (const group of locations) {
    const path = relativeEditPath(root, group.file);
    const file = edits.get(path) ?? [];
    const source = sources.read(path);
    for (const edit of renameEdits(path, source.text, group.locs, names)) {
      file.push(edit);
    }
    edits.set(path, file);
  }
  return edits;
}
async function rename({
  root,
  args,
  options,
  startedAtNs
}) {
  const file = requestedFile(root, args.file);
  const rel = relative5(root, file);
  const names = args.symbol.split(".");
  if (names.length > 2 || names.some((name) => name === "")) invalid("symbol");
  const oldName = names[names.length - 1];
  if (!isIdentifier(args.new_name) || args.new_name === oldName)
    invalid("new_name");
  if (rel.split(sep4).includes("node_modules")) {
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
  const configs = discoverConfigs(root, options.tsconfigs);
  const selected = defaultConfigFor(root, rel, options.tsconfigs);
  await assertConfigsWithoutPlugins(
    engine,
    root,
    configs.includes(selected) ? configs : [selected, ...configs]
  );
  const sources = new SourceFiles(root);
  const source = sources.read(rel);
  const session = await TsServer.start(engine, root);
  let changes;
  try {
    session.open({ file, fileContent: source.text, projectRootPath: root });
    const project = await session.request("projectInfo", {
      file,
      needFileNameList: false
    });
    const expected = join4(root, selected);
    if (!equivalentConfig(expected, project.configFileName)) {
      throw new BackendError(
        "ENGINE_ERROR",
        "tsserver selected an unexpected project",
        {
          reason: "unexpected_project",
          expected,
          actual: project.configFileName
        }
      );
    }
    const tree = await session.request("navtree", { file });
    const position = renameLocation(tree, names, args.new_name);
    const result = await session.request("rename", {
      file,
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
    changes = sources.buildEdits(
      editsFromRename(root, sources, result.locs, {
        oldName,
        newName: args.new_name,
        scope: names.length === 1 ? "top" : "member"
      })
    );
  } finally {
    await session.stop();
  }
  const plan = {
    ...changes,
    moves: [],
    creates: [],
    deletes: [],
    conflicts: [],
    warnings: configs.filter((path) => path !== selected).sort().map((path) => ({
      code: "TSCONFIG_NOT_SEARCHED",
      message: `References from ${path} were not searched`,
      path
    })),
    leftover_patterns: [oldName],
    engine: { name: "tsserver", version: engine.version }
  };
  assertUnchanged(root, Object.keys(plan.base_hashes), startedAtNs);
  return plan;
}

// src/request.ts
import { realpathSync as realpathSync5, statSync as statSync3 } from "node:fs";
import { isAbsolute as isAbsolute4 } from "node:path";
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
  if (typeof root !== "string" || !isAbsolute4(root)) invalid("root");
  try {
    if (realpathSync5(root) === root && statSync3(root).isDirectory())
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
      input = readFileSync3(0);
    } catch {
      return invalid("stdin");
    }
    const request = parseRequest(input);
    if (request.operation === "doctor") {
      response = { protocol, ok: true, checks: await doctor(request) };
    } else if (request.operation === "rename-symbol") {
      response = { protocol, ok: true, plan: await rename(request) };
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

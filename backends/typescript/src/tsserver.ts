import { type ChildProcessWithoutNullStreams, spawn } from "node:child_process";
import type { server } from "typescript";
import { requestTimeout } from "./deadline.js";
import { type Engine, engineEnvironment } from "./engine.js";
import { BackendError } from "./errors.js";

function protocolError(message: string): BackendError {
  return new BackendError("ENGINE_ERROR", message, { reason: "protocol" });
}

export class FrameReader {
  private header: Buffer = Buffer.alloc(0);
  private chunks: Buffer[] = [];
  private remaining = 0;

  push(chunk: Buffer): unknown[] {
    const frames: unknown[] = [];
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
            JSON.parse(new TextDecoder("utf-8", { fatal: true }).decode(body)),
          );
        } catch {
          throw protocolError("Invalid tsserver frame body");
        }
      }
    }
    return frames;
  }
}

type Args = {
  configure: server.protocol.ConfigureRequest["arguments"];
  open: server.protocol.OpenRequest["arguments"];
  projectInfo: server.protocol.ProjectInfoRequest["arguments"];
  openExternalProject: server.protocol.OpenExternalProjectRequest["arguments"];
  getEditsForFileRename: server.protocol.GetEditsForFileRenameRequest["arguments"];
  navtree: server.protocol.NavTreeRequest["arguments"];
  rename: server.protocol.RenameRequest["arguments"];
  selectionRange: server.protocol.SelectionRangeRequestArgs;
  getApplicableRefactors: server.protocol.GetApplicableRefactorsRequestArgs;
  getEditsForRefactor: server.protocol.GetEditsForRefactorRequestArgs;
  references: server.protocol.FileLocationRequestArgs;
  updateOpen: server.protocol.UpdateOpenRequestArgs;
  semanticDiagnosticsSync: server.protocol.SemanticDiagnosticsSyncRequestArgs;
  synchronizeProjectList: { knownProjects: [] };
  exit: undefined;
};

// synchronizeProjectList is implemented by tsserver without exported protocol types.
export type ProjectList = readonly {
  info: { projectName: string; isInferred: boolean };
}[];

function isProjectList(body: unknown): body is ProjectList {
  return (
    Array.isArray(body) &&
    body.every((entry: unknown) => {
      if (typeof entry !== "object" || entry === null || !("info" in entry))
        return false;
      const { info } = entry;
      return (
        typeof info === "object" &&
        info !== null &&
        "projectName" in info &&
        typeof info.projectName === "string" &&
        "isInferred" in info &&
        typeof info.isInferred === "boolean"
      );
    })
  );
}

export type SemanticDiagnostic = server.protocol.Diagnostic & { code: number };

function isLocation(value: unknown): value is server.protocol.Location {
  return (
    typeof value === "object" &&
    value !== null &&
    "line" in value &&
    typeof value.line === "number" &&
    Number.isInteger(value.line) &&
    value.line > 0 &&
    "offset" in value &&
    typeof value.offset === "number" &&
    Number.isInteger(value.offset) &&
    value.offset > 0
  );
}

function isSemanticDiagnostics(body: unknown): body is SemanticDiagnostic[] {
  return (
    Array.isArray(body) &&
    body.every((entry: unknown) => {
      return (
        typeof entry === "object" &&
        entry !== null &&
        "start" in entry &&
        isLocation(entry.start) &&
        "end" in entry &&
        isLocation(entry.end) &&
        "code" in entry &&
        Number.isInteger(entry.code) &&
        "text" in entry &&
        typeof entry.text === "string" &&
        "category" in entry &&
        (entry.category === "error" ||
          entry.category === "warning" ||
          entry.category === "suggestion" ||
          entry.category === "message")
      );
    })
  );
}

type ResponseBodies = {
  configure: undefined;
  openExternalProject: undefined;
  getEditsForFileRename: server.protocol.GetEditsForFileRenameResponse["body"];
  projectInfo: NonNullable<server.protocol.ProjectInfoResponse["body"]>;
  navtree: NonNullable<server.protocol.NavTreeResponse["body"]>;
  rename: NonNullable<server.protocol.RenameResponse["body"]>;
  selectionRange: server.protocol.SelectionRange[];
  getApplicableRefactors: NonNullable<
    server.protocol.GetApplicableRefactorsResponse["body"]
  >;
  getEditsForRefactor: server.protocol.RefactorEditInfo;
  references: server.protocol.ReferencesResponseBody;
  updateOpen: undefined;
  semanticDiagnosticsSync: SemanticDiagnostic[];
  synchronizeProjectList: ProjectList;
};

type Pending = {
  command: keyof ResponseBodies;
  resolve: (body: unknown) => void;
  reject: (error: BackendError) => void;
  timer: ReturnType<typeof setTimeout>;
};

export class TsServer {
  private readonly child: ChildProcessWithoutNullStreams;
  private readonly exited: Promise<void>;
  private readonly pending = new Map<number, Pending>();
  private readonly frames = new FrameReader();
  private sequence = 0;
  private stderr = "";
  private failure: BackendError | undefined;
  private stopping: Promise<void> | undefined;

  private constructor(
    engine: Engine,
    root: string,
    private readonly requestTimeoutMs: number | undefined,
  ) {
    const child = spawn(
      process.execPath,
      [
        engine.tsserverPath,
        "--disableAutomaticTypingAcquisition",
        "--suppressDiagnosticEvents",
        "--noGetErrOnBackgroundUpdate",
        "--locale",
        "en",
      ],
      { cwd: root, env: engineEnvironment(), stdio: ["pipe", "pipe", "pipe"] },
    );
    this.child = child;
    this.exited = new Promise((resolve) => {
      child.once("exit", () => {
        this.fail(this.exitError());
        resolve();
      });
      child.once("close", () => {
        this.fail(this.exitError());
        resolve();
      });
    });
    child.on("error", () => this.fail(this.exitError()));
    child.stdin.on("error", () => this.fail(this.exitError()));
    child.stdout.on("end", () => this.fail(this.exitError()));
    child.stdout.on("error", () => this.fail(this.exitError()));
    child.stdout.on("data", (data: Buffer) => {
      if (this.failure) return;
      try {
        for (const frame of this.frames.push(data)) this.accept(frame);
      } catch (error) {
        this.fail(
          error instanceof BackendError ? error : protocolError(String(error)),
        );
      }
    });
    child.stderr.setEncoding("utf8").on("data", (data: string) => {
      this.stderr = (this.stderr + data).slice(-4000);
    });
  }

  static async start(
    engine: Engine,
    root: string,
    requestTimeoutMs?: number,
    formatOptions?: server.protocol.FormatCodeSettings,
  ): Promise<TsServer> {
    const server = new TsServer(engine, root, requestTimeoutMs);
    try {
      await server.request("configure", {
        ...(formatOptions === undefined ? {} : { formatOptions }),
        preferences: {
          providePrefixAndSuffixTextForRename: true,
          allowTextChangesInNewFiles: true,
        },
      });
      return server;
    } catch (error) {
      await server.stop();
      throw error;
    }
  }

  private exitError(): BackendError {
    return new BackendError("ENGINE_ERROR", "tsserver exited", {
      reason: "exited",
      exit_code: this.child.exitCode,
      signal: this.child.signalCode,
      stderr_tail: this.stderr,
    });
  }

  private fail(error: BackendError): void {
    this.failure ??= error;
    for (const entry of this.pending.values()) {
      clearTimeout(entry.timer);
      entry.reject(this.failure);
    }
    this.pending.clear();
  }

  private accept(frame: unknown): void {
    if (typeof frame !== "object" || frame === null || !("type" in frame)) {
      throw protocolError("Invalid tsserver message");
    }
    if (frame.type === "event") return;
    if (
      frame.type !== "response" ||
      !("request_seq" in frame) ||
      typeof frame.request_seq !== "number" ||
      !("success" in frame) ||
      typeof frame.success !== "boolean"
    ) {
      throw protocolError("Invalid tsserver response");
    }
    const seq = frame.request_seq;
    const entry = this.pending.get(seq);
    if (!entry) return;
    this.pending.delete(seq);
    clearTimeout(entry.timer);
    const { command } = entry;
    if (frame.success) {
      const body = "body" in frame ? frame.body : undefined;
      if (
        command === "configure" ||
        command === "openExternalProject" ||
        command === "updateOpen"
      ) {
        entry.resolve(undefined);
      } else if (command === "synchronizeProjectList" && !isProjectList(body)) {
        entry.reject(protocolError("Invalid tsserver project list"));
      } else if (
        command === "semanticDiagnosticsSync" &&
        !isSemanticDiagnostics(body)
      ) {
        entry.reject(protocolError("Invalid tsserver semantic diagnostics"));
      } else if (
        typeof body !== "object" ||
        body === null ||
        ((command === "getEditsForFileRename" ||
          command === "selectionRange" ||
          command === "getApplicableRefactors") &&
          !Array.isArray(body))
      ) {
        entry.reject(
          protocolError(`Missing tsserver response body for ${command}`),
        );
      } else {
        entry.resolve(body);
      }
    } else {
      const message =
        "message" in frame && typeof frame.message === "string"
          ? frame.message
          : "";
      const unsupported = message.startsWith("Unrecognized JSON command");
      entry.reject(
        unsupported
          ? new BackendError(
              "UNSUPPORTED_ENGINE",
              "tsserver does not recognize the command",
              {
                reason: "unsupported_command",
                command,
              },
            )
          : new BackendError("ENGINE_ERROR", "tsserver rejected the command", {
              command,
              message,
            }),
      );
    }
  }

  private write<K extends keyof Args>(
    seq: number,
    command: K,
    args: Args[K],
  ): void {
    this.child.stdin.write(
      `${JSON.stringify({ seq, type: "request", command, arguments: args })}\n`,
    );
  }

  open(args: Args["open"]): void {
    if (this.failure) throw this.failure;
    this.write(++this.sequence, "open", args);
  }

  request<K extends keyof ResponseBodies>(
    command: K,
    args: Args[K],
  ): Promise<ResponseBodies[K]> {
    return new Promise<unknown>((resolve, reject) => {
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
            command,
          }),
        );
      }, this.requestTimeoutMs ?? requestTimeout());
      this.pending.set(seq, { command, resolve, reject, timer });
      this.write(seq, command, args);
    }) as Promise<ResponseBodies[K]>;
  }

  stop(): Promise<void> {
    this.stopping ??= this.stopChild();
    return this.stopping;
  }

  private async stopChild(): Promise<void> {
    if (
      this.child.exitCode !== null ||
      this.child.signalCode !== null ||
      this.child.pid === undefined
    ) {
      await this.exited;
      return;
    }
    if (this.child.stdin.writable)
      this.write(++this.sequence, "exit", undefined);
    let timer: ReturnType<typeof setTimeout> | undefined;
    await Promise.race([
      this.exited,
      new Promise<void>((resolve) => {
        timer = setTimeout(resolve, 2000);
      }),
    ]);
    clearTimeout(timer);
    if (this.child.exitCode === null && this.child.signalCode === null)
      this.child.kill("SIGKILL");
    await this.exited;
  }
}

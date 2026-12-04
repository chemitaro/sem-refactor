import { mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import type { server } from "typescript";
import { afterEach, beforeEach, expect, test, vi } from "vitest";
import { initializeDeadline } from "../src/deadline.js";
import { FrameReader, TsServer } from "../src/tsserver.js";

function frame(message: object): Buffer {
  const contents = Buffer.from(`${JSON.stringify(message)}\n`);
  return Buffer.concat([
    Buffer.from(`Content-Length: ${contents.length}\r\n\r\n`),
    contents,
  ]);
}

test("reads split headers, UTF-8 bytes and adjacent frames", () => {
  const message = { type: "event", value: "日本語と🙂" };
  const next = { type: "response", request_seq: 1, success: true };
  const bytes = Buffer.concat([frame(message), frame(next)]);
  const split = new FrameReader();
  const decoded: unknown[] = [];
  for (const byte of bytes) decoded.push(...split.push(Buffer.of(byte)));
  expect(decoded).toEqual([message, next]);
  expect(new FrameReader().push(bytes)).toEqual([message, next]);
});

test.each([
  "Content-Length: no",
  "Content-Length: -1",
  "Wrong-Length: 1",
])("rejects an invalid frame header %s", (header) =>
  expect(() =>
    new FrameReader().push(Buffer.from(`${header}\r\n\r\n{}`)),
  ).toThrow(
    expect.objectContaining({
      code: "ENGINE_ERROR",
      details: { reason: "protocol" },
    }),
  ));

let root: string;
beforeEach(() => {
  root = mkdtempSync(join(tmpdir(), "sem-server-"));
});
afterEach(() => rmSync(root, { recursive: true, force: true }));

function fakeServer(
  onRequest: string,
  timeout?: number,
  formatOptions?: server.protocol.FormatCodeSettings,
): Promise<TsServer> {
  const tsserverPath = join(root, "server.cjs");
  writeFileSync(
    tsserverPath,
    String.raw`
    const readline = require("node:readline");
    const emit = (frame) => {
      const body = JSON.stringify(frame) + "\n";
      process.stdout.write("Content-Length: " + Buffer.byteLength(body) + "\r\n\r\n" + body);
    };
    const respond = (req, fields) => emit({
      type: "response", request_seq: req.seq, success: true, ...fields,
    });
    const pending = [];
    let configureArgs;
    readline.createInterface({ input: process.stdin }).on("line", (line) => {
      const req = JSON.parse(line);
      if (req.command === "exit") process.exit(0);
      else if (req.command === "configure") {
        configureArgs = req.arguments;
        respond(req);
      }
      else { ${onRequest} }
    });
  `,
  );
  return TsServer.start(
    { tsserverPath, packageDir: root, version: "6.0.3" },
    root,
    timeout,
    formatOptions,
  );
}

test.each([
  undefined,
  { indentSize: 2, tabSize: 2, convertTabsToSpaces: true },
])("sends the expected configure arguments for %j", async (formatOptions) => {
  const child = await fakeServer(
    "respond(req, { body: { configFileName: JSON.stringify(configureArgs) } });",
    undefined,
    formatOptions,
  );
  try {
    const reply = await child.request("projectInfo", {
      file: join(root, "tsconfig.json"),
      needFileNameList: false,
    });
    expect(JSON.parse(reply.configFileName)).toEqual({
      preferences: {
        providePrefixAndSuffixTextForRename: true,
        allowTextChangesInNewFiles: true,
      },
      ...(formatOptions === undefined ? {} : { formatOptions }),
    });
  } finally {
    await child.stop();
  }
});

test("resolves interleaved responses by sequence and ignores events", async () => {
  const child = await fakeServer(`
    pending.push(req);
    if (pending.length === 2) {
      emit({ type: "event", request_seq: pending[0].seq, body: { configFileName: "ignored" } });
      for (const request of pending.reverse()) {
        respond(request, { body: { configFileName: request.arguments.file } });
      }
    }
  `);
  try {
    await expect(
      Promise.all([
        child.request("projectInfo", {
          file: "first",
          needFileNameList: false,
        }),
        child.request("projectInfo", {
          file: "second",
          needFileNameList: false,
        }),
      ]),
    ).resolves.toEqual([
      { configFileName: "first" },
      { configFileName: "second" },
    ]);
  } finally {
    await child.stop();
    await child.stop();
  }
});

test.each([
  "{ body: true }",
  "{}",
])("accepts an openExternalProject acknowledgement %s", async (fields) => {
  const child = await fakeServer(`respond(req, ${fields});`);
  try {
    await expect(
      child.request("openExternalProject", {
        projectFileName: join(root, "external"),
        rootFiles: [{ fileName: join(root, "tsconfig.json") }],
        options: {},
      }),
    ).resolves.toBeUndefined();
  } finally {
    await child.stop();
  }
});

test.each([
  {},
  [{}],
  [{ info: { projectName: 12, isInferred: false } }],
  [{ info: { projectName: "tsconfig.json", isInferred: "false" } }],
])("fails closed on an invalid project list %j", async (body) => {
  const child = await fakeServer(
    `respond(req, { body: ${JSON.stringify(body)} });`,
  );
  try {
    await expect(
      child.request("synchronizeProjectList", { knownProjects: [] }),
    ).rejects.toMatchObject({
      code: "ENGINE_ERROR",
      details: { reason: "protocol" },
    });
  } finally {
    await child.stop();
  }
});

test.each([
  [
    "Unrecognized JSON command: navtree",
    "UNSUPPORTED_ENGINE",
    "unsupported_command",
  ],
  ["Unexpected diagnostic", "ENGINE_ERROR", undefined],
])("reports a rejected command (%s)", async (message, code, reason) => {
  const child = await fakeServer(
    `respond(req, { success: false, message: ${JSON.stringify(message)} });`,
  );
  try {
    await expect(
      child.request("navtree", { file: "source" }),
    ).rejects.toMatchObject({
      code,
      details: { command: "navtree", ...(reason ? { reason } : { message }) },
    });
  } finally {
    await child.stop();
  }
});

test("rejects all waiting requests if tsserver exits", async () => {
  const child = await fakeServer(`
    pending.push(req);
    if (pending.length === 2) process.exit(4);
  `);
  try {
    const results = await Promise.allSettled([
      child.request("navtree", { file: "first" }),
      child.request("navtree", { file: "second" }),
    ]);
    expect(results).toMatchObject(
      Array.from({ length: 2 }, () => ({
        status: "rejected",
        reason: {
          code: "ENGINE_ERROR",
          details: { reason: "exited" },
        },
      })),
    );
  } finally {
    await child.stop();
  }
});

test("reports a missing response after the configured deadline", async () => {
  const child = await fakeServer("", 1000);
  try {
    await expect(
      child.request("navtree", { file: "source" }),
    ).rejects.toMatchObject({
      code: "ENGINE_ERROR",
      details: { reason: "no_response", command: "navtree" },
    });
  } finally {
    await child.stop();
  }
});

test("uses the remaining backend time when sending a request", async () => {
  const child = await fakeServer("");
  vi.useFakeTimers({ toFake: ["setTimeout", "clearTimeout", "performance"] });
  try {
    initializeDeadline("1500");
    await vi.advanceTimersByTimeAsync(1000);
    const request = child.request("navtree", { file: "source" });
    let reported = false;
    const response = expect(
      request.catch((error: unknown) => {
        reported = true;
        throw error;
      }),
    ).rejects.toMatchObject({
      details: { reason: "no_response", command: "navtree" },
    });
    await vi.advanceTimersByTimeAsync(1499);
    expect(reported).toBe(false);
    await vi.advanceTimersByTimeAsync(1);
    await response;
  } finally {
    initializeDeadline("");
    vi.useRealTimers();
    await child.stop();
  }
});

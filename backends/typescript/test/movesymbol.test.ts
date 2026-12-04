import { mkdtempSync, realpathSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import type { server } from "typescript";
import { expect, test } from "vitest";
import {
  rejectDefaultExport,
  selectMoveRange,
  supportsMoveSymbol,
  validateMoveSymbol,
} from "../src/movesymbol.js";

test.each([
  ["5.4.5", false],
  ["5.5.0", true],
  ["5.5.4", true],
  ["6.0.3", true],
])("requires TypeScript 5.5 or later (%s)", (version, expected) => {
  expect(supportsMoveSymbol(version)).toBe(expected);
});

test("checks paths and identifies a new versus existing destination", () => {
  const root = realpathSync(mkdtempSync(join(tmpdir(), "sem-move-symbol-")));
  try {
    const args = { from: "source.ts", to: "target.ts", symbol: "area" };
    writeFileSync(join(root, args.from), "export const area = 1;\n");
    expect(validateMoveSymbol(root, args).existing).toBe(false);
    writeFileSync(join(root, args.to), "export const value = 1;\n");
    expect(validateMoveSymbol(root, args).existing).toBe(true);
    expect(() =>
      validateMoveSymbol(root, { ...args, to: "target.ts/path.ts" }),
    ).toThrow(
      expect.objectContaining({
        code: "DESTINATION_EXISTS",
        details: { path: "target.ts/path.ts" },
      }),
    );
    expect(() =>
      validateMoveSymbol(root, { ...args, from: "../source.ts" }),
    ).toThrow(
      expect.objectContaining({
        code: "INVALID_REQUEST",
        details: { field: "from" },
      }),
    );
  } finally {
    rmSync(root, { recursive: true, force: true });
  }
});

const file = { start: { line: 1, offset: 1 }, end: { line: 7, offset: 1 } };
const docAndDeclaration = {
  start: { line: 2, offset: 1 },
  end: { line: 5, offset: 2 },
};
const declaration = {
  start: { line: 3, offset: 1 },
  end: { line: 5, offset: 2 },
};
const name = { start: { line: 3, offset: 17 }, end: { line: 3, offset: 21 } };
const area: server.protocol.NavigationTree = {
  text: "area",
  kind: "function" as server.protocol.NavigationTree["kind"],
  kindModifiers: "export",
  spans: [declaration],
  nameSpan: name,
};

test("selects the range immediately inside the file, including JSDoc", () => {
  const ranges = [
    {
      textSpan: name,
      parent: {
        textSpan: declaration,
        parent: { textSpan: docAndDeclaration, parent: { textSpan: file } },
      },
    },
  ];
  expect(selectMoveRange(ranges, [area], area)).toEqual(docAndDeclaration);
});

test("rejects a selection without a declaration inside the file range", () => {
  expect(() => selectMoveRange([{ textSpan: file }], [area], area)).toThrow(
    expect.objectContaining({
      code: "UNSUPPORTED_TARGET",
      details: { reason: "unsupported_declaration" },
    }),
  );
});

test("distinguishes comments from a default modifier", () => {
  expect(() =>
    rejectDefaultExport("export /* default */\n// default\nfunction "),
  ).not.toThrow();
  expect(() =>
    rejectDefaultExport('@mark("//") export /* note */ default class '),
  ).toThrow(
    expect.objectContaining({
      code: "UNSUPPORTED_TARGET",
      details: { reason: "default_export" },
    }),
  );
});

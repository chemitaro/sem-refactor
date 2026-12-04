import { mkdtempSync, realpathSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { expect, test } from "vitest";
import { applyEdits, SourceFiles, toOffset } from "../src/changes.js";

const text = "a\r\nb\rc\u2028🙂x\u2029z";
test.each([
  [1, 2, 1],
  [2, 1, 3],
  [3, 1, 5],
  [4, 3, 9],
  [5, 1, 11],
])("converts line %i column %i to UTF-16 offset %i", (line, offset, expected) => {
  expect(toOffset(text, { line, offset })).toBe(expected);
});

test.each([
  [0, 1],
  [1, 3],
  [6, 1],
  [2, 0],
])("rejects out-of-range location %i:%i", (line, offset) => {
  expect(() => toOffset(text, { line, offset })).toThrow(
    expect.objectContaining({
      code: "ENGINE_ERROR",
      details: { reason: "bad_location", line, offset },
    }),
  );
});

function edit(start: number, end: number, newText: string) {
  return {
    start: { line: 1, offset: start },
    end: { line: 1, offset: end },
    newText,
  };
}

test("applies unordered adjacent edits and deduplicates identical edits", () => {
  const first = edit(1, 3, "left");
  expect(applyEdits("abcd", [edit(3, 5, "right"), first, first])).toBe(
    "leftright",
  );
});

test("rejects crossing edits", () => {
  expect(() => applyEdits("abcd", [edit(1, 4, "a"), edit(3, 5, "b")])).toThrow(
    expect.objectContaining({
      code: "ENGINE_ERROR",
      details: { reason: "overlapping_edits" },
    }),
  );
});

test("uses BOM-free coordinates and restores the BOM on edited content", () => {
  const root = realpathSync(mkdtempSync(join(tmpdir(), "sem-source-")));
  try {
    writeFileSync(join(root, "a.ts"), "\uFEFFbefore");
    const sources = new SourceFiles(root);
    const plan = sources.buildEdits(new Map([["a.ts", [edit(1, 7, "after")]]]));
    expect(plan.edits).toEqual([{ path: "a.ts", new_content: "\uFEFFafter" }]);
    expect(plan.base_hashes["a.ts"]).toMatch(/^sha256:[0-9a-f]{64}$/);
  } finally {
    rmSync(root, { recursive: true, force: true });
  }
});

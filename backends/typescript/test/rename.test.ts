import type { server } from "typescript";
import { expect, test } from "vitest";
import { isIdentifier, renameLocation } from "../src/rename.js";

type Tree = server.protocol.NavigationTree;

function item(
  text: string,
  kind: Tree["kind"] | string,
  line: number,
  childItems?: Tree[],
): Tree {
  const span = { start: { line, offset: 1 }, end: { line, offset: 5 } };
  return {
    text,
    kind: kind as Tree["kind"],
    kindModifiers: "",
    spans: [span],
    nameSpan: span,
    childItems,
  };
}

test.each([
  ["名前", true],
  ["$value", true],
  ["a\u200C", true],
  ["await", false],
  ["class", false],
  ["a-b", false],
  ["1abc", false],
  [" ", false],
])("classifies identifier %s", (identifier, accepted) => {
  expect(isIdentifier(identifier)).toBe(accepted);
});

test("selects the getter and setter as one member and scopes conflicts to the owner", () => {
  const tree = item("root", "module", 1, [
    item("First", "class", 1, [
      item("old", "getter", 2),
      item("old", "setter", 3),
    ]),
    item("Second", "class", 5, [
      item("newName", "method", 6),
      item("old", "method", 7),
    ]),
  ]);
  expect(renameLocation(tree, ["First", "old"], "newName")).toEqual({
    line: 2,
    offset: 1,
  });
  expect(() => renameLocation(tree, ["Second", "old"], "newName")).toThrow(
    expect.objectContaining({
      code: "NAME_CONFLICT",
      details: { existing: { kind: "method", line: 6 } },
    }),
  );
});

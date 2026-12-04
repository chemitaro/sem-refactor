import type { server } from "typescript";
import { expect, test } from "vitest";
import { isIdentifier, renameEdits, renameLocation } from "../src/rename.js";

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

const topLevelRename = {
  oldName: "Old",
  newName: "New",
  scope: "top",
} as const;

function locations(fields: string): server.protocol.RenameTextSpan[] {
  const body: Pick<server.protocol.RenameResponseBody, "locs"> = JSON.parse(
    `{"locs":[{"file":"/project/src/consumer.ts","locs":[
      {"start":{"line":2,"offset":3},"end":{"line":2,"offset":6}${fields}}
    ]}]}`,
  );
  return body.locs[0].locs;
}

test.each([
  "",
  ',"prefixText":""',
])("corrects a backwards shorthand suffix (prefix field: %s)", (prefix) => {
  const edits = renameEdits(
    "src/consumer.ts",
    "before\r\n{ Old }",
    locations(`${prefix},"suffixText":": Old"`),
    topLevelRename,
  );
  expect(edits).toEqual([
    {
      start: { line: 2, offset: 3 },
      end: { line: 2, offset: 6 },
      newText: "Old: New",
    },
  ]);
});

test.each([
  ["{ Old }", ',"suffixText":": Other"', ": Other"],
  ["{ Old }", ',"prefixText":"Old: ","suffixText":": Old"', ": Old"],
  ["{ Not }", ',"suffixText":": Old"', ": Old"],
])("rejects unexpected suffixes in a top-level rename (%s, %s)", (text, fields, suffix) => {
  expect(() =>
    renameEdits(
      "src/consumer.ts",
      `before\n${text}`,
      locations(fields),
      topLevelRename,
    ),
  ).toThrow(
    expect.objectContaining({
      code: "UNSUPPORTED_TARGET",
      details: {
        reason: "unexpected_rename_text",
        path: "src/consumer.ts",
        line: 2,
        suffix_text: suffix,
      },
    }),
  );
});

test.each([
  ["", "New"],
  [',"suffixText":""', "New"],
  [',"prefixText":"Old as "', "Old as New"],
])("keeps ordinary prefixes and accepts missing or empty suffixes (%s)", (fields, newText) => {
  expect(
    renameEdits(
      "src/consumer.ts",
      "before\n{ Old }",
      locations(fields),
      topLevelRename,
    ),
  ).toMatchObject([{ newText }]);
});

test("uses both prefix and suffix unchanged for a member rename", () => {
  expect(
    renameEdits(
      "src/consumer.ts",
      "before\n{ Old }",
      locations(',"prefixText":"prefix ","suffixText":": Old"'),
      { ...topLevelRename, scope: "member" },
    ),
  ).toMatchObject([{ newText: "prefix New: Old" }]);
});

import {
  mkdirSync,
  mkdtempSync,
  realpathSync,
  rmSync,
  symlinkSync,
  writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { afterEach, beforeEach, expect, test } from "vitest";
import {
  inferFormatOptions,
  normalizeCreatedFile,
  normalizeSourceEnding,
} from "../src/format.js";

let temp: string;
let root: string;
beforeEach(() => {
  temp = mkdtempSync(join(realpathSync(tmpdir()), "sem-format-"));
  root = join(temp, "project");
  mkdirSync(root);
});
afterEach(() => rmSync(temp, { recursive: true, force: true }));

const from = "src/lib/source.ts";
const to = "dest.ts";

function write(path: string, text: string | Buffer) {
  const file = join(root, path);
  mkdirSync(dirname(file), { recursive: true });
  writeFileSync(file, text);
}

function options(existing = false) {
  return inferFormatOptions(root, from, to, existing);
}

test("preserves compact empty braces when they are the only style", () => {
  write(from, "export class Sample {}\n");
  expect(options()).toEqual({
    insertSpaceAfterOpeningAndBeforeClosingEmptyBraces: false,
  });
});

test("leaves the empty brace option unset for a mixed brace style", () => {
  write(from, "class Compact {}\nclass Spaced { }\n");
  expect(options()).toBeUndefined();
});

test.each([
  ["  ", 2],
  ["    ", 4],
])("uses the smallest source indentation, excluding doc comment continuations", (indent, width) => {
  write(from, `/**\n * Description.\n */\n${indent}x\n${indent.repeat(2)}y\n`);
  write(to, "      z\n");
  write(".editorconfig", "[*]\nindent_size=8\n");
  expect(options(true)).toEqual({
    indentSize: width,
    tabSize: width,
    convertTabsToSpaces: true,
  });
});

test.each([
  " ",
  "         ",
])("ignores unsupported widths and uses the existing destination", (indent) => {
  write(from, `${indent}x\n`);
  write(to, "    y\n");
  write(".editorconfig", "[*]\nindent_size=2\n");
  expect(options(true)).toEqual({
    indentSize: 4,
    tabSize: 4,
    convertTabsToSpaces: true,
  });
});

test("uses tabs for a strict majority of indented source lines", () => {
  write(from, "  x\n\ty\n\t\tz\n \t\n * Comment\n");
  expect(options()).toEqual({
    indentSize: 4,
    tabSize: 4,
    convertTabsToSpaces: false,
  });
  write(
    ".editorconfig",
    "[*]\nindent_style=space\nindent_size=tab\ntab_width=2\n",
  );
  expect(options()).toEqual({
    indentSize: 2,
    tabSize: 2,
    convertTabsToSpaces: false,
  });
});

test("uses the smallest space width when tabs do not have a majority", () => {
  write(from, "    x\n\t  y\n");
  expect(options()).toEqual({
    indentSize: 4,
    tabSize: 4,
    convertTabsToSpaces: true,
  });
});

test.each([
  "*",
  "*.ts",
  "*.{ts,tsx}",
  "src/**.ts",
  "src/**/s?urc[e].ts",
])("matches %s against the source path", (glob) => {
  write(from, "x\n");
  write(".editorconfig", `[${glob}]\nindent_style=space\nindent_size=2\n`);
  expect(options()).toEqual({
    indentSize: 2,
    tabSize: 2,
    convertTabsToSpaces: true,
  });
});

test("uses later matching sections and nearer files for each property", () => {
  write(from, "x\n");
  write(".editorconfig", "[*]\nindent_style=tab\nindent_size=6\ntab_width=8\n");
  write(
    "src/.editorconfig",
    "[*.ts]\nindent_size=3\n[lib/*.ts]\nindent_size=tab\ntab_width=2\n",
  );
  expect(options()).toEqual({
    indentSize: 2,
    tabSize: 2,
    convertTabsToSpaces: false,
  });
});

test("stops at root=true and never inherits a config beyond the project root", () => {
  write(from, "x\n");
  writeFileSync(join(temp, ".editorconfig"), "[*]\nindent_size=6\n");
  expect(options()).toBeUndefined();
  write(".editorconfig", "[*]\nindent_size=3\n");
  write("src/.editorconfig", "root = true\n[*.js]\nindent_size=2\n");
  expect(options()).toBeUndefined();
});

test("ignores malformed config entries and files, including an external symlink", () => {
  write(from, "x\n");
  write(
    ".editorconfig",
    "[*.ts]\nindent_size=2\nindent_size=0\nindent_style=invalid\nbad line\n" +
      "[src/{1..3}.ts]\nindent_size=5\n[broken\nindent_size=7\n",
  );
  write("src/.editorconfig", Buffer.from([0xff]));
  writeFileSync(join(temp, ".editorconfig"), "[*]\nindent_size=6\n");
  symlinkSync(join(temp, ".editorconfig"), join(root, "src/lib/.editorconfig"));
  expect(options()).toEqual({ indentSize: 2, tabSize: 2 });
});

test("leaves the indent width unset for a space style without an indent size", () => {
  write(from, "x\n");
  write(".editorconfig", "[*.ts]\nindent_style=space\n");
  expect(options()).toEqual({ convertTabsToSpaces: true });
});

const imports = 'import { x } from "./x";\nimport type { Y } from "./y";\n';
const declaration =
  "export class Example {\n  first = 1;\n\n\n  last = 2;\n}\n";

test.each([
  "",
  "\"use client\";\n'use strict'\n",
])("keeps a single blank line after imports with directives %j", (directives) => {
  expect(
    normalizeCreatedFile(` \n\t\n${directives}${imports}\n\n${declaration}`),
  ).toBe(`${directives}${imports}\n${declaration}`);
});

test("leaves later blank lines and unrecognized import prefixes alone", () => {
  const separated = `${imports}\n${declaration}`;
  const directiveGap = `"use client";\n\n${imports}\n\n${declaration}`;
  expect(normalizeCreatedFile(separated)).toBe(separated);
  expect(normalizeCreatedFile(`\n${directiveGap}`)).toBe(directiveGap);
  expect(normalizeCreatedFile(`\n${declaration}`)).toBe(declaration);
});

test("preserves the BOM and CRLF when trimming a created file", () => {
  const content = '\uFEFF\r\n"use client";\r\nimport "./side-effect";\r\n';
  expect(
    normalizeCreatedFile(`${content}\r\n\r\nexport const n = 1;\r\n`),
  ).toBe(
    '\uFEFF"use client";\r\nimport "./side-effect";\r\n\r\nexport const n = 1;\r\n',
  );
});

test.each([
  ["}\n", "}\n\n", "}\n"],
  ["}\n\n", "}\n\n\n", "}\n\n"],
  ["}\n\n", "}\n", "}\n"],
  ["}\n\n", "}\n\n", "}\n\n"],
  ["}\n", "}\n \t", "}\n"],
  ["}", "}\n\n", "}"],
  ["}", "}\r\n \r\n", "}"],
  ["}", " \r\n\t", ""],
  ["}\r\n", "}\r\n \r\n", "}\r\n"],
  ["}\n", "first\n\n\nsecond   \r\n\n", "first\n\n\nsecond   \r\n"],
])("limits the source ending with original %j and result %j", (original, result, expected) => {
  expect(normalizeSourceEnding(original, result)).toBe(expected);
});

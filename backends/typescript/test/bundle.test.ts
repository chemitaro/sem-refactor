import { readFileSync } from "node:fs";
import ts from "typescript";
import { expect, test } from "vitest";

function collectModuleSpecifiers(source: string): string[] {
  const file = ts.createSourceFile(
    "bundle.mjs",
    source,
    ts.ScriptTarget.Latest,
  );
  const specifiers: string[] = [];
  function visit(node: ts.Node): void {
    let specifier: ts.Expression | undefined;
    if (ts.isImportDeclaration(node) || ts.isExportDeclaration(node)) {
      specifier = node.moduleSpecifier;
    } else if (ts.isCallExpression(node)) {
      const callee = node.expression;
      if (
        callee.kind === ts.SyntaxKind.ImportKeyword ||
        (ts.isIdentifier(callee) && callee.text === "require")
      ) {
        specifier = node.arguments[0];
      }
    }
    if (specifier && ts.isStringLiteralLike(specifier)) {
      specifiers.push(specifier.text);
    }
    ts.forEachChild(node, visit);
  }
  visit(file);
  return specifiers;
}

test("collects module specifiers from static imports across line breaks", () => {
  expect(collectModuleSpecifiers('import { a, b } from "fs";')).toEqual(["fs"]);
  expect(collectModuleSpecifiers('import {\n  a, b,\n} from "fs";')).toEqual([
    "fs",
  ]);
});

test("collects re-exports, dynamic imports and require calls", () => {
  const source = `
    export { readFile } from "node:fs";
    export * from "node:os";
    import("node:path");
    require("node:util");
  `;
  expect(collectModuleSpecifiers(source)).toEqual([
    "node:fs",
    "node:os",
    "node:path",
    "node:util",
  ]);
});

test("the backend bundle references only Node.js builtins", () => {
  const bundle = readFileSync(
    new URL(
      "../../../src/sem_refactor/backends/typescript/backend.mjs",
      import.meta.url,
    ),
    "utf8",
  );
  const specifiers = collectModuleSpecifiers(bundle);
  const multiline = /^import \{\r?\n[\s\S]*?^\} from "([^"]+)";$/gm;
  const multilineImports = [...bundle.matchAll(multiline)];
  expect(multilineImports.length).toBeGreaterThan(0);
  expect(specifiers.length).toBeGreaterThan(0);
  for (const [declaration, specifier] of multilineImports) {
    expect(collectModuleSpecifiers(declaration)).toEqual([specifier]);
    expect(specifiers).toContain(specifier);
  }
  expect(specifiers.every((specifier) => specifier.startsWith("node:"))).toBe(
    true,
  );
});

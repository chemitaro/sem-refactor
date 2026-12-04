import { lstatSync, realpathSync } from "node:fs";
import { isAbsolute, join, relative, sep } from "node:path";
import type { server } from "typescript";
import {
  assertUnchanged,
  SourceFiles,
  type TextEdit,
  toOffset,
} from "./changes.js";
import { isWithin, resolveEngine } from "./engine.js";
import { BackendError, invalid } from "./errors.js";
import type { RequestFor } from "./request.js";
import {
  defaultConfigFor,
  discoverConfigs,
  findPluginDeclarations,
} from "./tsconfig.js";
import { TsServer } from "./tsserver.js";

const topLevelKinds = new Set([
  "class",
  "interface",
  "type",
  "enum",
  "function",
  "const",
  "let",
  "var",
  "module",
]);
const ownerKinds = new Set(["class", "interface", "enum"]);
const memberKinds = new Set([
  "method",
  "property",
  "getter",
  "setter",
  "enum member",
]);
const kindsByScope = {
  top: topLevelKinds,
  owner: ownerKinds,
  member: memberKinds,
};
const reserved = new Set(
  (
    "await break case catch class const continue debugger default delete do else enum export extends " +
    "false finally for function if implements import in instanceof interface let new null package " +
    "private protected public return static super switch this throw true try typeof var void while with yield"
  ).split(" "),
);

export function isIdentifier(name: string): boolean {
  return (
    /^[\p{ID_Start}$_][\p{ID_Continue}$\u200C\u200D]*$/u.test(name) &&
    !reserved.has(name)
  );
}

type Tree = server.protocol.NavigationTree;

function describe(node: Tree) {
  return { kind: node.kind, line: node.spans[0].start.line };
}

function select(
  items: Tree[],
  name: string,
  scope: keyof typeof kindsByScope,
): Tree {
  const kinds = kindsByScope[scope];
  const matches = items.filter(
    (item) => item.text === name && kinds.has(item.kind),
  );
  if (matches.length === 1) return matches[0];
  if (
    matches.length === 2 &&
    scope === "member" &&
    matches.some((item) => item.kind === "getter") &&
    matches.some((item) => item.kind === "setter")
  ) {
    return matches[0];
  }
  if (matches.length > 1) {
    throw new BackendError(
      "SYMBOL_AMBIGUOUS",
      "Multiple TypeScript declarations match the symbol",
      {
        candidates: matches.map((item) => ({
          ...describe(item),
          kindModifiers: item.kindModifiers,
        })),
      },
    );
  }
  if (
    scope !== "owner" &&
    items.some((item) => item.text === name && item.kind === "alias")
  ) {
    throw new BackendError(
      "UNSUPPORTED_TARGET",
      "TypeScript aliases are not rename targets",
      {
        reason: "alias",
      },
    );
  }
  throw new BackendError(
    "SYMBOL_NOT_FOUND",
    "TypeScript symbol was not found",
    { symbol: name },
  );
}

export function renameLocation(
  tree: Tree,
  names: readonly string[],
  newName: string,
) {
  let scope = tree.childItems ?? [];
  if (names.length === 2) {
    scope = select(scope, names[0], "owner").childItems ?? [];
    if (names[1] === "constructor") {
      throw new BackendError(
        "UNSUPPORTED_TARGET",
        "A constructor cannot be renamed",
        {
          reason: "constructor",
        },
      );
    }
  }
  const target = select(
    scope,
    names[names.length - 1],
    names.length === 2 ? "member" : "top",
  );
  if (!target.nameSpan) {
    throw new BackendError(
      "UNSUPPORTED_TARGET",
      "TypeScript did not report a name location",
      {
        reason: "no_name_span",
      },
    );
  }
  const existing = scope.find((item) => item.text === newName);
  if (existing) {
    throw new BackendError(
      "NAME_CONFLICT",
      "New name already exists in the declaration scope",
      {
        existing: describe(existing),
      },
    );
  }
  return target.nameSpan.start;
}

function requestedFile(root: string, file: string): string {
  if (isAbsolute(file) || file.split(sep).includes("..")) invalid("file");
  const path = join(root, file);
  try {
    if (lstatSync(path).isFile() && isWithin(root, realpathSync(path)))
      return path;
  } catch {
    return invalid("file");
  }
  return invalid("file");
}

function equivalentConfig(expected: string, actual: string): boolean {
  if (expected === actual) return true;
  if (expected.toLowerCase() !== actual.toLowerCase()) return false;
  try {
    return realpathSync.native(expected) === realpathSync.native(actual);
  } catch {
    return false;
  }
}

type RenameNames = {
  oldName: string;
  newName: string;
  scope: "top" | "member";
};

export function renameEdits(
  path: string,
  text: string,
  locations: readonly server.protocol.RenameTextSpan[],
  { oldName, newName, scope }: RenameNames,
): TextEdit[] {
  return locations.map(({ start, end, prefixText = "", suffixText = "" }) => {
    if (scope === "member" || suffixText === "") {
      return { start, end, newText: prefixText + newName + suffixText };
    }

    if (
      prefixText === "" &&
      suffixText === `: ${oldName}` &&
      text.slice(toOffset(text, start), toOffset(text, end)) === oldName
    ) {
      return { start, end, newText: `${oldName}: ${newName}` };
    }
    throw new BackendError(
      "UNSUPPORTED_TARGET",
      "Unexpected tsserver rename suffix",
      {
        reason: "unexpected_rename_text",
        path,
        line: start.line,
        suffix_text: suffixText,
      },
    );
  });
}

function editsFromRename(
  root: string,
  sources: SourceFiles,
  locations: readonly server.protocol.SpanGroup[],
  names: RenameNames,
) {
  const edits = new Map<string, TextEdit[]>();
  for (const group of locations) {
    const path = relative(root, group.file);
    if (
      !isAbsolute(group.file) ||
      !path ||
      path.startsWith("..") ||
      isAbsolute(path) ||
      path.split(sep).includes("node_modules")
    ) {
      throw new BackendError(
        "UNSUPPORTED_TARGET",
        "Rename would edit outside the project",
        {
          reason: "outside_project",
          path: group.file,
        },
      );
    }
    const file = edits.get(path) ?? [];
    const source = sources.read(path);
    for (const edit of renameEdits(path, source.text, group.locs, names)) {
      file.push(edit);
    }
    edits.set(path, file);
  }
  return edits;
}

export async function rename({
  root,
  args,
  options,
  startedAtNs,
}: RequestFor<"rename-symbol">) {
  const file = requestedFile(root, args.file);
  const rel = relative(root, file);
  const names = args.symbol.split(".");
  if (names.length > 2 || names.some((name) => name === "")) invalid("symbol");
  const oldName = names[names.length - 1];
  if (!isIdentifier(args.new_name) || args.new_name === oldName)
    invalid("new_name");
  if (rel.split(sep).includes("node_modules")) {
    throw new BackendError(
      "UNSUPPORTED_TARGET",
      "Source is in a dependency directory",
      {
        reason: "outside_project",
        path: file,
      },
    );
  }

  const engine = resolveEngine(root);
  const configs = discoverConfigs(root, options.tsconfigs);
  const selected = defaultConfigFor(root, rel, options.tsconfigs);
  const declarations = await findPluginDeclarations(
    engine,
    root,
    configs.includes(selected) ? configs : [selected, ...configs],
  );
  if (declarations.length) {
    const declared = declarations.some((config) => config.verified);
    throw new BackendError(
      "UNSUPPORTED_TARGET",
      declared
        ? "TypeScript language service plugins are declared"
        : "TypeScript configuration could not be verified",
      {
        reason: declared ? "language_service_plugins" : "tsconfig_unverifiable",
        configs: declarations,
      },
    );
  }

  const sources = new SourceFiles(root);
  const source = sources.read(rel);
  const session = await TsServer.start(engine, root);
  let changes: ReturnType<SourceFiles["buildEdits"]>;
  try {
    session.open({ file, fileContent: source.text, projectRootPath: root });
    const project = await session.request("projectInfo", {
      file,
      needFileNameList: false,
    });
    const expected = join(root, selected);
    if (!equivalentConfig(expected, project.configFileName)) {
      throw new BackendError(
        "ENGINE_ERROR",
        "tsserver selected an unexpected project",
        {
          reason: "unexpected_project",
          expected,
          actual: project.configFileName,
        },
      );
    }
    const tree = await session.request("navtree", { file });
    const position = renameLocation(tree, names, args.new_name);
    const result = await session.request("rename", {
      file,
      ...position,
      findInStrings: false,
      findInComments: false,
    });
    if (!result.info.canRename) {
      throw new BackendError(
        "UNSUPPORTED_TARGET",
        "TypeScript cannot rename the symbol",
        {
          reason: "cannot_rename",
          message: result.info.localizedErrorMessage,
        },
      );
    }
    changes = sources.buildEdits(
      editsFromRename(root, sources, result.locs, {
        oldName,
        newName: args.new_name,
        scope: names.length === 1 ? "top" : "member",
      }),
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
    warnings: configs
      .filter((path) => path !== selected)
      .sort()
      .map((path) => ({
        code: "TSCONFIG_NOT_SEARCHED",
        message: `References from ${path} were not searched`,
        path,
      })),
    leftover_patterns: [oldName],
    engine: { name: "tsserver", version: engine.version },
  };
  assertUnchanged(root, Object.keys(plan.base_hashes), startedAtNs);
  return plan;
}

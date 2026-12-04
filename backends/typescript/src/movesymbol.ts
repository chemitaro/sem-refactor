import { type BigIntStats, lstatSync, realpathSync } from "node:fs";
import { basename, isAbsolute, join, relative } from "node:path";
import type { server } from "typescript";
import {
  assertUnchanged,
  relativeEditPath,
  SourceFiles,
  toOffset,
} from "./changes.js";
import {
  contextContains,
  mergeContextEdits,
  prepareContext,
  runInContexts,
  selectContexts,
  withContextDirectory,
} from "./contexts.js";
import { isWithin, resolveEngine } from "./engine.js";
import { BackendError, invalid } from "./errors.js";
import {
  inferFormatOptions,
  normalizeCreatedFile,
  normalizeSourceEnding,
} from "./format.js";
import { assertDestinationParents } from "./paths.js";
import { describe, isIdentifier, select } from "./rename.js";
import type { RequestFor } from "./request.js";
import { assertConfigsWithoutPlugins, equivalentConfig } from "./tsconfig.js";
import { verifyRemainingReferences } from "./verifyreferences.js";

export function validateMoveSymbol(
  root: string,
  { from, to, symbol }: RequestFor<"move-symbol">["args"],
) {
  for (const [field, path] of Object.entries({ from, to })) {
    const parts = path.split("/");
    if (
      isAbsolute(path) ||
      parts.some((part) => ["", ".", ".."].includes(part))
    ) {
      invalid(field);
    }
    if (parts.includes("node_modules")) {
      throw new BackendError(
        "UNSUPPORTED_TARGET",
        "Move is outside the project",
        {
          reason: "outside_project",
          path,
        },
      );
    }
    if (
      !/\.(?:ts|tsx|mts|cts|js|jsx)$/.test(path) ||
      /\.d\.(?:ts|mts|cts)$/.test(path)
    ) {
      invalid(field);
    }
  }
  if (!isIdentifier(symbol)) invalid("symbol");
  const file = join(root, from);
  const target = join(root, to);
  let source: BigIntStats;
  try {
    source = lstatSync(file, { bigint: true });
    if (!source.isFile() || !isWithin(root, realpathSync.native(file)))
      invalid("from");
  } catch {
    invalid("from");
  }
  if (from === to) invalid("to");
  assertDestinationParents(root, to);
  try {
    const destination = lstatSync(target, {
      bigint: true,
      throwIfNoEntry: false,
    });
    if (destination) {
      const actual = realpathSync.native(target);
      if (
        !destination.isFile() ||
        !isWithin(root, actual) ||
        basename(actual) !== basename(to) ||
        (source.dev === destination.dev && source.ino === destination.ino)
      ) {
        invalid("to");
      }
    }
    return { file, target, existing: destination !== undefined };
  } catch {
    return invalid("to");
  }
}

const minimumVersion = "5.5.0";

export function supportsMoveSymbol(version: string): boolean {
  const [major, minor] = version.split(".").map(Number);
  return major > 5 || (major === 5 && minor >= 5);
}

type Location = server.protocol.Location;
type NavigationTree = server.protocol.NavigationTree;

function compare(a: Location, b: Location): number {
  return a.line - b.line || a.offset - b.offset;
}

function unsupportedDeclaration(): never {
  throw new BackendError(
    "UNSUPPORTED_TARGET",
    "TypeScript declaration cannot be moved",
    {
      reason: "unsupported_declaration",
    },
  );
}

export function selectMoveRange(
  ranges: readonly server.protocol.SelectionRange[],
  items: readonly NavigationTree[],
  selected: NavigationTree,
): server.protocol.TextSpan {
  let range = ranges[0];
  if (!range?.parent) unsupportedDeclaration();
  while (range.parent?.parent) range = range.parent;
  const { start, end } = range.textSpan;
  const names = items
    .filter((item) => {
      const span = item.spans[0];
      return (
        item !== selected &&
        item.kind !== "alias" &&
        span !== undefined &&
        compare(start, span.start) <= 0 &&
        compare(span.end, end) <= 0
      );
    })
    .map((item) => item.text);
  if (names.length) {
    throw new BackendError(
      "UNSUPPORTED_TARGET",
      "The statement declares more than one symbol",
      {
        reason: "multiple_declarations",
        names: [selected.text, ...names],
      },
    );
  }
  return range.textSpan;
}

function withoutComments(text: string): string {
  // Keep quoted text while stripping comments so comment delimiters in decorator
  // arguments do not hide a following modifier.
  const tokens =
    /"(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*'|`(?:\\.|[^`\\])*`|\\.|\/\*[\s\S]*?\*\/|\/\/[^\r\n\u2028\u2029]*/g;
  return text.replace(tokens, (token) => (token.startsWith("/") ? " " : token));
}

export function rejectDefaultExport(head: string): void {
  if (/\bdefault\b/.test(withoutComments(head))) {
    throw new BackendError(
      "UNSUPPORTED_TARGET",
      "A default export cannot be moved",
      {
        reason: "default_export",
      },
    );
  }
}

type MoveReference = server.protocol.TextSpan & { path: string; file: string };
type ReferenceCandidate = server.protocol.ReferencesResponseItem;

function overlaps(
  change: server.protocol.TextSpan,
  span: server.protocol.TextSpan,
): boolean {
  return (
    compare(change.start, change.end) < 0 &&
    compare(change.start, span.end) < 0 &&
    compare(span.start, change.end) < 0
  );
}

function remainingReferenceFiles(
  root: string,
  sources: SourceFiles,
  candidates: readonly ReferenceCandidate[],
  files: readonly server.protocol.FileCodeEdits[],
): string[] {
  const remaining = new Set<string>();
  for (const { file, contextStart, contextEnd } of candidates) {
    if (remaining.has(file)) continue;
    const changes = files
      .filter(({ fileName }) => equivalentConfig(file, fileName))
      .flatMap(({ textChanges }) => textChanges);
    if (changes.length === 0) {
      remaining.add(file);
      continue;
    }
    if (!contextStart || !contextEnd) continue;
    const { text } = sources.read(relativeEditPath(root, file));
    const declaration = withoutComments(
      text.slice(toOffset(text, contextStart), toOffset(text, contextEnd)),
    ).trimStart();
    if (
      /^(?:import|export)\b/.test(declaration) &&
      !changes.some((change) =>
        overlaps(change, { start: contextStart, end: contextEnd }),
      )
    ) {
      remaining.add(file);
    }
  }
  return [...remaining].sort();
}

function verifyUpdatedReferences(
  references: readonly MoveReference[],
  files: readonly server.protocol.FileCodeEdits[],
): void {
  for (const ref of references) {
    const updated = files.some(
      ({ fileName, textChanges }) =>
        equivalentConfig(ref.file, fileName) &&
        textChanges.some((change) => overlaps(change, ref)),
    );
    if (!updated) {
      throw new BackendError(
        "UNSUPPORTED_TARGET",
        "TypeScript did not update a reference to the moved symbol",
        {
          reason: "reference_not_updated",
          path: ref.path,
          line: ref.start.line,
        },
      );
    }
  }
}

function moveNotApplicable(message?: string): never {
  throw new BackendError(
    "UNSUPPORTED_TARGET",
    "TypeScript cannot move the symbol",
    {
      reason: "move_not_applicable",
      message,
    },
  );
}

const refactor = "Move to file";

export async function moveSymbol({
  root,
  args,
  options,
  startedAtNs,
}: RequestFor<"move-symbol">) {
  const { from, to, symbol } = args;
  const { file, target, existing } = validateMoveSymbol(root, args);
  const engine = resolveEngine(root);
  if (!supportsMoveSymbol(engine.version)) {
    throw new BackendError(
      "UNSUPPORTED_ENGINE",
      "Moving a symbol requires TypeScript 5.5 or newer",
      {
        reason: "move_symbol_version",
        version: engine.version,
        minimum: minimumVersion,
      },
    );
  }
  const { configs, selected, warnings } = selectContexts(
    root,
    options.tsconfigs,
  );
  await assertConfigsWithoutPlugins(engine, root, configs);

  const result = await withContextDirectory(root, async (tempDir) => {
    const contexts = [];
    for (const [index, tsconfig] of selected.entries()) {
      contexts.push(
        await prepareContext(engine, root, tsconfig, tempDir, index),
      );
    }
    const sources = new SourceFiles(root);
    const references = new Map<string, MoveReference[]>();
    const candidates = new Map<string, ReferenceCandidate[]>();
    let containsSource = false;
    const results = await runInContexts(
      engine,
      root,
      contexts,
      async (session, context) => {
        if (!(await contextContains(session, context, file))) return [];
        containsSource = true;
        if (existing && !(await contextContains(session, context, target))) {
          throw new BackendError(
            "UNSUPPORTED_TARGET",
            "The destination is outside the selected context",
            {
              reason: "target_not_in_context",
              tsconfig: context.tsconfig,
              path: to,
            },
          );
        }
        const projectFileName = context.projectConfig;
        const tree = await session.request("navtree", {
          file,
          projectFileName,
        });
        const items = tree.childItems ?? [];
        const declaration = select(items, symbol, "top", "move");
        const { nameSpan, spans } = declaration;
        if (!nameSpan || spans.length !== 1) unsupportedDeclaration();
        const source = sources.read(from).text;
        rejectDefaultExport(
          source.slice(
            toOffset(source, spans[0].start),
            toOffset(source, nameSpan.start),
          ),
        );
        if (existing) {
          const destination = await session.request("navtree", {
            file: target,
            projectFileName,
          });
          const existingSymbol = destination.childItems?.find(
            (item) => item.text === symbol,
          );
          if (existingSymbol) {
            throw new BackendError(
              "DESTINATION_EXISTS",
              "The destination already declares the name",
              {
                path: to,
                existing: describe(existingSymbol),
              },
            );
          }
        }
        const ranges = await session.request("selectionRange", {
          file,
          projectFileName,
          locations: [nameSpan.start],
        });
        const { start, end } = selectMoveRange(ranges, items, declaration);
        const range = {
          file,
          projectFileName,
          startLine: start.line,
          startOffset: start.offset,
          endLine: end.line,
          endOffset: end.offset,
        };
        const refactors = await session.request("getApplicableRefactors", {
          ...range,
          triggerReason: "invoked",
          includeInteractiveActions: true,
        });
        if (
          !refactors.some(
            (candidate) =>
              candidate.name === refactor &&
              candidate.actions.some(
                (action) =>
                  action.name === refactor &&
                  action.notApplicableReason === undefined,
              ),
          )
        ) {
          moveNotApplicable();
        }
        const { refs } = await session.request("references", {
          file,
          projectFileName,
          ...nameSpan.start,
        });
        if (!Array.isArray(refs)) {
          throw new BackendError(
            "ENGINE_ERROR",
            "Invalid tsserver references",
            { reason: "protocol" },
          );
        }
        const contextCandidates = refs.filter(
          (ref) =>
            !equivalentConfig(file, ref.file) &&
            !equivalentConfig(target, ref.file),
        );
        candidates.set(context.tsconfig, contextCandidates);
        const contextReferences: MoveReference[] = [];
        for (const ref of contextCandidates) {
          if (
            ref.isDefinition !== false ||
            !ref.contextStart ||
            !ref.contextEnd
          )
            continue;
          const path = relativeEditPath(root, ref.file);
          const { text } = sources.read(path);
          const declaration = withoutComments(
            text.slice(
              toOffset(text, ref.contextStart),
              toOffset(text, ref.contextEnd),
            ),
          ).trimStart();
          if (
            /^export\b/.test(declaration) &&
            /\bfrom\s*["']/.test(declaration) &&
            text.slice(toOffset(text, ref.start), toOffset(text, ref.end)) ===
              symbol
          ) {
            contextReferences.push({
              path,
              file: ref.file,
              start: ref.start,
              end: ref.end,
            });
          }
        }
        references.set(context.tsconfig, contextReferences);
        const response = await session.request("getEditsForRefactor", {
          ...range,
          refactor,
          action: refactor,
          interactiveRefactorArguments: { targetFile: target },
        });
        if (response.notApplicableReason !== undefined)
          moveNotApplicable(response.notApplicableReason);
        for (const edit of response.edits) {
          if (
            "isNewFile" in edit &&
            edit.isNewFile === true &&
            (existing || !equivalentConfig(target, edit.fileName))
          ) {
            throw new BackendError(
              "ENGINE_ERROR",
              "tsserver proposed an unexpected new file",
              {
                reason: "unexpected_new_file",
                path: relative(root, edit.fileName),
              },
            );
          }
        }
        return response.edits;
      },
      inferFormatOptions(root, from, to, existing, sources),
    );
    if (!containsSource) {
      throw new BackendError(
        "UNSUPPORTED_TARGET",
        "No selected TypeScript context contains the source file",
        {
          reason: "file_not_in_context",
          file: from,
          tsconfigs: selected,
        },
      );
    }
    const changes = mergeContextEdits(
      root,
      sources,
      results,
      existing ? [] : [to],
    );
    for (const { tsconfig, files } of results) {
      verifyUpdatedReferences(references.get(tsconfig) ?? [], files);
    }
    if (changes.conflicts.length === 0) {
      const created = changes.creates.find(({ path }) => path === to);
      if (created) created.content = normalizeCreatedFile(created.content);
      const sourceIndex = changes.edits.findIndex(({ path }) => path === from);
      if (sourceIndex !== -1) {
        const sourceEdit = changes.edits[sourceIndex];
        const { text, bom } = sources.read(from);
        const normalized = normalizeSourceEnding(
          text,
          sourceEdit.new_content.slice(bom.length),
        );
        if (normalized === text) changes.edits.splice(sourceIndex, 1);
        else sourceEdit.new_content = bom + normalized;
      }
    }
    if (
      changes.conflicts.length === 0 &&
      (!changes.edits.some(({ path }) => path === from) ||
        !(existing ? changes.edits : changes.creates).some(
          ({ path }) => path === to,
        ))
    ) {
      throw new BackendError(
        "ENGINE_ERROR",
        "tsserver did not edit both sides of the move",
        {
          reason: "incomplete_move",
        },
      );
    }
    let barrelError: BackendError | undefined;
    const unverifiedPaths = new Set<string>();
    if (changes.conflicts.length === 0) {
      const contents = new Map(
        changes.edits.map(({ path, new_content }) => [
          join(root, path),
          new_content,
        ]),
      );
      for (const { path, content } of changes.creates)
        contents.set(join(root, path), content);
      for (const [index, { tsconfig, files }] of results.entries()) {
        const remaining = remainingReferenceFiles(
          root,
          sources,
          candidates.get(tsconfig) ?? [],
          files,
        );
        if (remaining.length === 0) continue;
        const verification = await verifyRemainingReferences(
          engine,
          root,
          contexts[index],
          remaining,
          contents,
          changes.creates.length > 0,
        );
        if (verification.status === "broken") {
          const { file, diagnostic } = verification;
          barrelError = new BackendError(
            "MOVE_BREAKS_BARREL",
            "The move introduces a TypeScript error in a remaining reference",
            {
              path: relativeEditPath(root, file),
              line: diagnostic.start.line,
              code: diagnostic.code,
              message: diagnostic.text,
              tsconfig,
            },
          );
          break;
        }
        if (verification.status === "unverified") {
          for (const file of remaining)
            unverifiedPaths.add(relativeEditPath(root, file));
        }
      }
    }
    return {
      plan: {
        ...changes,
        moves: [],
        deletes: [],
        warnings: [
          ...warnings,
          ...(existing ? [] : contexts.flatMap((context) => context.warnings)),
          ...Array.from(unverifiedPaths, (path) => ({
            code: "BARREL_NOT_VERIFIED",
            message: `TypeScript could not verify remaining references in ${path}`,
            path,
          })),
        ],
        leftover_patterns: [],
        engine: { name: "tsserver", version: engine.version },
      },
      barrelError,
    };
  });
  const { plan, barrelError } = result;
  assertUnchanged(root, Object.keys(plan.base_hashes), startedAtNs);
  if (barrelError) throw barrelError;
  return plan;
}

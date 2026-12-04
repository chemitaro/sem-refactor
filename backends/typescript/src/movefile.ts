import { join, posix } from "node:path";
import { assertUnchanged, hashFile, SourceFiles } from "./changes.js";
import {
  mergeContextEdits,
  prepareContext,
  runInContexts,
  selectContexts,
  withContextDirectory,
} from "./contexts.js";
import { resolveEngine } from "./engine.js";
import { BackendError } from "./errors.js";
import { planMovePaths } from "./paths.js";
import type { RequestFor } from "./request.js";
import { assertConfigsWithoutPlugins } from "./tsconfig.js";

function addSuffix(patterns: string[], path: string): void {
  const parts = path.split("/");
  if (parts.length >= 2) patterns.push(parts.slice(-2).join("/"));
}

export function pathPatterns(path: string, isDirectory: boolean): string[] {
  const patterns = [path];
  if (isDirectory) {
    addSuffix(patterns, path);
  } else {
    const stem = path.slice(0, path.length - posix.extname(path).length);
    patterns.push(stem);
    addSuffix(patterns, stem);
    const parent = posix.dirname(stem);
    if (posix.basename(stem) === "index" && parent !== ".") {
      patterns.push(parent);
      addSuffix(patterns, parent);
    }
  }
  return [
    ...new Set(
      patterns.map((pattern) =>
        pattern.includes("/") ? pattern : `/${pattern}`,
      ),
    ),
  ];
}

export function leftoverPatterns(
  from: string,
  to: string,
  isDirectory: boolean,
): string[] {
  const newPatterns = pathPatterns(to, isDirectory);
  return pathPatterns(from, isDirectory).filter(
    (oldPattern) =>
      !newPatterns.some((pattern) => pattern.includes(oldPattern)),
  );
}

export async function moveFile({
  root,
  args: { from, to },
  options,
  startedAtNs,
}: RequestFor<"move-file">) {
  const paths = planMovePaths(root, from, to);
  const engine = resolveEngine(root);
  const { configs, selected, warnings } = selectContexts(
    root,
    options.tsconfigs,
  );
  await assertConfigsWithoutPlugins(engine, root, configs);

  const plan = await withContextDirectory(root, async (tempDir) => {
    const contexts = [];
    for (const [index, tsconfig] of selected.entries()) {
      contexts.push(
        await prepareContext(engine, root, tsconfig, tempDir, index),
      );
    }

    const results = await runInContexts(
      engine,
      root,
      contexts,
      async (session) => {
        const files = await session.request("getEditsForFileRename", {
          oldFilePath: join(root, from),
          newFilePath: join(root, to),
        });
        for (const file of files) {
          if ("isNewFile" in file && file.isNewFile === true) {
            throw new BackendError(
              "ENGINE_ERROR",
              "tsserver proposed a new file",
              {
                reason: "unexpected_new_file",
                path: file.fileName,
              },
            );
          }
        }
        return files;
      },
    );

    const changes = mergeContextEdits(root, new SourceFiles(root), results);
    const hashes = new Map(Object.entries(changes.base_hashes));
    for (const move of paths.moves) {
      if (!hashes.has(move.from))
        hashes.set(move.from, hashFile(root, move.from));
    }

    return {
      edits: changes.edits,
      moves: paths.moves,
      creates: [],
      deletes: [],
      base_hashes: Object.fromEntries(hashes),
      warnings: [
        ...warnings,
        ...contexts.flatMap((context) => context.warnings),
        ...paths.warnings,
      ],
      conflicts: changes.conflicts,
      leftover_patterns: leftoverPatterns(from, to, paths.isDirectory),
      engine: { name: "tsserver", version: engine.version },
    };
  });
  assertUnchanged(root, Object.keys(plan.base_hashes), startedAtNs);
  return plan;
}

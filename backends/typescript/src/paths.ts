import {
  type BigIntStats,
  lstatSync,
  readdirSync,
  realpathSync,
  statSync,
} from "node:fs";
import { isAbsolute, join } from "node:path";
import { isWithin } from "./engine.js";
import { BackendError, invalid } from "./errors.js";

export type PathWarning = { code: string; message: string; path: string };
type Move = { from: string; to: string };

export function planMovePaths(root: string, from: string, to: string) {
  for (const [field, path] of Object.entries({ from, to })) {
    if (
      isAbsolute(path) ||
      path.split("/").some((part) => ["", ".", ".."].includes(part))
    ) {
      invalid(field);
    }
  }
  if (from === to || to.startsWith(`${from}/`)) invalid("to");
  for (const path of [from, to]) {
    if (path.split("/").includes("node_modules")) {
      throw new BackendError(
        "UNSUPPORTED_TARGET",
        "Move is outside the project",
        {
          reason: "outside_project",
          path,
        },
      );
    }
  }
  const source = readMoveSource(root, from);
  const isDirectory = source.isDirectory();
  const moves: Move[] = [];
  const warnings: PathWarning[] = [];
  if (isDirectory) {
    collectMoves(root, from, to, moves, warnings);
    if (moves.length === 0) {
      throw new BackendError(
        "UNSUPPORTED_TARGET",
        "Directory has no files to move",
        {
          reason: "empty_directory",
          path: from,
        },
      );
    }
    moves.sort((a, b) => (a.from < b.from ? -1 : a.from > b.from ? 1 : 0));
    warnings.sort((a, b) => (a.path < b.path ? -1 : a.path > b.path ? 1 : 0));
  } else {
    moves.push({ from, to });
  }
  assertMissingDestination(root, to, from, source);
  if (isDirectory) {
    for (const move of moves) assertMissingDestination(root, move.to);
  }
  return { isDirectory, moves, warnings };
}

function readMoveSource(root: string, from: string) {
  const absolute = join(root, from);
  try {
    const stats = lstatSync(absolute, { bigint: true });
    if (
      (stats.isFile() || stats.isDirectory()) &&
      isWithin(root, realpathSync(absolute))
    ) {
      return stats;
    }
  } catch {
    return invalid("from");
  }
  return invalid("from");
}

function collectMoves(
  root: string,
  from: string,
  to: string,
  moves: Move[],
  warnings: PathWarning[],
): void {
  for (const entry of readdirSync(join(root, from), { withFileTypes: true })) {
    const path = `${from}/${entry.name}`;
    const destination = `${to}/${entry.name}`;
    if (entry.isFile()) {
      moves.push({ from: path, to: destination });
    } else if (entry.isDirectory()) {
      const previous = moves.length;
      collectMoves(root, path, destination, moves, warnings);
      if (moves.length === previous) {
        warnings.push({
          code: "EMPTY_DIRECTORY_NOT_MOVED",
          message: `Empty directory ${path} is not moved`,
          path,
        });
      }
    } else {
      throw new BackendError(
        "UNSUPPORTED_TARGET",
        "Move source is not a regular file",
        {
          reason: "not_regular_file",
          path,
        },
      );
    }
  }
}

export function assertDestinationParents(root: string, to: string): void {
  const parts = to.split("/");
  let parent = root;
  for (const part of parts.slice(0, -1)) {
    parent = join(parent, part);
    const entry = lstatSync(parent, { throwIfNoEntry: false });
    if (!entry) return;
    if (entry.isDirectory()) continue;
    if (entry.isSymbolicLink()) {
      try {
        if (statSync(parent).isDirectory()) continue;
      } catch {
        // A dangling or unreadable link cannot be a destination parent.
      }
    }
    destinationExists(to);
  }
}

function assertMissingDestination(
  root: string,
  to: string,
  from?: string,
  source?: BigIntStats,
): void {
  assertDestinationParents(root, to);
  const target = lstatSync(join(root, to), {
    bigint: true,
    throwIfNoEntry: false,
  });
  if (!target) return;

  if (source && target.dev === source.dev && target.ino === source.ino) {
    if (source.isDirectory()) {
      throw new BackendError(
        "UNSUPPORTED_TARGET",
        "Case-only directory moves are unsupported",
        {
          reason: "case_only_directory_rename",
          path: to,
        },
      );
    }
    if (
      from !== undefined &&
      from !== to &&
      from.normalize("NFC").toLowerCase() ===
        to.normalize("NFC").toLowerCase() &&
      realpathSync.native(join(root, from)) ===
        realpathSync.native(join(root, to))
    ) {
      return;
    }
  }
  destinationExists(to);
}

function destinationExists(path: string): never {
  throw new BackendError(
    "DESTINATION_EXISTS",
    "Move destination already exists",
    { path },
  );
}

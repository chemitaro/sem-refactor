import { createHash } from "node:crypto";
import {
  closeSync,
  constants,
  fstatSync,
  lstatSync,
  openSync,
  readFileSync,
  realpathSync,
} from "node:fs";
import { isAbsolute, join, relative, sep } from "node:path";
import type { server } from "typescript";
import { isWithin } from "./engine.js";
import { BackendError } from "./errors.js";

type Source = { text: string; bom: string; bytes: Buffer };
type Location = server.protocol.Location;
export type TextEdit = server.protocol.TextSpan & { newText: string };

export function relativeEditPath(root: string, fileName: string): string {
  const path = relative(root, fileName);
  if (
    !isAbsolute(fileName) ||
    !path ||
    path.startsWith("..") ||
    isAbsolute(path) ||
    path.split(sep).includes("node_modules")
  ) {
    throw new BackendError(
      "UNSUPPORTED_TARGET",
      "Edit would modify a file outside the project",
      { reason: "outside_project", path: fileName },
    );
  }
  return path;
}

function readBytes(root: string, rel: string): Buffer {
  const path = join(root, rel);
  try {
    if (!isWithin(root, realpathSync(path)))
      throw new Error("Source is outside root");
    // O_NONBLOCK also prevents a FIFO swapped into place from blocking open.
    const fd = openSync(
      path,
      constants.O_RDONLY | constants.O_NOFOLLOW | constants.O_NONBLOCK,
    );
    try {
      if (!fstatSync(fd).isFile())
        throw new Error("Source is not a regular file");
      return readFileSync(fd);
    } finally {
      closeSync(fd);
    }
  } catch {
    throw new BackendError(
      "UNSUPPORTED_TARGET",
      "Cannot read a regular source file",
      {
        reason: "not_regular_file",
        path: rel,
      },
    );
  }
}

export function hashFile(root: string, rel: string): string {
  return baseHash(readBytes(root, rel));
}

export function baseHash(bytes: Buffer): string {
  return `sha256:${createHash("sha256").update(bytes).digest("hex")}`;
}

export function readSource(root: string, rel: string): Source {
  const bytes = readBytes(root, rel);
  try {
    const contents = new TextDecoder("utf-8", {
      fatal: true,
      ignoreBOM: true,
    }).decode(bytes);
    const bom = contents.startsWith("\uFEFF") ? "\uFEFF" : "";
    return { text: contents.slice(bom.length), bom, bytes };
  } catch {
    throw new BackendError("UNSUPPORTED_TARGET", "Source is not UTF-8", {
      reason: "not_utf8",
      path: rel,
    });
  }
}

function lineBounds(text: string): { start: number; end: number }[] {
  const lines: { start: number; end: number }[] = [];
  let start = 0;
  for (const match of text.matchAll(/\r\n|[\r\n\u2028\u2029]/g)) {
    lines.push({ start, end: match.index });
    start = match.index + match[0].length;
  }
  lines.push({ start, end: text.length });
  return lines;
}

function offsetAt(
  lines: ReturnType<typeof lineBounds>,
  { line, offset }: Location,
): number {
  const range = lines[line - 1];
  if (
    !Number.isInteger(line) ||
    !Number.isInteger(offset) ||
    !range ||
    offset < 1 ||
    offset > range.end - range.start + 1
  ) {
    throw new BackendError(
      "ENGINE_ERROR",
      "tsserver location is outside the source",
      {
        reason: "bad_location",
        line,
        offset,
      },
    );
  }
  return range.start + offset - 1;
}

export function toOffset(text: string, location: Location): number {
  return offsetAt(lineBounds(text), location);
}

export function applyEdits(text: string, edits: readonly TextEdit[]): string {
  const lines = lineBounds(text);
  const offsets = edits
    .map(({ start, end, newText }) => ({
      start: offsetAt(lines, start),
      end: offsetAt(lines, end),
      newText,
    }))
    .sort((a, b) => a.start - b.start || a.end - b.end);
  const parts: string[] = [];
  let previous: (typeof offsets)[number] | undefined;
  let position = 0;
  for (const edit of offsets) {
    const sameRange =
      previous?.start === edit.start && previous.end === edit.end;
    if (sameRange && previous?.newText === edit.newText) continue;
    if (edit.end < edit.start) {
      throw new BackendError(
        "ENGINE_ERROR",
        "tsserver edit has a reversed range",
        { reason: "bad_location" },
      );
    }
    if (sameRange || position > edit.start) {
      throw new BackendError("ENGINE_ERROR", "tsserver edits overlap", {
        reason: "overlapping_edits",
      });
    }
    parts.push(text.slice(position, edit.start), edit.newText);
    position = edit.end;
    previous = edit;
  }
  parts.push(text.slice(position));
  return parts.join("");
}

export class SourceFiles {
  private readonly sources = new Map<string, Source>();

  constructor(private readonly root: string) {}

  read(path: string): Source {
    const cached = this.sources.get(path);
    if (cached) return cached;
    const source = readSource(this.root, path);
    this.sources.set(path, source);
    return source;
  }

  buildEdits(fileEdits: ReadonlyMap<string, readonly TextEdit[]>) {
    const edits: { path: string; new_content: string }[] = [];
    const hashes: [string, string][] = [];
    for (const path of [...fileEdits.keys()].sort()) {
      const file = this.read(path);
      const editsForFile = fileEdits.get(path) ?? [];
      const contents = applyEdits(file.text, editsForFile);
      if (contents === file.text) continue;
      edits.push({ path, new_content: file.bom + contents });
      hashes.push([path, baseHash(file.bytes)]);
    }
    return { edits, base_hashes: Object.fromEntries(hashes) };
  }
}

export function assertUnchanged(
  root: string,
  paths: Iterable<string>,
  startedAtNs: bigint,
): void {
  for (const path of paths) {
    try {
      const stat = lstatSync(join(root, path), { bigint: true });
      if (
        stat.isFile() &&
        stat.mtimeNs < startedAtNs &&
        stat.ctimeNs < startedAtNs
      )
        continue;
    } catch {
      // An unreadable or vanished file cannot be validated.
    }
    throw new BackendError(
      "BACKEND_RACE",
      "Source changed while planning the edit",
      { path },
    );
  }
}

import { dirname, join, relative, resolve, sep } from "node:path";
import type { server } from "typescript";
import { SourceFiles } from "./changes.js";
import { isWithin } from "./engine.js";

type EditorConfigIndentation = {
  indentStyle?: "space" | "tab";
  indentSize?: number | "tab";
  tabWidth?: number;
};

function readText(sources: SourceFiles, path: string): string {
  try {
    return sources.read(path).text;
  } catch {
    return "";
  }
}

function inferIndentation(text: string): number | "tab" | undefined {
  let width = Infinity;
  let indented = 0;
  let tabs = 0;
  for (const line of text.split(/\r?\n/)) {
    const indent = /^[ \t]+/.exec(line)?.[0];
    const rest = line.trimStart();
    if (!indent || !rest || rest.startsWith("*")) continue;
    indented++;
    if (indent.startsWith("\t")) {
      tabs++;
    } else {
      const spaces = indent.indexOf("\t");
      width = Math.min(width, spaces === -1 ? indent.length : spaces);
    }
  }
  if (tabs > indented / 2) return "tab";
  return width >= 2 && width <= 8 ? width : undefined;
}

function globRegex(glob: string): string {
  let pattern = "";
  const tokens = /\*\*\/|\*\*|\*|\?|\{[^{}]*\}|\[[^\]]*\]|./gu;
  for (const [token] of glob.matchAll(tokens)) {
    if (token === "**/") pattern += "(?:.*/)?";
    else if (token === "**") pattern += ".*";
    else if (token === "*") pattern += "[^/]*";
    else if (token === "?") pattern += "[^/]";
    else if (token.startsWith("{") && token.endsWith("}")) {
      const alternatives = token.slice(1, -1).split(",");
      if (alternatives.length < 2) throw new Error("Unsupported glob");
      pattern += `(?:${alternatives.map(globRegex).join("|")})`;
    } else if (token.startsWith("[") && token.endsWith("]")) {
      const body = token.slice(1, -1);
      const negated = body.startsWith("!");
      const characters = negated ? body.slice(1) : body;
      if (!characters || characters.includes("\\"))
        throw new Error("Unsupported glob");
      pattern +=
        "(?!/)[" +
        (negated ? "^" : "") +
        characters.replace(/\^/g, "\\^") +
        "]";
    } else {
      if ("[]{}\\".includes(token)) throw new Error("Unsupported glob");
      pattern += token.replace(/[.+^$()|]/g, "\\$&");
    }
  }
  return pattern;
}

function matchesSection(glob: string, path: string): boolean {
  if (!glob) return false;
  try {
    const prefix = glob.includes("/") ? "" : "(?:.*/)?";
    return new RegExp(
      `^${prefix}${globRegex(glob.replace(/^\//, ""))}$`,
      "u",
    ).test(path);
  } catch {
    return false;
  }
}

function positiveInteger(value: string): number | undefined {
  const size = Number(value);
  return /^\d+$/.test(value) && Number.isSafeInteger(size) && size > 0
    ? size
    : undefined;
}

function parseEditorConfig(text: string, path: string) {
  const settings: EditorConfigIndentation = {};
  let stop = false;
  let preamble = true;
  let matches = false;
  for (const raw of text.split(/\r?\n/)) {
    const line = raw.trim();
    if (line.startsWith("[")) {
      preamble = false;
      matches = line.endsWith("]") && matchesSection(line.slice(1, -1), path);
      continue;
    }
    const property = /^([a-z_]+)\s*=\s*(\S+)$/i.exec(line);
    if (!property) continue;
    const key = property[1].toLowerCase();
    const value = property[2].toLowerCase();
    if (preamble && key === "root" && (value === "true" || value === "false"))
      stop = value === "true";
    if (!matches) continue;
    if (key === "indent_style" && (value === "tab" || value === "space")) {
      settings.indentStyle = value;
    } else if (key === "indent_size" || key === "tab_width") {
      const size = positiveInteger(value);
      if (key === "indent_size" && (size !== undefined || value === "tab"))
        settings.indentSize = size ?? "tab";
      if (key === "tab_width" && size !== undefined) settings.tabWidth = size;
    }
  }
  return { settings, stop };
}

function editorConfigOptions(root: string, from: string, sources: SourceFiles) {
  const file = resolve(root, from);
  let settings: EditorConfigIndentation = {};
  for (
    let directory = dirname(file);
    isWithin(root, directory);
    directory = dirname(directory)
  ) {
    const config = join(relative(root, directory), ".editorconfig");
    const path = relative(directory, file).split(sep).join("/");
    const { settings: current, stop } = parseEditorConfig(
      readText(sources, config),
      path,
    );
    settings = { ...current, ...settings };
    if (stop || directory === root || directory === dirname(directory)) break;
  }
  const indentSize =
    settings.indentSize === "tab" ? settings.tabWidth : settings.indentSize;
  return {
    indentSize,
    tabSize: settings.tabWidth ?? indentSize,
    convertTabsToSpaces:
      settings.indentStyle === undefined
        ? undefined
        : settings.indentStyle === "space",
  };
}

export function inferFormatOptions(
  root: string,
  from: string,
  to: string,
  existing: boolean,
  sources = new SourceFiles(root),
): server.protocol.FormatCodeSettings | undefined {
  const text = readText(sources, from);
  const indent =
    inferIndentation(text) ??
    (existing ? inferIndentation(readText(sources, to)) : undefined);
  const options: server.protocol.FormatCodeSettings = {};
  if (typeof indent === "number") {
    options.indentSize = options.tabSize = indent;
    options.convertTabsToSpaces = true;
  } else {
    const config = editorConfigOptions(root, from, sources);
    if (indent === "tab") {
      options.indentSize = config.indentSize ?? 4;
      options.tabSize = config.tabSize ?? 4;
      options.convertTabsToSpaces = false;
    } else {
      if (config.indentSize !== undefined)
        options.indentSize = config.indentSize;
      if (config.tabSize !== undefined) options.tabSize = config.tabSize;
      if (config.convertTabsToSpaces !== undefined)
        options.convertTabsToSpaces = config.convertTabsToSpaces;
    }
  }
  if (text.includes("{}") && !text.includes("{ }")) {
    return {
      ...options,
      insertSpaceAfterOpeningAndBeforeClosingEmptyBraces: false,
    };
  }
  return Object.keys(options).length ? options : undefined;
}

export function normalizeCreatedFile(content: string): string {
  const bom = content.startsWith("\uFEFF") ? "\uFEFF" : "";
  const text = content.slice(bom.length).replace(/^(?:[^\S\r\n]*\r?\n)+/, "");
  const directives =
    /^(?:[^\S\r\n]*(?:"(?:[^"\\\r\n]|\\[^\r\n])*"|'(?:[^'\\\r\n]|\\[^\r\n])*')[^\S\r\n]*;?[^\S\r\n]*\r?\n)*/.exec(
      text,
    )?.[0] ?? "";
  const rest = text.slice(directives.length);
  if (!/^import\b/.test(rest)) return bom + text;
  // The first blank line separates tsserver's generated imports from the body.
  const normalized = rest.replace(
    /(\r?\n[^\S\r\n]*\r?\n)(?:[^\S\r\n]*\r?\n)*/,
    "$1",
  );
  return bom + directives + normalized;
}

export function normalizeSourceEnding(
  original: string,
  result: string,
): string {
  const contentEnd = result.trimEnd().length;
  let newline = result.indexOf("\n", contentEnd);
  if (!original.endsWith("\n")) {
    if (contentEnd === 0) return "";
    if (newline === -1) return result;
    // Exclude the entire CRLF while keeping any spaces on the final content line.
    return result.slice(
      0,
      result[newline - 1] === "\r" ? newline - 1 : newline,
    );
  }

  const originalContentEnd = original.trimEnd().length;
  const originalBreaks =
    original.slice(originalContentEnd).match(/\n/g)?.length ?? 0;
  // The break terminating the final content line is not an empty line.
  const limit =
    originalBreaks - Number(originalContentEnd > 0) + Number(contentEnd > 0);
  if (limit === 0) return "";
  for (let count = 1; count < limit && newline !== -1; count++) {
    newline = result.indexOf("\n", newline + 1);
  }
  return newline === -1 ? result : result.slice(0, newline + 1);
}

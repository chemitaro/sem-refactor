const fs = require("node:fs");
const path = require("node:path");
const readline = require("node:readline");

const marker = process.env.SEM_REFACTOR_TEST_CONTEXTS_PIDFILE;
if (marker) fs.appendFileSync(marker, `${process.pid}\n`);
const mode = process.env.SEM_REFACTOR_TEST_CONTEXTS_MODE;
let config;
let externalProject;
const areaSpan = {
  start: { line: 4, offset: 17 },
  end: { line: 4, offset: 21 },
};

function isMainContext() {
  return config === path.join(process.cwd(), "tsconfig.json");
}

function sourceFiles(directory) {
  if (!fs.existsSync(directory)) return [];
  return fs.readdirSync(directory, { withFileTypes: true }).flatMap((entry) => {
    const file = path.join(directory, entry.name);
    if (entry.isDirectory()) return sourceFiles(file);
    return entry.isFile() && file.endsWith(".ts") ? [file] : [];
  });
}

function respond(req, fields) {
  const payload = JSON.stringify({
    seq: 0,
    type: "response",
    command: req.command,
    request_seq: req.seq,
    success: true,
    ...fields,
  }) + "\n";
  process.stdout.write(`Content-Length: ${Buffer.byteLength(payload)}\r\n\r\n${payload}`);
}

readline.createInterface({ input: process.stdin }).on("line", (line) => {
  const req = JSON.parse(line);
  switch (req.command) {
    case "exit":
      process.exit(0);
      break;
    case "configure":
      respond(req, {});
      break;
    case "openExternalProject":
      config = req.arguments.rootFiles[0].fileName;
      externalProject = req.arguments.projectFileName;
      respond(req, { body: true });
      break;
    case "projectInfo":
      if (mode === "missing" || req.arguments.projectFileName !== config) {
        respond(req, { success: false, message: "No Project" });
      } else {
        respond(req, {
          body: {
            configFileName: mode === "unexpected" ? `${config}.other` : config,
            languageServiceDisabled: mode === "disabled",
            ...(req.arguments.needFileNameList ? {
              fileNames: [
                ...sourceFiles(path.join(process.cwd(), "src")),
                ...(isMainContext()
                  ? [] : sourceFiles(path.join(process.cwd(), "test"))),
              ],
            } : {}),
          },
        });
      }
      break;
    case "synchronizeProjectList": {
      const names = [config, externalProject];
      if (mode === "mixed") names.push(path.join(process.cwd(), "extra/tsconfig.json"));
      respond(req, {
        body: names.map((projectName) => ({ info: { projectName, isInferred: false } })),
      });
      break;
    }
    case "navtree":
      respond(req, {
        body: {
          text: '"shapes"',
          kind: "module",
          kindModifiers: "",
          spans: [areaSpan],
          childItems: [{
            text: "area",
            kind: "function",
            kindModifiers: "export",
            spans: [areaSpan],
            nameSpan: areaSpan,
          }],
        },
      });
      break;
    case "rename":
      respond(req, {
        body: {
          info: { canRename: true },
          locs: [{
            file: req.arguments.file,
            locs: [{ ...areaSpan, prefixText: isMainContext() ? "" : "test_" }],
          }],
        },
      });
      break;
    case "getEditsForFileRename": {
      respond(req, {
        body: [{
          fileName: path.join(process.cwd(), "src/app.ts"),
          isNewFile: mode === "new-file",
          textChanges: [{
            start: { line: 1, offset: 1 },
            end: { line: 1, offset: 1 },
            newText: isMainContext() ? "/* main */ " : "/* test */ ",
          }],
        }],
      });
      break;
    }
    default:
      respond(req, {
        success: false,
        message: `Unrecognized JSON command: ${req.command}`,
      });
  }
});

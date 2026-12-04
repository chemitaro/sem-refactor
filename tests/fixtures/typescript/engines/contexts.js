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
const areaStatement = { start: { line: 3, offset: 1 }, end: { line: 6, offset: 2 } };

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
          childItems: req.arguments.file === path.join(process.cwd(), "src/shapes.ts") ? [{
            text: "area",
            kind: "function",
            kindModifiers: "export",
            spans: [areaStatement],
            nameSpan: areaSpan,
          }] : [],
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
    case "selectionRange":
      respond(req, {
        body: [{
          textSpan: areaSpan,
          parent: {
            textSpan: areaStatement,
            parent: {
              textSpan: { start: { line: 1, offset: 1 }, end: { line: 21, offset: 1 } },
            },
          },
        }],
      });
      break;
    case "getApplicableRefactors":
      respond(req, {
        body: mode === "not-applicable"
          ? []
          : [{ name: "Move to file", actions: [{ name: "Move to file" }] }],
      });
      break;
    case "references": {
      const refs = ["reject-diagnostics", "malformed-diagnostics"].includes(mode)
        ? ["nsall.ts", "viaall.ts"].map((name) => ({
          file: path.join(process.cwd(), "src", name),
          start: { line: 2, offset: 3 },
          end: { line: 2, offset: 7 },
          isWriteAccess: false,
        }))
        : [];
      respond(req, { body: { refs } });
      break;
    }
    case "updateOpen":
      respond(req, {});
      break;
    case "semanticDiagnosticsSync":
      if (mode === "malformed-diagnostics") {
        respond(req, { body: [{}] });
      } else {
        respond(req, {
          success: false,
          message: "Unrecognized JSON command: semanticDiagnosticsSync",
        });
      }
      break;
    case "getEditsForRefactor": {
      const fileName = req.arguments.interactiveRefactorArguments.targetFile;
      const position = fs.existsSync(fileName) ? { line: 1, offset: 1 } : { line: 0, offset: 0 };
      const body = [{
        fileName,
        isNewFile: mode === "new-file",
        textChanges: [{
          start: position, end: position,
          newText: `export const area = ${mode === "move-conflict" && !isMainContext() ? 2 : 1};\n`,
        }],
      }];
      if (mode !== "incomplete-move") {
        let sourceChanges = [{ ...areaStatement, newText: "" }];
        if (mode === "blank-line-only-move") {
          const line = fs.readFileSync(req.arguments.file, "utf8").split("\n").length;
          const eof = { line, offset: 1 };
          sourceChanges = [{ start: eof, end: eof, newText: "\n" }];
        }
        body.push({
          fileName: req.arguments.file,
          textChanges: sourceChanges,
        });
      }
      respond(req, { body: { edits: body } });
      break;
    }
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

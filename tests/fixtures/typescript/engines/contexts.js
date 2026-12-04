const fs = require("node:fs");
const path = require("node:path");
const readline = require("node:readline");

const marker = process.env.SEM_REFACTOR_TEST_CONTEXTS_PIDFILE;
if (marker) fs.appendFileSync(marker, `${process.pid}\n`);
const mode = process.env.SEM_REFACTOR_TEST_CONTEXTS_MODE;
let config;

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
          },
        });
      }
      break;
    case "getEditsForFileRename": {
      const standard = config === path.join(process.cwd(), "tsconfig.json");
      respond(req, {
        body: [{
          fileName: path.join(process.cwd(), "src/app.ts"),
          isNewFile: mode === "new-file",
          textChanges: [{
            start: { line: 1, offset: 1 },
            end: { line: 1, offset: 1 },
            newText: standard ? "/* main */ " : "/* test */ ",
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

const fs = require("node:fs");
const readline = require("node:readline");

fs.writeFileSync(
  process.env.SEM_REFACTOR_TEST_PIDFILE,
  JSON.stringify({
    pid: process.pid,
    receivedTimeout: Object.hasOwn(process.env, "SEM_REFACTOR_BACKEND_TIMEOUT_MS"),
  }),
);

readline.createInterface({ input: process.stdin }).on("line", (line) => {
  const request = JSON.parse(line);
  if (request.command === "exit") process.exit(0);
  if (request.command !== "configure") return;
  const body = JSON.stringify({
    type: "response",
    request_seq: request.seq,
    success: true,
  }) + "\n";
  process.stdout.write(`Content-Length: ${Buffer.byteLength(body)}\r\n\r\n${body}`);
});

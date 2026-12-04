const readline = require("node:readline");

readline.createInterface({ input: process.stdin }).on("line", (line) => {
  const request = JSON.parse(line);
  if (request.command === "exit") process.exit(0);
  const response = {
    type: "response",
    request_seq: request.seq,
    success: false,
    message: "Unrecognized JSON command",
  };
  const body = JSON.stringify(response) + "\n";
  process.stdout.write("Content-Length: " + Buffer.byteLength(body) + "\r\n\r\n" + body);
});

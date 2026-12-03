import http from "node:http";
import { main } from "./entry.js";

const PORT = process.env.PORT || 9000;

const server = http.createServer((req, res) => {
  res.setHeader("Content-Type", "application/json; charset=utf-8");
  if (req.method !== "POST") {
    res.statusCode = 405;
    res.end(JSON.stringify({ ok: false, error: "Only POST is supported" }));
    return;
  }
  let body = "";
  req.on("data", chunk => { body += chunk; });
  req.on("end", async () => {
    try {
      const event = body ? JSON.parse(body) : {};
      const result = await main(event);
      res.statusCode = 200;
      res.end(JSON.stringify(result));
    } catch (err) {
      res.statusCode = 500;
      res.end(JSON.stringify({ ok: false, error: err?.message || "Internal error" }));
    }
  });
});

server.listen(PORT, () => {
  console.log(`syncApprovedShows listening on port ${PORT}`);
});

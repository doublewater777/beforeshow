import http from "node:http";
import { handleGetApprovedShow } from "./entry.js";

const PORT = process.env.PORT || 9000;

const server = http.createServer(async (req, res) => {
  res.setHeader("Access-Control-Allow-Origin", "*");
  res.setHeader("Access-Control-Allow-Methods", "GET, OPTIONS");
  res.setHeader("Content-Type", "application/json; charset=utf-8");

  if (req.method === "OPTIONS") {
    res.statusCode = 204;
    res.end();
    return;
  }
  if (req.method !== "GET") {
    res.statusCode = 405;
    res.end(JSON.stringify({ ok: false, error: "Only GET is supported" }));
    return;
  }

  try {
    const url = new URL(req.url || "/", "http://localhost");
    const id = url.searchParams.get("id") ?? "";
    const result = await handleGetApprovedShow(id);
    res.setHeader("Cache-Control", result.status === 200 ? "public, max-age=300" : "no-store");
    res.statusCode = result.status;
    res.end(JSON.stringify(result.body));
  } catch (err) {
    res.statusCode = 500;
    res.end(JSON.stringify({ ok: false, error: err?.message || "Internal error" }));
  }
});

server.listen(PORT, () => {
  console.log(`getApprovedShow listening on port ${PORT}`);
});

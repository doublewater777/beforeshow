import http from "node:http";
import { handleGetApprovedShow, handleListApprovedShows } from "./entry.js";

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
    const parsedUrl = new URL(req.url || "/", "http://localhost");
    const params = Object.fromEntries(parsedUrl.searchParams.entries());
    const result = params.list === "recent"
      ? await handleListApprovedShows(params)
      : await handleGetApprovedShow(params.id ?? "");
    res.setHeader("Cache-Control", result.status === 200 ? "public, max-age=180" : "no-store");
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

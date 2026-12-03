import fs from "node:fs/promises";
import http from "node:http";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { onRequestGet as renderSharePage } from "../functions/s/[token].js";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const PUBLIC_DIR = path.resolve(__dirname, "../public");
const PACK_DIR = "/tmp/beforeshow-publish-pack";
const PORT = Number(process.env.PORT || 4399);

const MIME = {
  ".html": "text/html; charset=utf-8",
  ".js": "application/javascript; charset=utf-8",
  ".css": "text/css; charset=utf-8",
  ".json": "application/json; charset=utf-8",
  ".png": "image/png",
  ".jpg": "image/jpeg",
  ".svg": "image/svg+xml",
};

async function loadCatalogMap() {
  try {
    const raw = await fs.readFile(path.join(PUBLIC_DIR, "approvals/catalog.js"), "utf8");
    const jsonText = raw.replace(/^window\.__BS_APPROVALS_CATALOG__\s*=\s*/, "").replace(/;\s*$/, "");
    const list = JSON.parse(jsonText);
    const map = new Map();
    for (const item of list) map.set(item._id, item);
    return map;
  } catch {
    return new Map();
  }
}

async function tryServeFile(res, baseDir, relPath) {
  const safePath = path.normalize(relPath).replace(/^(\.\.(\/|\\|$))+/, "");
  let fullPath = path.join(baseDir, safePath);
  try {
    const stat = await fs.stat(fullPath);
    if (stat.isDirectory()) {
      fullPath = path.join(fullPath, "index.html");
    }
    const data = await fs.readFile(fullPath);
    const ext = path.extname(fullPath).toLowerCase();
    res.writeHead(200, { "Content-Type": MIME[ext] || "application/octet-stream" });
    res.end(data);
    return true;
  } catch {
    return false;
  }
}

const server = http.createServer(async (req, res) => {
  const rawPath = String(req.url || "/").split("?")[0];
  const pathname = decodeURIComponent(rawPath);

  if (pathname === "/") {
    res.writeHead(302, { Location: "/approvals/" });
    res.end();
    return;
  }

  if (pathname.startsWith("/poster-assets/")) {
    const sub = pathname.slice("/poster-assets/".length);
    if (await tryServeFile(res, PACK_DIR, sub)) return;
  }

  if (pathname.startsWith("/s/")) {
    const token = pathname.slice(3).split("/")[0];
    const catalogMap = await loadCatalogMap();
    const requestShim = {
      headers: {
        get(name) {
          return req.headers[String(name).toLowerCase()] || "";
        },
      },
    };
    const response = await Promise.resolve(
      renderSharePage({
        request: requestShim,
        params: { token },
        env: {},
        loadApproval: async aid => catalogMap.get(aid) || null,
      })
    );
    let html = await response.text();
    html = html.replace(/https?:\/\/[^/]+\/app-icon\.png/g, "/app-icon.png");
    html = html.replace(
      "<body>",
      '<body><a href="/approvals/" style="position:fixed;top:16px;left:16px;z-index:30;padding:7px 14px;border-radius:999px;background:rgba(255,255,255,0.12);border:1px solid rgba(255,255,255,0.2);color:#F5F1E9;font-size:13px;font-weight:600;text-decoration:none;backdrop-filter:blur(10px);">← 返回过审快报</a>'
    );
    res.writeHead(response.status || 200, { "Content-Type": "text/html; charset=utf-8" });
    res.end(html);
    return;
  }

  if (await tryServeFile(res, PUBLIC_DIR, pathname.slice(1))) return;

  res.writeHead(404, { "Content-Type": "text/plain; charset=utf-8" });
  res.end("Not Found");
});

server.listen(PORT, "127.0.0.1", () => {
  console.log(`Ready on port ${PORT}`);
});

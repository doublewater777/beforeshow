import http from "node:http";
import https from "node:https";
import { isLikelyShowApprovalTitle } from "./noiseFilter.js";
import { parseNationalQrApprovalHtml, parseShanghaiApprovalHtml } from "./scrapers.js";
import { callBailianApprovalExtractor, normalizeApprovedShow } from "./extractor.js";

const COLLECTION = "approvedShows";

function defaultHttpGetText(targetUrl, timeoutMs = 12000) {
  return new Promise((resolve, reject) => {
    const client = String(targetUrl).startsWith("https:") ? https : http;
    const req = client.get(
      targetUrl,
      { headers: { "User-Agent": "Mozilla/5.0 BeforeShowApprovalBot/1.0" } },
      res => {
        if ((res.statusCode ?? 500) >= 400) {
          res.resume();
          reject(new Error(`HTTP ${res.statusCode}`));
          return;
        }
        const chunks = [];
        res.on("data", chunk => chunks.push(chunk));
        res.on("end", () => resolve(Buffer.concat(chunks).toString("utf8")));
      }
    );
    req.setTimeout(timeoutMs, () => {
      req.destroy(new Error("HTTP timeout"));
    });
    req.on("error", reject);
  });
}

async function defaultUpsertStore(show) {
  const { default: cloudbase } = await import("@cloudbase/node-sdk");
  const app = cloudbase.init({});
  const db = app.database();
  try {
    await db.createCollection(COLLECTION);
  } catch {}
  await db.collection(COLLECTION).doc(show._id).set(show);
  return show;
}

function verifySyncAuth(event) {
  const expected = process.env.APPROVAL_SYNC_TOKEN?.trim();
  if (!expected) return true;
  if (event?.Type === "Timer" || event?.triggerName) return true;
  const headers = event?.headers ?? {};
  const auth = headers.authorization || headers.Authorization || "";
  const headerToken = headers["x-sync-token"] || headers["X-Sync-Token"] || "";
  if (headerToken === expected) return true;
  if (auth.startsWith("Bearer ") && auth.slice(7).trim() === expected) return true;
  return false;
}

export async function main(event = {}, _context = {}, options = {}) {
  if (!verifySyncAuth(event)) {
    return { ok: false, statusCode: 401, error: "unauthorized" };
  }

  const body = typeof event?.body === "string" ? JSON.parse(event.body || "{}") : (event?.body ?? event ?? {});
  const rawItems = Array.isArray(body.items) ? [...body.items] : [];
  const urlSpecs = Array.isArray(body.urls) ? body.urls : [];

  const httpGetText = options.httpGetText ?? defaultHttpGetText;
  const callExtractor = options.callExtractor ?? callBailianApprovalExtractor;
  const upsertShow = options.upsertShow ?? defaultUpsertStore;

  const skipped = [];

  for (const spec of urlSpecs) {
    const url = typeof spec === "string" ? spec : spec?.url;
    const sourceType = typeof spec === "object" ? spec?.sourceType : "shanghai";
    if (!url) continue;
    try {
      const html = await httpGetText(url);
      const parsed = sourceType === "national_qr"
        ? parseNationalQrApprovalHtml(html, url)
        : parseShanghaiApprovalHtml(html, url);
      rawItems.push(parsed);
    } catch (err) {
      skipped.push({ reason: "crawl_failed", url, message: err?.message || "crawl error" });
    }
  }

  const saved = [];

  for (const item of rawItems) {
    const titleHint = item.rawTitle || item.title || "";
    if (titleHint && !isLikelyShowApprovalTitle(titleHint)) {
      skipped.push({ reason: "noise_title", title: titleHint });
      continue;
    }
    const extracted = item.extracted ?? await callExtractor({ plainText: item.plainText });
    const normalized = normalizeApprovedShow(extracted, item);
    if (!normalized.isWorthPublishing) {
      skipped.push({ reason: "not_worth_publishing", id: normalized._id });
      continue;
    }
    await upsertShow(normalized);
    saved.push(normalized);
  }

  return {
    ok: true,
    savedCount: saved.length,
    skippedCount: skipped.length,
    savedIds: saved.map(s => s._id),
    skipped,
  };
}

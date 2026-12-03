import http from "node:http";
import https from "node:https";
import { isLikelyShowApprovalTitle } from "./noiseFilter.js";
import {
  DEFAULT_GOV_WATCHLIST,
  isOfficialGovCnUrl,
  parseBeijingListHtml,
  parseNationalQrApprovalHtml,
  parseProvincialTableHtml,
  parseShanghaiApprovalHtml,
} from "./scrapers.js";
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
  if (event?.Type === "Timer" || event?.triggerName || event?.TriggerName) return true;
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

  const isTimerTrigger = Boolean(event?.Type === "Timer" || event?.triggerName || event?.TriggerName);
  const body = typeof event?.body === "string" ? JSON.parse(event.body || "{}") : (event?.body ?? event ?? {});
  const directShows = Array.isArray(body.directShows) ? body.directShows : [];
  const rawItems = Array.isArray(body.items) ? [...body.items] : [];
  const requestedUrls = Array.isArray(body.urls) ? body.urls : [];
  const urlSpecs = requestedUrls.length > 0
    ? requestedUrls
    : ((isTimerTrigger || body.useDefaultWatchlist) && rawItems.length === 0 && directShows.length === 0
      ? DEFAULT_GOV_WATCHLIST
      : []);

  const httpGetText = options.httpGetText ?? defaultHttpGetText;
  const callExtractor = options.callExtractor ?? callBailianApprovalExtractor;
  const upsertShow = options.upsertShow ?? defaultUpsertStore;

  const skipped = [];
  const saved = [];

  for (const rawShow of directShows) {
    const srcUrl = rawShow?.approvalSourceURL || rawShow?.sourceUrl || "";
    if (!isOfficialGovCnUrl(srcUrl)) {
      skipped.push({ reason: "non_gov_domain", id: rawShow?._id || null, url: srcUrl });
      continue;
    }
    const normalized = normalizeApprovedShow(rawShow, {
      cityHint: rawShow.city,
      sourcePlatform: rawShow.approvalSourcePlatform,
      sourceUrl: srcUrl,
      approvalNoHint: rawShow.approvalNo,
      approvalDateHint: rawShow.approvalDate,
    });
    await upsertShow(normalized);
    saved.push(normalized);
  }

  for (const spec of urlSpecs) {
    const url = typeof spec === "string" ? spec : spec?.url;
    const sourceType = typeof spec === "object" ? (spec?.sourceType || "shanghai") : "shanghai";
    if (!url) continue;
    if (!isOfficialGovCnUrl(url)) {
      skipped.push({ reason: "non_gov_domain", url });
      continue;
    }
    try {
      const html = await httpGetText(url);
      if (sourceType === "national_qr") {
        rawItems.push(parseNationalQrApprovalHtml(html, url));
      } else if (sourceType === "provincial_table") {
        const rows = parseProvincialTableHtml(html, {
          cityHint: spec?.cityHint || "",
          sourcePlatform: spec?.sourcePlatform || "文化和旅游局",
          sourceUrl: url,
        });
        rawItems.push(...rows.slice(0, 15));
      } else if (sourceType === "beijing_list") {
        const links = parseBeijingListHtml(html, url);
        for (const entry of links.slice(0, 10)) {
          if (!isOfficialGovCnUrl(entry.url)) continue;
          rawItems.push({
            cityHint: "北京",
            sourcePlatform: "北京市文化和旅游局",
            sourceUrl: entry.url,
            rawTitle: entry.title,
            plainText: entry.title,
          });
        }
      } else {
        rawItems.push(parseShanghaiApprovalHtml(html, url));
      }
    } catch (err) {
      skipped.push({ reason: "crawl_failed", url, message: err?.message || "crawl error" });
    }
  }

  for (const item of rawItems) {
    const srcUrl = item.sourceUrl || item.extracted?.approvalSourceURL || "";
    if (srcUrl && !isOfficialGovCnUrl(srcUrl)) {
      skipped.push({ reason: "non_gov_domain", url: srcUrl });
      continue;
    }
    const titleHint = item.rawTitle || item.title || "";
    if (titleHint && !isLikelyShowApprovalTitle(titleHint)) {
      skipped.push({ reason: "noise_title", title: titleHint });
      continue;
    }
    try {
      const extracted = item.extracted ?? await callExtractor({ plainText: item.plainText });
      const normalized = normalizeApprovedShow(extracted, item);
      if (!normalized.isWorthPublishing) {
        skipped.push({ reason: "not_worth_publishing", id: normalized._id });
        continue;
      }
      await upsertShow(normalized);
      saved.push(normalized);
    } catch (err) {
      skipped.push({ reason: "extract_failed", title: titleHint, message: err?.message || "extract error" });
    }
  }

  return {
    ok: true,
    trigger: isTimerTrigger ? "timer" : "manual",
    savedCount: saved.length,
    skippedCount: skipped.length,
    savedIds: saved.map(s => s._id),
    skipped,
  };
}

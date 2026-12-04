#!/usr/bin/env node
// Selects the next unpublished (showId, persona) social post for BeforeShow ("开场前"),
// renders 1080x1440 3:4 anti-QR posters, and outputs ready-to-post Xiaohongshu & Weibo payloads.
//
// Usage:
//   node scripts/select-next-xhs-post.mjs [--show <id>] [--persona lineup|guide|ticket|stage|photo|postshow]
//   node scripts/select-next-xhs-post.mjs --mark-posted --show <id> --persona <persona> [--note-id <xhsNoteId>]

import { existsSync } from "node:fs";
import fs from "node:fs/promises";
import os from "node:os";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { GOV_APPROVED_SHOWS } from "./data/gov-approved-shows.mjs";
import { loadArtistArtworkCache } from "./poster-renderer/fetchArtistArtwork.mjs";
import {
  generatePersonaCopyPacks,
  generateSocialCopyPack,
  XHS_AUDIENCE_PERSONAS,
  xhsTitleUnits,
} from "./poster-renderer/copywriter.mjs";
import { renderApprovedShowPosters } from "./poster-renderer/renderPoster.mjs";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const CRAWLED_DATA_PATH = path.join(__dirname, "data/gov-crawled-shows.json");

const SHARED_LOCAL_SHARE = "/Users/yangpan/.local/share";
const DEFAULT_STATE_ROOT = existsSync(SHARED_LOCAL_SHARE)
  ? path.join(SHARED_LOCAL_SHARE, "beforeshow-social")
  : path.join(os.homedir(), ".beforeshow-xhs");

const STATE_ROOT = process.env.BEFORESHOW_XHS_HOME || DEFAULT_STATE_ROOT;
const LEDGER_PATH = path.join(STATE_ROOT, "publish-ledger.json");
const STAGING_DIR = path.join(STATE_ROOT, "staging");

const PRIORITY_ARTISTS = [
  "周杰伦", "刘德华", "孙燕姿", "五月天", "蔡依林", "任贤齐", "王嘉尔",
  "汪苏泷", "李荣浩", "谢霆锋", "王力宏", "张震岳", "告五人", "动力火车",
  "周传雄", "周兴哲", "马思唯", "王源", "庾澄庆", "王若琳", "曾轶可",
];

function shanghaiDateOffset(daysOffset = 0) {
  const now = new Date(Date.now() + daysOffset * 86400000);
  return new Intl.DateTimeFormat("en-CA", {
    timeZone: "Asia/Shanghai",
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
  }).format(now);
}

async function readLedger() {
  try {
    const parsed = JSON.parse(await fs.readFile(LEDGER_PATH, "utf8"));
    return Array.isArray(parsed.history) ? parsed : { history: [] };
  } catch {
    return { history: [] };
  }
}

async function writeLedger(ledger) {
  await fs.mkdir(STATE_ROOT, { recursive: true });
  await fs.writeFile(LEDGER_PATH, JSON.stringify(ledger, null, 2) + "\n", "utf8");
}

function scoreShow(show, today) {
  let score = 0;
  if ((show.setlist?.length || 0) > 0) score += 50;
  if (show.approvalType === "amendment") score += 30;
  const artistStr = (show.artists || []).map(a => a.name).join(" ") + " " + show.name;
  if (PRIORITY_ARTISTS.some(name => artistStr.includes(name))) score += 40;
  if (show.date >= today) {
    const daysAway = Math.max(0, Math.round((Date.parse(show.date) - Date.parse(today)) / 86400000));
    score += Math.max(0, 30 - Math.min(30, daysAway));
  }
  return score;
}

export function selectNextCandidate(shows, ledger, { forcedShowId = null, forcedPersona = null } = {}) {
  const today = shanghaiDateOffset(0);
  const yesterday = shanghaiDateOffset(-1);
  const postedKeys = new Set(ledger.history.map(item => `${item.showId}:${item.persona}`));
  const postedTodayShows = new Set(
    ledger.history.filter(item => String(item.publishedAt || "").startsWith(today)).map(item => item.showId)
  );

  if (forcedShowId) {
    const found = shows.find(s => s._id === forcedShowId);
    if (!found) throw new Error(`Show ID not found: ${forcedShowId}`);
    const persona = forcedPersona || ((found.setlist?.length || 0) > 0 ? "lineup" : "ticket");
    return { show: found, persona, reason: "manual_override" };
  }

  // Priority 1: Yesterday's ended flagship show (major tour or disclosed setlist) -> post-show recap
  const endedYesterday = shows
    .filter(s => {
      if ((s.endDate || s.date) !== yesterday || postedKeys.has(`${s._id}:postshow`)) return false;
      const artistStr = (s.artists || []).map(a => a.name).join(" ") + " " + s.name;
      return (s.setlist?.length || 0) > 0 || PRIORITY_ARTISTS.some(name => artistStr.includes(name));
    })
    .sort((a, b) => scoreShow(b, today) - scoreShow(a, today));
  if (endedYesterday.length > 0) {
    return { show: endedYesterday[0], persona: "postshow", reason: "postshow_continuity" };
  }

  // Priority 2: Upcoming shows, rotating across the 5 audience personas
  const upcoming = shows
    .filter(s => (s.endDate || s.date) >= today)
    .sort((a, b) => scoreShow(b, today) - scoreShow(a, today) || a.date.localeCompare(b.date));

  const personaOrder = forcedPersona ? [forcedPersona] : XHS_AUDIENCE_PERSONAS.map(p => p.id);

  for (const persona of personaOrder) {
    for (const show of upcoming) {
      if (postedTodayShows.has(show._id)) continue;
      if (persona === "lineup" && (show.setlist?.length || 0) === 0 && show.eventCategory !== "festival") continue;
      if (!postedKeys.has(`${show._id}:${persona}`)) {
        return { show, persona, reason: `scheduled_${persona}` };
      }
    }
  }

  for (const show of upcoming) {
    for (const persona of personaOrder) {
      if (!postedKeys.has(`${show._id}:${persona}`)) {
        return { show, persona, reason: `fallback_${persona}` };
      }
    }
  }

  return null;
}

async function loadAllApprovedShows() {
  let crawled = [];
  try {
    const raw = JSON.parse(await fs.readFile(CRAWLED_DATA_PATH, "utf8"));
    if (Array.isArray(raw?.shows)) crawled = raw.shows;
  } catch {}

  const artworkCache = await loadArtistArtworkCache();
  const merged = [];
  const seenIds = new Set();
  const seenCityDateArtist = new Set();

  for (const item of [...GOV_APPROVED_SHOWS, ...crawled]) {
    if (!item?._id || seenIds.has(item._id)) continue;
    const primaryArtist = item.artists?.[0]?.name?.trim() || "";
    const artistKey = primaryArtist ? `${item.city}|${item.date}|${primaryArtist.toLowerCase()}` : "";
    if (artistKey && seenCityDateArtist.has(artistKey)) continue;

    seenIds.add(item._id);
    if (artistKey) seenCityDateArtist.add(artistKey);
    const artworkEntry = primaryArtist ? artworkCache[primaryArtist] : null;
    const artistAvatarURL =
      item.artistAvatarURL ||
      (typeof artworkEntry?.photoURL === "string" && /^https?:\/\//i.test(artworkEntry.photoURL)
        ? artworkEntry.photoURL
        : null);
    merged.push({ ...item, artistAvatarURL });
  }
  return merged;
}

const isMain = process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url);
if (isMain) {
  const args = process.argv.slice(2);
  const getOpt = flag => {
    const idx = args.indexOf(flag);
    return idx !== -1 && args[idx + 1] ? args[idx + 1] : null;
  };
  const forcedShowId = getOpt("--show");
  const forcedPersona = getOpt("--persona");
  const noteId = getOpt("--note-id");

  const ledger = await readLedger();

  if (args.includes("--mark-posted")) {
    if (!forcedShowId || !forcedPersona) {
      console.error("Usage: --mark-posted --show <id> --persona <persona> [--note-id <id>]");
      process.exit(1);
    }
    ledger.history.push({
      showId: forcedShowId,
      persona: forcedPersona,
      noteId: noteId || null,
      publishedAt: new Date().toISOString(),
    });
    await writeLedger(ledger);
    console.log(JSON.stringify({ ok: true, ledgerPath: LEDGER_PATH, recorded: ledger.history.at(-1), totalPosted: ledger.history.length }, null, 2));
    process.exit(0);
  }

  const allShows = await loadAllApprovedShows();
  const candidate = selectNextCandidate(allShows, ledger, { forcedShowId, forcedPersona });
  if (!candidate) {
    console.log(JSON.stringify({ ok: false, reason: "queue_exhausted", ledgerPath: LEDGER_PATH }, null, 2));
    process.exit(0);
  }

  const { show: rawShow, persona, reason } = candidate;
  const toUnix = (dateStr, timeStr = "00:00") => {
    const safeTime = /^\d{2}:\d{2}$/.test(timeStr || "") ? timeStr : "19:30";
    return Math.floor(Date.parse(`${dateStr}T${safeTime}:00+08:00`) / 1000);
  };
  const show = {
    ...rawShow,
    startDayUnix: toUnix(rawShow.date, "00:00"),
    startTimeUnix: toUnix(rawShow.date, rawShow.startTime || "19:30"),
    endDayUnix: rawShow.endDate ? toUnix(rawShow.endDate, "00:00") : null,
  };

  const outDir = path.join(STAGING_DIR, `${show._id}-${persona}`);
  await fs.rm(outDir, { recursive: true, force: true });
  await fs.mkdir(outDir, { recursive: true });

  const [rendered] = await renderApprovedShowPosters(show, { outputDir: outDir, mode: "xhs" });
  const packs = generatePersonaCopyPacks(show);
  const socialPack = generateSocialCopyPack(show);
  const selectedCopy = packs[persona] || packs.lineup;

  if (xhsTitleUnits(selectedCopy.title) > 20) {
    throw new Error(`Title exceeds 20 XHS units: ${selectedCopy.title}`);
  }

  const bodyFilePath = path.join(outDir, "body.txt");
  const commentFilePath = path.join(outDir, "pinned-comment.txt");
  const weiboFilePath = path.join(outDir, "weibo.txt");
  await fs.writeFile(bodyFilePath, selectedCopy.body, "utf8");
  await fs.writeFile(commentFilePath, selectedCopy.pinnedComment, "utf8");
  await fs.writeFile(weiboFilePath, socialPack.weibo.text, "utf8");

  console.log(
    JSON.stringify(
      {
        ok: true,
        reason,
        ledgerPath: LEDGER_PATH,
        showId: show._id,
        showName: show.name,
        city: show.city,
        date: show.date,
        approvalNo: show.approvalNo,
        shareUrl: socialPack.shareUrl,
        persona,
        personaLabel: selectedCopy.personaLabel,
        title: selectedCopy.title,
        body: selectedCopy.body,
        bodyFilePath,
        pinnedComment: selectedCopy.pinnedComment,
        commentFilePath,
        weiboText: socialPack.weibo.text,
        weiboFilePath,
        imageFiles: rendered.files,
      },
      null,
      2
    )
  );
}

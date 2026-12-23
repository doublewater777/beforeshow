#!/usr/bin/env node
// Generates collector-grade, complete-lyrics concert PDFs ("大型演唱会完整大字歌词本")
// plus 3:4 Xiaohongshu lead setlist poster (with exact /P page numbers) and product preview PNGs.
//
// Features:
// - Dual-source lyrics fetcher (QQ Music + LRCLIB) with strict completeness checks (fails or flags missing songs)
// - Clean LRC parser: strips timestamps & studio credits, preserves 词/曲 credits and full lyrics
// - Automatic 1-page / 2-page smart pagination with large readable typography (29-31px on 1080x1440)
// - Dynamic /P3, /P4-5 page numbering guaranteed 100% synced between Setlist Poster, PDF TOC, and Lyric Pages
// - Tasteful final page featuring BeforeShow (开场前) iOS App for high-intent secondary conversion

import { existsSync } from "node:fs";
import fs from "node:fs/promises";
import { createRequire } from "node:module";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { escapeHtml } from "./slides-renderer.mjs";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const REPO_ROOT = path.resolve(__dirname, "../..");
const require = createRequire(path.join(REPO_ROOT, "package.json"));
const DEFAULT_CHROME_PATH = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome";

const sleep = ms => new Promise(resolve => setTimeout(resolve, ms));

export function decodeHtmlEntities(str) {
  return String(str || "")
    .replace(/&apos;/g, "'")
    .replace(/&#39;/g, "'")
    .replace(/&quot;/g, '"')
    .replace(/&amp;/g, "&")
    .replace(/&lt;/g, "<")
    .replace(/&gt;/g, ">")
    .replace(/&nbsp;/g, " ");
}

const CREDIT_ROLE_RE =
  /^(?:作?词|中文词|原词曲?|原?作?曲|原?编曲|弦乐编[写配曲]?|制作人?|联合制作|音乐制作|制作统筹|统筹执行|统筹|配唱|和声|合声|和音|合音|伴唱|原唱|人声|声乐|童声|女声|男声|口哨|电?木?吉他|贝斯|贝司|鼓|钢琴|键盘|弦乐|管弦|乐队|乐团|小提琴|中提琴|大提琴|笛子|笛箫|箫|古筝|二胡|高胡|唢呐|琵琶|口琴|萨克斯|小号|长号|打击乐|都塔尔|录音|混音|母带|音响|音频|乐器|器乐|后期|总监制|监制|总顾问|顾问|创意顾问|音乐版权顾问|总策划|策划|项目策划|企划|出品人?|发行|宣发|宣传|推广|版权|鸣谢|特别鸣谢|音乐总监|工作室|工作团队|主题歌音乐专辑工作团队|负责人|协作|翻译|平面摄影师?|摄影|视觉|封面|设计|文案|项目|艺人统筹|指导|戏腔指导|弦乐指导|OP|SP|Program|Lyrics|Composed|Arranged|Produced|Vocal|Guitar|Bass|Drum|Piano|Strings|Mixing|Mastering|Recording|Engineer|Studio|Chorus|Backing|Orchestra)[^：:\n]{0,56}[：:]/i;

const DIALOGUE_SPEAKER_RE = /^(?:男|女|合|旁白|国王|勇者|巨龙|公主|少年|少女|戏腔|戏曲念白)[：:]/;

const INTRO_SUBTITLE_RE =
  /^(?:《[^》]{1,24}》|[（(].*(?:原创|盗版必究|版权|主题曲|插曲|片尾曲|片头曲).*?[)）]|.{0,22}(?:主题曲|插曲|片尾曲|片头曲|推广曲|宣传曲|印象曲|概念曲|先行曲|影视原声|OST)[\)）]?)$/i;

export function cleanLrcToLyrics(rawLrc, songTitle = "", artistName = "") {
  const decoded = decodeHtmlEntities(rawLrc || "");
  const rawLines = decoded.split(/\r?\n/);

  let lyricist = "";
  let composer = "";
  const bodyLines = [];
  const normTitle = String(songTitle || "").toLowerCase().replace(/\s+/g, "");

  for (let i = 0; i < rawLines.length; i += 1) {
    let line = rawLines[i].trim();
    if (!line) continue;
    // Skip LRC metadata headers like [ti:...], [ar:...], [al:...], [by:...], [offset:...]
    if (/^\[(ti|ar|al|by|offset|re|ve|kana|t_time):/i.test(line)) continue;
    // Strip all leading timestamps [00:12.34]
    line = line.replace(/^(\[\d{1,2}:\d{2}(?:[.:]\d{1,3})?\])+\s*/g, "").trim();
    if (!line) continue;
    // Skip pure divider/watermark lines
    if (/^(纯音乐|此歌曲为没有填词|腾讯享有本翻译|QQ音乐|网易云音乐|未经著作权人|版权所有|未经许可)/.test(line)) continue;
    if (line === "//" || line === "-") continue;

    // Extract lyricist / composer
    if (/^(?:中文|原)?作?词(?:\s*Lyrics(?:\s*by)?)?[：:]/i.test(line)) {
      const val = line.replace(/^[^：:]+[：:]\s*/, "").trim();
      if (val && !lyricist) lyricist = val;
      continue;
    }
    if (/^(?:原)?作?曲(?:\s*Composed(?:\s*by)?)?[：:]/i.test(line)) {
      const val = line.replace(/^[^：:]+[：:]\s*/, "").trim();
      if (val && !composer) composer = val;
      continue;
    }

    // Before lyrics actually begin, strip title/artist banners, OST subtitles, and ANY "Role：" credit line
    if (bodyLines.length === 0) {
      const normLine = line.toLowerCase().replace(/\s+/g, "");
      if (
        (normTitle && normLine.startsWith(normTitle) && /[-—–]/.test(line)) ||
        (artistName && line.includes(artistName) && /[-—–]/.test(line) && line.length < 52)
      ) {
        continue;
      }
      if (INTRO_SUBTITLE_RE.test(line)) continue;
      if (/^[^：:\n]{1,64}[：:]/.test(line) && !DIALOGUE_SPEAKER_RE.test(line)) {
        continue;
      }
    }

    // Strip studio production credits anywhere in the file
    if (CREDIT_ROLE_RE.test(line)) continue;

    bodyLines.push(line);
  }

  // Strip any trailing credit block at the end of lyrics (e.g., OP/SP/监制/工作室：...)
  while (
    bodyLines.length > 0 &&
    /^[^：:\n]{1,28}[：:]/.test(bodyLines[bodyLines.length - 1]) &&
    !DIALOGUE_SPEAKER_RE.test(bodyLines[bodyLines.length - 1])
  ) {
    bodyLines.pop();
  }

  return {
    lyricist,
    composer,
    lines: bodyLines,
  };
}

async function fetchFromQQMusic(title, artistAliases) {
  const norm = s => String(s || "").toLowerCase().replace(/[\s()（）\-_·'’]/g, "");
  const aliasNorms = artistAliases.map(norm);
  const titleNorm = norm(title);
  const queries = [`${title} ${artistAliases[0] || ""}`.trim(), title].filter(
    (q, idx, arr) => q && arr.indexOf(q) === idx
  );

  for (const query of queries) {
    try {
      const searchUrl = `https://c.y.qq.com/soso/fcgi-bin/client_search_cp?p=1&n=8&w=${encodeURIComponent(query)}&format=json`;
      const searchData = await fetch(searchUrl, {
        headers: { "User-Agent": "Mozilla/5.0", Referer: "https://y.qq.com/" },
      }).then(r => r.json());

      const candidates = (searchData?.data?.song?.list || []).filter(song => {
        const sNorm = norm(song?.songname || "");
        if (!sNorm || !titleNorm) return false;
        return sNorm.includes(titleNorm) || (titleNorm.length >= 2 && titleNorm.includes(sNorm));
      });
      const wantsMedley = /[+＋]|串烧|medley/i.test(title);
      // Prefer non-medley, non-instrumental, exact artist match, exact title match
      const ranked = [...candidates].sort((a, b) => {
        const aName = a.songname || "";
        const bName = b.songname || "";
        const aMedley = !wantsMedley && /[+＋]|串烧|medley/i.test(aName) ? 1 : 0;
        const bMedley = !wantsMedley && /[+＋]|串烧|medley/i.test(bName) ? 1 : 0;
        if (aMedley !== bMedley) return aMedley - bMedley;

        const aInst = /(伴奏|纯音乐|instrumental|dj版|和声伴奏)/i.test(aName) ? 1 : 0;
        const bInst = /(伴奏|纯音乐|instrumental|dj版|和声伴奏)/i.test(bName) ? 1 : 0;
        if (aInst !== bInst) return aInst - bInst;

        const aArtists = (a.singer || []).map(s => norm(s.name)).join(" ");
        const bArtists = (b.singer || []).map(s => norm(s.name)).join(" ");
        const aMatch = aliasNorms.some(al => aArtists.includes(al)) ? 1 : 0;
        const bMatch = aliasNorms.some(al => bArtists.includes(al)) ? 1 : 0;
        if (bMatch !== aMatch) return bMatch - aMatch;

        const aTitleExact = norm(aName) === titleNorm ? 1 : 0;
        const bTitleExact = norm(bName) === titleNorm ? 1 : 0;
        if (bTitleExact !== aTitleExact) return bTitleExact - aTitleExact;

        const aLive = /\(live\)|（live）|现场/i.test(aName) ? 1 : 0;
        const bLive = /\(live\)|（live）|现场/i.test(bName) ? 1 : 0;
        return aLive - bLive;
      });

      for (const song of ranked.slice(0, 5)) {
        if (!song?.songmid) continue;
        if (!wantsMedley && /[+＋]|串烧|medley/i.test(song.songname || "")) continue;
        const lrcUrl = `https://c.y.qq.com/lyric/fcgi-bin/fcg_query_lyric_new.fcg?songmid=${song.songmid}&format=json&nobase64=1`;
        const lrcData = await fetch(lrcUrl, {
          headers: { "User-Agent": "Mozilla/5.0", Referer: "https://y.qq.com/" },
        }).then(r => r.json());
        if (!lrcData?.lyric) continue;
        const parsed = cleanLrcToLyrics(lrcData.lyric, title, artistAliases[0]);
        if (parsed.lines.length >= 8) {
          return { source: "qq", matchedTitle: song.songname, ...parsed };
        }
      }
    } catch {
      // try next query or fallback to LRCLIB
    }
  }
  return null;
}

async function fetchFromLrclib(title, artistAliases) {
  const norm = s => String(s || "").toLowerCase().replace(/[\s()（）\-_·'’]/g, "");
  const aliasNorms = artistAliases.map(norm);
  const queries = [
    `track_name=${encodeURIComponent(title)}&artist_name=${encodeURIComponent(artistAliases[0] || "")}`,
    `track_name=${encodeURIComponent(title)}`,
    `q=${encodeURIComponent(`${title} ${artistAliases[0] || ""}`)}`,
  ];

  for (const qs of queries) {
    try {
      const resp = await fetch(`https://lrclib.net/api/search?${qs}`, {
        headers: { "User-Agent": "BeforeShow/1.0" },
      });
      if (!resp.ok) {
        await sleep(200);
        continue;
      }
      const arr = await resp.json();
      if (!Array.isArray(arr) || arr.length === 0) continue;

      const withLyrics = arr.filter(x => (x.plainLyrics || x.syncedLyrics)?.trim().length > 80);
      const hit =
        withLyrics.find(x => aliasNorms.some(a => norm(x.artistName).includes(a))) ||
        withLyrics.find(x => norm(x.trackName).includes(norm(title).slice(0, 4)));

      if (hit) {
        const parsed = cleanLrcToLyrics(hit.plainLyrics || hit.syncedLyrics, title, artistAliases[0]);
        if (parsed.lines.length >= 8) {
          return { source: "lrclib", matchedTitle: hit.trackName, ...parsed };
        }
      }
    } catch {
      // continue
    }
    await sleep(150);
  }
  return null;
}

export async function fetchCompleteSongLyrics(song, artistAliases = []) {
  const title = typeof song === "string" ? song : song.searchTitle || song.title;
  const aliases = typeof song === "object" && song.artistAliases ? song.artistAliases : artistAliases;

  // QQ Music first for clean Simplified Chinese lyrics + exact official versions, LRCLIB as fallback
  const qq = await fetchFromQQMusic(title, aliases);
  if (qq) return qq;
  await sleep(150);
  const lrc = await fetchFromLrclib(title, aliases);
  if (lrc) return lrc;
  return null;
}

export function estimateVisualLineCount(line, charsPerLine = 28) {
  const text = String(line || "");
  let weight = 0;
  for (const ch of text) {
    weight += ch.charCodeAt(0) > 127 ? 1 : 0.54;
  }
  return Math.max(1, Math.ceil(weight / charsPerLine));
}

export function paginateSongLines(lines, maxVisualLinesPerPage = 21) {
  if (!Array.isArray(lines) || lines.length === 0) return [[]];
  const weights = lines.map(l => estimateVisualLineCount(l));
  const totalWeight = weights.reduce((a, b) => a + b, 0);
  if (totalWeight <= maxVisualLinesPerPage) return [lines];

  const pageCount = Math.ceil(totalWeight / maxVisualLinesPerPage);
  const targetPerPage = Math.ceil(totalWeight / pageCount);

  const chunks = [];
  let current = [];
  let currentWeight = 0;

  for (let i = 0; i < lines.length; i += 1) {
    const w = weights[i];
    const remainingPages = pageCount - chunks.length;
    if (
      current.length > 0 &&
      (currentWeight + w > maxVisualLinesPerPage ||
        (remainingPages > 1 && currentWeight >= targetPerPage))
    ) {
      chunks.push(current);
      current = [];
      currentWeight = 0;
    }
    current.push(lines[i]);
    currentWeight += w;
  }
  if (current.length > 0) chunks.push(current);
  return chunks;
}

export function formatPageSpan(startPage, endPage) {
  return startPage === endPage ? `/P${startPage}` : `/P${startPage}-${endPage}`;
}

function buildBookCss(theme) {
  return `
    @page { size: 1080px 1440px; margin: 0; }
    * { box-sizing: border-box; margin: 0; padding: 0; }
    html, body {
      background: ${theme.bgBottom};
      color: #F6F2EA;
      font-family: "PingFang SC", "Hiragino Sans GB", -apple-system, BlinkMacSystemFont, sans-serif;
      -webkit-font-smoothing: antialiased;
      -webkit-print-color-adjust: exact;
      print-color-adjust: exact;
    }
    .page {
      position: relative;
      width: 1080px;
      height: 1440px;
      overflow: hidden;
      page-break-after: always;
      break-after: page;
      background:
        radial-gradient(ellipse 92% 45% at 50% -6%, ${theme.glowTop}, transparent 68%),
        radial-gradient(ellipse 70% 48% at 88% 92%, ${theme.glowBottom}, transparent 66%),
        linear-gradient(180deg, ${theme.bgTop} 0%, ${theme.bgBottom} 100%);
      padding: 58px 64px 52px;
      display: flex;
      flex-direction: column;
    }
    .page:last-child { page-break-after: auto; break-after: auto; }
    .serif { font-family: "Songti SC", "STSong", Georgia, serif; }
    .mono { font-family: "SF Mono", Menlo, monospace; }
    .topbar {
      display: flex;
      justify-content: space-between;
      align-items: center;
      padding-bottom: 18px;
      border-bottom: 1px solid rgba(246, 242, 234, 0.14);
      margin-bottom: 28px;
    }
    .kicker {
      display: flex;
      align-items: center;
      gap: 10px;
      font-size: 20px;
      font-weight: 700;
      letter-spacing: 2px;
      color: ${theme.accent};
    }
    .kicker .dot {
      width: 9px;
      height: 9px;
      border-radius: 999px;
      background: ${theme.accent};
      box-shadow: 0 0 10px ${theme.accent};
    }
    .pnum {
      font-family: "SF Mono", Menlo, monospace;
      font-size: 20px;
      font-weight: 600;
      letter-spacing: 2px;
      color: rgba(246, 242, 234, 0.56);
    }
    .card {
      background: rgba(255, 255, 255, 0.045);
      border: 1px solid rgba(246, 242, 234, 0.12);
      border-radius: 24px;
    }
    .card-accent {
      background: linear-gradient(135deg, ${theme.cardTint} 0%, rgba(255, 255, 255, 0.03) 100%);
      border: 1px solid ${theme.cardBorder};
      border-radius: 24px;
    }
    .badge {
      display: inline-flex;
      align-items: center;
      padding: 5px 14px;
      border-radius: 999px;
      background: ${theme.badgeBg};
      border: 1px solid ${theme.cardBorder};
      color: ${theme.accent};
      font-size: 18px;
      font-weight: 700;
      letter-spacing: 0.8px;
    }
    .footer {
      margin-top: auto;
      padding-top: 18px;
      border-top: 1px solid rgba(246, 242, 234, 0.12);
      display: flex;
      justify-content: space-between;
      align-items: center;
      font-size: 19px;
      color: rgba(246, 242, 234, 0.56);
    }
    .brand-tag {
      display: inline-block;
      padding: 3px 11px;
      border-radius: 8px;
      background: ${theme.badgeBg};
      border: 1px solid ${theme.cardBorder};
      color: ${theme.accent};
      font-size: 17px;
      font-weight: 700;
      margin-right: 8px;
    }
  `;
}

function buildWebReaderHtml({ concert, resolvedParts, totalPages, totalLyricSongs, pdfFileName }) {
  const theme = concert.theme;
  const allSongs = resolvedParts.flatMap(p =>
    p.songs
      .filter(s => !s.specialOnly)
      .map(s => ({
        partId: p.id,
        partTitle: p.title,
        seq: s.seq,
        title: s.title,
        tag: s.tag || "",
        lyricist: s.lyricist || "",
        composer: s.composer || "",
        pageSpan: s.pageSpan,
        lines: s.chunks.flat(),
      }))
  );

  const tocHtml = resolvedParts
    .map(
      part => `
      <section class="toc-part">
        <div class="toc-part-head">
          <span class="serif part-id">${escapeHtml(part.id)}</span>
          <span class="part-title">${escapeHtml(part.title)}</span>
        </div>
        <div class="toc-list">
          ${part.songs
            .map(s => {
              if (s.specialOnly) {
                return `
                  <div class="toc-row special">
                    <span class="seq">${String(s.seq).padStart(2, "0")}.</span>
                    <span class="name">${escapeHtml(s.title)}</span>
                    <span class="note">${escapeHtml(s.note || "以现场为准")}</span>
                  </div>
                `;
              }
              return `
                <a class="toc-row" href="#song-${s.seq}" data-song-title="${escapeHtml(s.title.toLowerCase())}">
                  <span class="seq">${String(s.seq).padStart(2, "0")}.</span>
                  <span class="name">${escapeHtml(s.title)}${s.tag ? `<span class="pill">${escapeHtml(s.tag)}</span>` : ""}</span>
                  <span class="span">${escapeHtml(s.pageSpan)}</span>
                </a>
              `;
            })
            .join("")}
        </div>
      </section>
    `
    )
    .join("");

  const songsHtml = allSongs
    .map(song => {
      const credits = [
        song.lyricist ? `词：${song.lyricist}` : "",
        song.composer ? `曲：${song.composer}` : "",
      ]
        .filter(Boolean)
        .join(" · ");
      return `
        <article class="song-card" id="song-${song.seq}" data-search="${escapeHtml(`${song.title} ${song.lines.join(" ")}`.toLowerCase())}">
          <div class="song-meta">
            <span class="kicker-sm">${escapeHtml(song.partId)} · NO.${String(song.seq).padStart(2, "0")}</span>
            <span class="mono-sm">${escapeHtml(song.pageSpan)}</span>
          </div>
          <h2 class="song-title">
            ${escapeHtml(song.title)}
            ${song.tag ? `<span class="pill">${escapeHtml(song.tag)}</span>` : ""}
          </h2>
          <div class="song-credits">${escapeHtml(concert.artistDisplay)}${credits ? ` · ${escapeHtml(credits)}` : ""}</div>
          <div class="lyrics-body">
            ${song.lines.map(line => `<p>${escapeHtml(line)}</p>`).join("")}
          </div>
          <div class="song-foot">
            <a href="#toc" class="back-toc">↑ 返回歌单目录</a>
          </div>
        </article>
      `;
    })
    .join("");

  return `<!doctype html>
<html lang="zh-CN">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover" />
  <meta name="robots" content="noindex, nofollow" />
  <title>${escapeHtml(concert.artistDisplay)} ${escapeHtml(concert.cityStation)} 完整大字歌词本</title>
  <link rel="icon" href="/app-icon.png" type="image/png" />
  <style>
    :root {
      color-scheme: dark;
      --bg-top: ${theme.bgTop};
      --bg-bottom: ${theme.bgBottom};
      --accent: ${theme.accent};
      --card-tint: ${theme.cardTint};
      --card-border: ${theme.cardBorder};
      --badge-bg: ${theme.badgeBg};
      --text: #FAF7F0;
      --muted: rgba(246, 242, 234, 0.64);
      --lyric-size: 19px;
      --lyric-lh: 1.85;
    }
    * { box-sizing: border-box; margin: 0; padding: 0; }
    html { scroll-behavior: smooth; }
    body {
      background: linear-gradient(180deg, var(--bg-top) 0%, var(--bg-bottom) 36%, var(--bg-bottom) 100%);
      color: var(--text);
      font-family: -apple-system, BlinkMacSystemFont, "PingFang SC", "Hiragino Sans GB", sans-serif;
      min-height: 100vh;
      -webkit-font-smoothing: antialiased;
      padding-bottom: 96px;
    }
    a { color: inherit; text-decoration: none; }
    .serif { font-family: "Songti SC", "STSong", Georgia, serif; }
    .sticky-nav {
      position: sticky;
      top: 0;
      z-index: 40;
      backdrop-filter: blur(18px);
      -webkit-backdrop-filter: blur(18px);
      background: rgba(10, 9, 16, 0.84);
      border-bottom: 1px solid rgba(246, 242, 234, 0.12);
      padding: 10px 14px;
    }
    .nav-inner {
      max-width: 720px;
      margin: 0 auto;
      display: flex;
      align-items: center;
      justify-content: space-between;
      gap: 8px;
    }
    .nav-title {
      font-size: 14px;
      font-weight: 700;
      color: var(--accent);
      white-space: nowrap;
      overflow: hidden;
      text-overflow: ellipsis;
    }
    .nav-actions {
      display: flex;
      align-items: center;
      gap: 6px;
      flex-shrink: 0;
    }
    .btn {
      display: inline-flex;
      align-items: center;
      justify-content: center;
      padding: 6px 11px;
      border-radius: 999px;
      border: 1px solid rgba(246, 242, 234, 0.16);
      background: rgba(255, 255, 255, 0.06);
      color: var(--text);
      font-size: 13px;
      font-weight: 600;
      cursor: pointer;
    }
    .btn-accent {
      background: var(--badge-bg);
      border-color: var(--card-border);
      color: var(--accent);
    }
    .wrap {
      max-width: 720px;
      margin: 0 auto;
      padding: 20px 16px 0;
    }
    .hero {
      background: linear-gradient(135deg, var(--card-tint) 0%, rgba(255, 255, 255, 0.03) 100%);
      border: 1px solid var(--card-border);
      border-radius: 22px;
      padding: 24px 20px;
      margin-bottom: 18px;
    }
    .badges {
      display: flex;
      flex-wrap: wrap;
      gap: 8px;
      margin-bottom: 14px;
    }
    .badge {
      padding: 4px 10px;
      border-radius: 999px;
      background: var(--badge-bg);
      border: 1px solid var(--card-border);
      color: var(--accent);
      font-size: 12px;
      font-weight: 700;
    }
    .hero-artist {
      font-size: 15px;
      letter-spacing: 2px;
      color: var(--accent);
      font-weight: 700;
    }
    .hero h1 {
      font-size: 28px;
      line-height: 1.25;
      font-weight: 900;
      margin-top: 6px;
    }
    .hero h1 span { color: var(--accent); }
    .hero-info {
      margin-top: 14px;
      padding-top: 14px;
      border-top: 1px solid rgba(246, 242, 234, 0.12);
      display: grid;
      gap: 6px;
      font-size: 14px;
      color: var(--muted);
    }
    .hero-info strong { color: var(--text); font-weight: 700; }
    .hero-cta-row {
      display: flex;
      flex-wrap: wrap;
      gap: 10px;
      margin-top: 16px;
    }
    .cta-primary {
      display: inline-flex;
      align-items: center;
      justify-content: center;
      gap: 6px;
      padding: 11px 16px;
      border-radius: 14px;
      background: var(--accent);
      color: #121016;
      font-size: 14px;
      font-weight: 800;
      border: none;
      cursor: pointer;
    }
    .cta-secondary {
      display: inline-flex;
      align-items: center;
      justify-content: center;
      gap: 6px;
      padding: 11px 15px;
      border-radius: 14px;
      background: rgba(255, 255, 255, 0.06);
      border: 1px solid rgba(246, 242, 234, 0.16);
      color: var(--text);
      font-size: 14px;
      font-weight: 700;
      cursor: pointer;
    }
    .search-box {
      margin: 14px 0 18px;
      position: relative;
    }
    .search-box input {
      width: 100%;
      padding: 12px 16px;
      border-radius: 14px;
      border: 1px solid rgba(246, 242, 234, 0.16);
      background: rgba(255, 255, 255, 0.05);
      color: var(--text);
      font-size: 15px;
      outline: none;
    }
    .search-box input:focus { border-color: var(--accent); }
    .toc-box {
      background: rgba(255, 255, 255, 0.04);
      border: 1px solid rgba(246, 242, 234, 0.12);
      border-radius: 20px;
      padding: 18px 16px;
      margin-bottom: 22px;
    }
    .toc-title {
      font-size: 17px;
      font-weight: 800;
      margin-bottom: 14px;
      display: flex;
      justify-content: space-between;
      align-items: center;
    }
    .toc-part { margin-bottom: 16px; }
    .toc-part:last-child { margin-bottom: 0; }
    .toc-part-head {
      display: flex;
      align-items: baseline;
      gap: 8px;
      padding-bottom: 6px;
      margin-bottom: 8px;
      border-bottom: 1px solid var(--card-border);
    }
    .part-id { font-size: 18px; font-weight: 800; font-style: italic; color: var(--accent); }
    .part-title { font-size: 13px; color: var(--muted); font-weight: 600; }
    .toc-list { display: grid; gap: 4px; }
    .toc-row {
      display: flex;
      align-items: center;
      justify-content: space-between;
      gap: 8px;
      padding: 8px 10px;
      border-radius: 11px;
      background: rgba(255, 255, 255, 0.025);
      font-size: 15px;
    }
    .toc-row:active { background: var(--badge-bg); }
    .toc-row.special { opacity: 0.78; }
    .toc-row .seq { font-family: "SF Mono", Menlo, monospace; font-size: 12px; color: var(--muted); width: 24px; flex-shrink: 0; }
    .toc-row .name { flex: 1; font-weight: 600; display: flex; align-items: center; gap: 6px; min-width: 0; }
    .toc-row .span { font-family: "SF Mono", Menlo, monospace; font-size: 12px; font-weight: 700; color: var(--accent); flex-shrink: 0; }
    .toc-row .note { font-size: 12px; color: var(--muted); flex-shrink: 0; }
    .pill {
      display: inline-block;
      padding: 1px 7px;
      border-radius: 999px;
      background: var(--badge-bg);
      color: var(--accent);
      font-size: 11px;
      font-weight: 700;
      vertical-align: middle;
    }
    .song-card {
      background: rgba(255, 255, 255, 0.04);
      border: 1px solid rgba(246, 242, 234, 0.12);
      border-radius: 20px;
      padding: 22px 18px;
      margin-bottom: 16px;
      scroll-margin-top: 66px;
    }
    .song-meta {
      display: flex;
      justify-content: space-between;
      align-items: center;
      font-size: 12px;
      margin-bottom: 8px;
    }
    .kicker-sm { color: var(--accent); font-weight: 700; letter-spacing: 1px; }
    .mono-sm { font-family: "SF Mono", Menlo, monospace; color: var(--muted); }
    .song-title {
      font-size: 24px;
      font-weight: 900;
      line-height: 1.25;
      display: flex;
      align-items: center;
      gap: 8px;
      flex-wrap: wrap;
    }
    .song-credits { font-size: 13px; color: var(--muted); margin-top: 6px; margin-bottom: 16px; }
    .lyrics-body {
      font-size: var(--lyric-size);
      line-height: var(--lyric-lh);
      color: #FAF7F0;
      font-weight: 500;
      letter-spacing: 0.3px;
    }
    .lyrics-body p { margin-bottom: 6px; word-break: break-word; }
    .song-foot {
      margin-top: 16px;
      padding-top: 12px;
      border-top: 1px solid rgba(246, 242, 234, 0.09);
      text-align: right;
    }
    .back-toc { font-size: 13px; color: var(--accent); font-weight: 600; }
    .app-card {
      margin-top: 26px;
      background: linear-gradient(135deg, var(--card-tint) 0%, rgba(255, 255, 255, 0.03) 100%);
      border: 1px solid var(--card-border);
      border-radius: 22px;
      padding: 22px 20px;
    }
    .app-card h3 { font-size: 20px; font-weight: 900; margin-bottom: 8px; }
    .app-card p { font-size: 14px; color: var(--muted); line-height: 1.65; margin-bottom: 14px; }
    .hidden { display: none !important; }
    @media print {
      .sticky-nav, .search-box, .hero-cta-row, .song-foot { display: none !important; }
      body { background: #fff !important; color: #111 !important; padding: 0; }
      .hero, .toc-box, .song-card, .app-card {
        background: #fff !important;
        color: #111 !important;
        border-color: #ddd !important;
        break-inside: avoid;
      }
      .lyrics-body, .song-title, .hero-info strong { color: #111 !important; }
      .song-credits, .hero-info, .part-title { color: #555 !important; }
      .song-card { page-break-after: always; }
    }
  </style>
</head>
<body>
  <header class="sticky-nav">
    <div class="nav-inner">
      <div class="nav-title">${escapeHtml(concert.posterHeadline)}</div>
      <div class="nav-actions">
        <a href="#toc" class="btn">目录</a>
        <button type="button" class="btn" id="fontDec">A-</button>
        <button type="button" class="btn btn-accent" id="fontInc">A+</button>
      </div>
    </div>
  </header>

  <main class="wrap">
    <section class="hero">
      <div class="badges">
        <span class="badge">收录 ${totalLyricSongs} 首完整歌词</span>
        <span class="badge">共 ${totalPages} 页对照索引</span>
        <span class="badge">手机直读 & 支持打印</span>
      </div>
      <div class="serif hero-artist">${escapeHtml(concert.artistDisplay)}</div>
      <h1>${escapeHtml(concert.tourTitle)}<br/><span>${escapeHtml(concert.cityStation)}</span> 完整大字歌词本</h1>
      <div class="hero-info">
        <div>演出日期：<strong>${escapeHtml(concert.dateDisplay)}</strong></div>
        <div>演出场馆：<strong>${escapeHtml(concert.venue)}</strong></div>
        <div>使用提示：点目录任意歌名直达歌词；右上角 <strong>A+</strong> 可调大字号，适合演唱会现场直接跟着唱。</div>
      </div>
      <div class="hero-cta-row">
        ${pdfFileName ? `<a class="cta-primary" href="./${encodeURIComponent(pdfFileName)}" download>⬇ 下载完整 PDF 歌词本</a>` : ""}
        <button type="button" class="cta-secondary" onclick="window.print()">🖨 手机打印 / 存 PDF</button>
      </div>
    </section>

    <div class="search-box">
      <input type="search" id="songSearch" placeholder="🔍 搜索歌名或某句歌词（如：大鱼 / 光亮 / 演员）..." />
    </div>

    <section class="toc-box" id="toc">
      <div class="toc-title">
        <span>歌单目录（点击直达）</span>
        <span style="font-size:12px; color:var(--muted); font-weight:500;">以现场实际演出为准</span>
      </div>
      ${tocHtml}
    </section>

    <section id="songsContainer">
      ${songsHtml}
    </section>

    <section class="app-card">
      <h3>把这一晚完整留在「开场前」BeforeShow</h3>
      <p>专为看演唱会与 Livehouse 做的 iOS 陪伴 App：桌面与锁屏倒计时小组件、当天场馆路线与气温、检票亮票码、整晚「记忆碎片」齿孔胶卷与年度现场年票。</p>
      <a class="cta-primary" href="https://beforeshow.doublewaterapps.com/" target="_blank" rel="noopener">前往了解「开场前」BeforeShow →</a>
    </section>
  </main>

  <script>
    (function () {
      var sizes = [17, 19, 22, 26];
      var idx = 1;
      function applySize() {
        document.documentElement.style.setProperty("--lyric-size", sizes[idx] + "px");
        document.documentElement.style.setProperty("--lyric-lh", idx >= 2 ? "1.75" : "1.85");
      }
      document.getElementById("fontInc").addEventListener("click", function () {
        idx = Math.min(sizes.length - 1, idx + 1);
        applySize();
      });
      document.getElementById("fontDec").addEventListener("click", function () {
        idx = Math.max(0, idx - 1);
        applySize();
      });
      var input = document.getElementById("songSearch");
      var cards = Array.from(document.querySelectorAll(".song-card"));
      input.addEventListener("input", function () {
        var q = input.value.trim().toLowerCase();
        cards.forEach(function (card) {
          var hay = card.getAttribute("data-search") || "";
          card.classList.toggle("hidden", Boolean(q) && !hay.includes(q));
        });
      });
    })();
  </script>
</body>
</html>`;
}

export async function buildLyricsBook({ concert, outDir, webOutDir = null }) {
  await fs.mkdir(outDir, { recursive: true });

  // 1. Fetch verified complete lyrics for every real song in every part
  const resolvedParts = [];
  const missingSongs = [];
  let seq = 1;
  let currentPage = 3; // P1 Cover, P2 Setlist TOC, P3+ Lyrics

  for (const part of concert.parts) {
    const partItems = [];
    for (const rawItem of part.songs) {
      const item = typeof rawItem === "string" ? { title: rawItem } : rawItem;
      if (item.specialOnly) {
        // Non-lyric placeholder item on the setlist (e.g., 城市限定曲：待彩排 / 点歌环节)
        partItems.push({
          seq,
          title: item.title,
          note: item.note || "",
          specialOnly: true,
        });
        seq += 1;
        continue;
      }

      const lyricData = await fetchCompleteSongLyrics(item, concert.artistAliases);
      await sleep(160);

      if (!lyricData || lyricData.lines.length < 8) {
        missingSongs.push(item.title);
        continue;
      }

      const chunks = paginateSongLines(lyricData.lines, 24);
      const startPage = currentPage;
      const endPage = currentPage + chunks.length - 1;
      currentPage = endPage + 1;

      partItems.push({
        seq,
        title: item.title,
        tag: item.tag || "",
        lyricist: lyricData.lyricist,
        composer: lyricData.composer,
        source: lyricData.source,
        matchedTitle: lyricData.matchedTitle,
        lineCount: lyricData.lines.length,
        preview: lyricData.lines.slice(0, 2).join(" / "),
        chunks,
        startPage,
        endPage,
        pageSpan: formatPageSpan(startPage, endPage),
      });
      seq += 1;
    }
    resolvedParts.push({
      id: part.id,
      title: part.title,
      subtitle: part.subtitle || "",
      songs: partItems,
    });
  }

  const totalPages = currentPage; // Last page is BeforeShow App closing page
  const totalLyricSongs = resolvedParts.flatMap(p => p.songs).filter(s => !s.specialOnly).length;

  // Split parts cleanly into 2 columns for the viral Setlist Poster & PDF P2 TOC
  const leftParts = [];
  const rightParts = [];
  const totalRows = resolvedParts.reduce((acc, p) => acc + p.songs.length + 1.4, 0);
  let leftWeight = 0;
  for (const part of resolvedParts) {
    const w = part.songs.length + 1.4;
    if (leftParts.length === 0 || leftWeight + w * 0.55 <= totalRows / 2) {
      leftParts.push(part);
      leftWeight += w;
    } else {
      rightParts.push(part);
    }
  }

  const totalSetlistItems = resolvedParts.reduce((acc, p) => acc + p.songs.length, 0);
  const compactSetlist = totalSetlistItems > 32;

  const renderPartBlock = part => `
    <div style="margin-bottom:${compactSetlist ? 12 : 20}px;">
      <div style="display:flex; align-items:baseline; gap:10px; margin-bottom:${compactSetlist ? 6 : 9}px; padding-bottom:${compactSetlist ? 4 : 6}px; border-bottom:1px solid ${concert.theme.cardBorder};">
        <span class="serif" style="font-size:${compactSetlist ? 23 : 26}px; font-weight:800; font-style:italic; color:${concert.theme.accent};">${escapeHtml(part.id)}</span>
        <span style="font-size:${compactSetlist ? 16 : 17}px; color:rgba(246,242,234,0.68); font-weight:600;">${escapeHtml(part.title)}</span>
      </div>
      <div style="display:flex; flex-direction:column; gap:${compactSetlist ? 3 : 5}px;">
        ${part.songs
          .map(s => {
            if (s.specialOnly) {
              return `
                <div style="display:flex; align-items:baseline; justify-content:space-between; gap:8px; padding:${compactSetlist ? 2 : 3}px 0;">
                  <div style="display:flex; align-items:baseline; gap:8px; min-width:0;">
                    <span class="mono" style="font-size:14px; color:rgba(246,242,234,0.45); width:24px; flex-shrink:0;">${String(s.seq).padStart(2, "0")}.</span>
                    <span style="font-size:${compactSetlist ? 17.5 : 19}px; color:${concert.theme.accent}; font-weight:600; white-space:nowrap; overflow:hidden; text-overflow:ellipsis;">${escapeHtml(s.title)}</span>
                  </div>
                  <span style="font-size:13.5px; color:rgba(246,242,234,0.52); white-space:nowrap;">${escapeHtml(s.note || "以现场为准")}</span>
                </div>
              `;
            }
            return `
              <div style="display:flex; align-items:baseline; justify-content:space-between; gap:8px; padding:${compactSetlist ? 2 : 3}px 0;">
                <div style="display:flex; align-items:baseline; gap:8px; min-width:0; flex:1;">
                  <span class="mono" style="font-size:14px; color:rgba(246,242,234,0.48); width:24px; flex-shrink:0;">${String(s.seq).padStart(2, "0")}.</span>
                  <span style="font-size:${compactSetlist ? 18.5 : 20}px; font-weight:600; color:#FAF7F0; white-space:nowrap; overflow:hidden; text-overflow:ellipsis;">${escapeHtml(s.title)}</span>
                  ${s.tag ? `<span style="font-size:12.5px; padding:1px 7px; border-radius:999px; background:${concert.theme.badgeBg}; color:${concert.theme.accent}; flex-shrink:0;">${escapeHtml(s.tag)}</span>` : ""}
                </div>
                <span class="mono" style="font-size:14.5px; font-weight:700; color:${concert.theme.accent}; flex-shrink:0;">${escapeHtml(s.pageSpan)}</span>
              </div>
            `;
          })
          .join("")}
      </div>
    </div>
  `;

  // P1: Collector Cover
  const p1Html = `
    <div class="page">
      <div class="topbar">
        <div class="kicker"><span class="dot"></span>${escapeHtml(concert.kicker)}</div>
        <div class="pnum">P01 / ${String(totalPages).padStart(2, "0")}</div>
      </div>

      <div style="flex:1; display:flex; flex-direction:column; justify-content:center; padding:12px 0;">
        <div style="display:flex; gap:12px; flex-wrap:wrap; margin-bottom:28px;">
          <span class="badge">共 ${totalPages} 页完整大字版</span>
          <span class="badge">收录 ${totalLyricSongs} 首完整歌词</span>
          <span class="badge">手机直读 & 支持打印</span>
        </div>

        <div class="serif" style="font-size:32px; letter-spacing:4px; color:${concert.theme.accent}; font-weight:700;">
          ${escapeHtml(concert.artistDisplay)}
        </div>
        <div style="font-size:62px; font-weight:900; line-height:1.2; letter-spacing:-0.8px; color:#FAF7F0; margin-top:16px;">
          ${escapeHtml(concert.tourTitle)}<br/>
          <span style="color:${concert.theme.accent}; font-size:66px;">${escapeHtml(concert.cityStation)}</span><br/>
          完整大字歌词本
        </div>

        <div style="height:2px; width:140px; background:${concert.theme.accent}; margin:36px 0;"></div>

        <div class="card-accent" style="padding:30px 34px; display:flex; flex-direction:column; gap:16px;">
          <div style="display:flex; justify-content:space-between; align-items:baseline; gap:16px;">
            <span style="font-size:21px; color:rgba(246,242,234,0.62);">演出日期</span>
            <span style="font-size:26px; font-weight:800; color:#FAF7F0;">${escapeHtml(concert.dateDisplay)}</span>
          </div>
          <div style="height:1px; background:rgba(246,242,234,0.1);"></div>
          <div style="display:flex; justify-content:space-between; align-items:baseline; gap:16px;">
            <span style="font-size:21px; color:rgba(246,242,234,0.62);">演出场馆</span>
            <span style="font-size:26px; font-weight:800; color:#FAF7F0;">${escapeHtml(concert.venue)}</span>
          </div>
          <div style="height:1px; background:rgba(246,242,234,0.1);"></div>
          <div style="display:flex; justify-content:space-between; align-items:baseline; gap:16px;">
            <span style="font-size:21px; color:rgba(246,242,234,0.62);">收录说明</span>
            <span style="font-size:22px; font-weight:600; color:${concert.theme.accent};">按巡演常驻章节排好顺序 · 含精确 /P 页码索引</span>
          </div>
        </div>

        <div style="margin-top:28px; font-size:22px; color:rgba(246,242,234,0.72); line-height:1.6;">
          ${escapeHtml(concert.coverNote)}
        </div>
      </div>

      <div class="footer">
        <div><span class="brand-tag">开场前</span>BeforeShow 现场歌词本系列</div>
        <div style="color:${concert.theme.accent};">祝你现场大合唱尽兴</div>
      </div>
    </div>
  `;

  // P2: High-Density Setlist TOC (also exported standalone as setlist-poster.png for XHS viral lead post!)
  const p2Html = `
    <div class="page" style="${compactSetlist ? "padding:44px 58px 40px;" : ""}">
      <div style="text-align:center; padding-bottom:${compactSetlist ? 16 : 22}px; border-bottom:1px solid rgba(246,242,234,0.14); margin-bottom:${compactSetlist ? 16 : 24}px;">
        <div style="font-size:18px; letter-spacing:3px; color:${concert.theme.accent}; font-weight:700;">
          ${escapeHtml(concert.artistDisplay)} · ${escapeHtml(concert.dateShort)}
        </div>
        <div style="font-size:${compactSetlist ? 46 : 50}px; font-weight:900; color:#FAF7F0; margin-top:4px; letter-spacing:1px;">
          ${escapeHtml(concert.posterHeadline)}
        </div>
        <div style="font-size:19px; color:rgba(246,242,234,0.68); margin-top:4px;">
          ${escapeHtml(concert.cityStation)} ｜ 参考歌单 ｜ ${escapeHtml(concert.venue)}
        </div>
      </div>

      <div style="display:grid; grid-template-columns:minmax(0,1fr) minmax(0,1fr); gap:38px; flex:1; align-content:start;">
        <div style="min-width:0;">${leftParts.map(renderPartBlock).join("")}</div>
        <div style="min-width:0;">${rightParts.map(renderPartBlock).join("")}</div>
      </div>

      <div class="card-accent" style="margin-top:14px; padding:18px 24px; display:flex; justify-content:space-between; align-items:center; gap:20px;">
        <div style="font-size:18px; color:rgba(246,242,234,0.82); line-height:1.55;">
          <div>📌 歌单综合巡演常驻场次整理供预习参考，具体曲目以现场实际演出为准</div>
          <div>📖 <strong style="color:${concert.theme.accent};">/P数字</strong> 代表完整版大字歌词本（共 ${totalPages} 页）对应歌曲页码</div>
        </div>
        <div style="padding:10px 18px; border-radius:999px; background:${concert.theme.badgeBg}; border:1px solid ${concert.theme.cardBorder}; font-size:18px; font-weight:800; color:${concert.theme.accent}; white-space:nowrap;">
          共 ${totalLyricSongs} 首完整词
        </div>
      </div>

      <div class="footer" style="margin-top:16px;">
        <div><span class="brand-tag">开场前</span>@演出报批资讯 · 完整歌单与歌词本</div>
        <div class="mono" style="color:rgba(246,242,234,0.52);">P02 / ${String(totalPages).padStart(2, "0")}</div>
      </div>
    </div>
  `;

  // P3..P(N-1): Complete Large-Print Lyric Pages
  const lyricPagesHtml = [];
  let sampleLyricPageHtml = null;
  let sampleLyricPage2Html = null;
  const preferredSamples = new Set(concert.sampleTitles || []);

  for (const part of resolvedParts) {
    for (const song of part.songs) {
      if (song.specialOnly) continue;
      const credits = [
        song.lyricist ? `词：${song.lyricist}` : "",
        song.composer ? `曲：${song.composer}` : "",
      ]
        .filter(Boolean)
        .join("  ·  ");

      song.chunks.forEach((chunk, chunkIdx) => {
        const pageNum = song.startPage + chunkIdx;
        const visualLines = chunk.reduce((sum, l) => sum + estimateVisualLineCount(l), 0);
        // Scale font smoothly based on visual wrapped lines so every line is crisp, big, and never clips
        const fontSize = visualLines <= 15 ? 31 : visualLines <= 19 ? 28 : visualLines <= 22 ? 25.5 : 24;
        const lineHeight = visualLines <= 15 ? 1.64 : visualLines <= 19 ? 1.54 : visualLines <= 22 ? 1.44 : 1.38;
        const isCont = song.chunks.length > 1;

        const pageHtml = `
          <div class="page">
            <div class="topbar">
              <div class="kicker">
                <span class="dot"></span>${escapeHtml(part.id)} · NO.${String(song.seq).padStart(2, "0")}
                ${isCont ? `<span style="font-size:16px; opacity:0.75;">（${chunkIdx + 1}/${song.chunks.length}）</span>` : ""}
              </div>
              <div class="pnum">P${String(pageNum).padStart(2, "0")} / ${String(totalPages).padStart(2, "0")}</div>
            </div>

            <div style="margin-bottom:22px;">
              <div style="display:flex; align-items:center; gap:14px;">
                <div style="font-size:44px; font-weight:900; color:#FAF7F0; line-height:1.18;">${escapeHtml(song.title)}</div>
                ${song.tag ? `<span class="badge">${escapeHtml(song.tag)}</span>` : ""}
              </div>
              <div style="font-size:19px; color:rgba(246,242,234,0.58); margin-top:6px;">
                ${escapeHtml(concert.artistDisplay)}${credits ? `  ·  ${escapeHtml(credits)}` : ""}
              </div>
            </div>

            <div class="card lyrics-card" style="padding:28px 38px; flex:1; display:flex; flex-direction:column; justify-content:flex-start; overflow:hidden;">
              <div style="font-size:${fontSize}px; line-height:${lineHeight}; color:#FAF7F0; font-weight:500; letter-spacing:0.5px;">
                ${chunk.map(line => `<div style="margin-bottom:4px; word-break:break-word;">${escapeHtml(line)}</div>`).join("")}
              </div>
            </div>

            <div class="footer">
              <div><span class="brand-tag">开场前</span>${escapeHtml(concert.artistDisplay)} · ${escapeHtml(concert.cityStation)}完整歌词本</div>
              <div class="mono">P${String(pageNum).padStart(2, "0")}</div>
            </div>
          </div>
        `;
        lyricPagesHtml.push(pageHtml);
        if (chunkIdx === 0 && preferredSamples.has(song.title)) {
          if (!sampleLyricPageHtml) sampleLyricPageHtml = pageHtml;
          else if (!sampleLyricPage2Html) sampleLyricPage2Html = pageHtml;
        }
      });
    }
  }
  if (!sampleLyricPageHtml) sampleLyricPageHtml = lyricPagesHtml[0] || null;
  if (!sampleLyricPage2Html) sampleLyricPage2Html = lyricPagesHtml[Math.min(4, lyricPagesHtml.length - 1)] || null;

  // Last Page: BeforeShow App Secondary Conversion Page
  const lastPageHtml = `
    <div class="page">
      <div class="topbar">
        <div class="kicker"><span class="dot"></span>散场归档 & 你的年度现场年票</div>
        <div class="pnum">P${String(totalPages).padStart(2, "0")} / ${String(totalPages).padStart(2, "0")}</div>
      </div>

      <div style="font-size:48px; font-weight:900; color:#FAF7F0; line-height:1.22;">
        歌词背好了<br/>把这一晚完整留在「开场前」
      </div>
      <div style="font-size:23px; color:rgba(246,242,234,0.74); margin-top:12px;">
        专为看演唱会与 Livehouse 做的 iOS 陪伴 App：从倒计时、当天路线到散场胶卷与年度现场年票
      </div>

      <div style="margin-top:34px; display:grid; grid-template-columns:1fr 1fr; gap:22px;">
        <div class="card" style="padding:28px;">
          <div style="font-size:23px; font-weight:800; color:${concert.theme.accent};">📱 桌面 & 锁屏倒计时小组件</div>
          <div style="font-size:20px; color:rgba(246,242,234,0.82); margin-top:10px; line-height:1.58;">
            把这场演唱会放到 iPhone 桌面与锁屏小组件里每天倒数升温，最后 24 小时秒级跳动，开演自动切换「正在现场」。
          </div>
        </div>
        <div class="card" style="padding:28px;">
          <div style="font-size:23px; font-weight:800; color:${concert.theme.accent};">🗺 首页路线 · 现场天气 · 亮票码</div>
          <div style="font-size:20px; color:rgba(246,242,234,0.82); margin-top:10px; line-height:1.58;">
            演出当天首页直接看场馆深色地图路线、开场到散场逐小时气温变化，检票点一下自动拉满屏幕亮度。
          </div>
        </div>
        <div class="card" style="padding:28px;">
          <div style="font-size:23px; font-weight:800; color:${concert.theme.accent};">🎞 整晚一卷「记忆碎片」齿孔胶卷</div>
          <div style="font-size:20px; color:rgba(246,242,234,0.82); margin-top:10px; line-height:1.58;">
            拍的照片、视频和写下的一句话按时间自动落进「开场前 / 进行中 / 散场后」三段胶片，散场熄灯拼成专属散场卡。
          </div>
        </div>
        <div class="card" style="padding:28px;">
          <div style="font-size:23px; font-weight:800; color:${concert.theme.accent};">🎫 存档房间 & 年度现场年票</div>
          <div style="font-size:20px; color:rgba(246,242,234,0.82); margin-top:10px; line-height:1.58;">
            散场自动归档进艺人星空、霓虹场馆招牌与回忆册，年底一键导出「年度胶片」与「现场年票」发朋友圈。
          </div>
        </div>
      </div>

      <div class="card-accent" style="margin-top:34px; padding:32px 36px; display:flex; align-items:center; justify-content:space-between; gap:24px;">
        <div>
          <div style="font-size:32px; font-weight:900; color:#FAF7F0;">iOS App Store 搜「开场前」BeforeShow</div>
          <div style="font-size:21px; color:rgba(246,242,234,0.82); margin-top:10px;">支持大麦 / 猫眼 / 秀动 / 票星球等链接解析添加现场 · 官网：https://beforeshow.doublewaterapps.com</div>
        </div>
        <div style="width:86px; height:86px; border-radius:22px; background:linear-gradient(135deg, #E7C88B 0%, #B88B42 100%); color:#111; display:flex; align-items:center; justify-content:center; font-size:24px; font-weight:900; flex-shrink:0;">
          开场前
        </div>
      </div>

      <div class="footer">
        <div><span class="brand-tag">开场前</span>BeforeShow · 灯亮之前，先进入状态</div>
        <div style="color:${concert.theme.accent};">祝你现场玩得开心</div>
      </div>
    </div>
  `;

  const css = buildBookCss(concert.theme);
  const fullHtml = `<!DOCTYPE html><html lang="zh-CN"><head><meta charset="utf-8" /><style>${css}</style></head><body>${p1Html}${p2Html}${lyricPagesHtml.join("")}${lastPageHtml}</body></html>`;

  const pdfFileName = `${concert.slug}-完整歌词本.pdf`;
  const pdfPath = path.join(outDir, pdfFileName);
  const webReaderPath = path.join(outDir, "index.html");
  const setlistPosterPath = path.join(outDir, "setlist-poster.png");
  const coverPngPath = path.join(outDir, "product-01-cover.png");
  const sampleLyricPngPath = path.join(outDir, "product-03-sample-lyric.png");
  const sampleLyric2PngPath = path.join(outDir, "product-04-sample-lyric-2.png");

  const webReaderHtml = buildWebReaderHtml({
    concert,
    resolvedParts,
    totalPages,
    totalLyricSongs,
    pdfFileName: "",
  });
  await fs.writeFile(webReaderPath, webReaderHtml, "utf8");
  if (webOutDir) {
    await fs.mkdir(webOutDir, { recursive: true });
    await fs.writeFile(path.join(webOutDir, "index.html"), webReaderHtml, "utf8");
  }

  const { chromium } = require("playwright-core");
  const executablePath = process.env.CHROME_PATH || (existsSync(DEFAULT_CHROME_PATH) ? DEFAULT_CHROME_PATH : undefined);
  const browser = await chromium.launch({ executablePath, headless: true });

  let overflowPages = [];
  try {
    const page = await browser.newPage({ viewport: { width: 1080, height: 1440 }, deviceScaleFactor: 1 });
    await page.setContent(fullHtml, { waitUntil: "load" });
    await page.evaluate(() => document.fonts?.ready);

    // Automated overflow audit across all pages and lyric cards
    overflowPages = await page.evaluate(() => {
      const issues = [];
      const pages = Array.from(document.querySelectorAll(".page"));
      pages.forEach((el, idx) => {
        const pageNo = idx + 1;
        if (el.scrollHeight > el.clientHeight + 2) {
          issues.push({ pageNo, type: "page", overflowPx: el.scrollHeight - el.clientHeight });
        }
        const card = el.querySelector(".lyrics-card");
        if (card && card.scrollHeight > card.clientHeight + 2) {
          issues.push({ pageNo, type: "lyrics-card", overflowPx: card.scrollHeight - card.clientHeight });
        }
      });
      return issues;
    });

    await page.pdf({
      path: pdfPath,
      width: "1080px",
      height: "1440px",
      printBackground: true,
      margin: { top: 0, right: 0, bottom: 0, left: 0 },
    });

    const wrapSingle = inner => `<!DOCTYPE html><html lang="zh-CN"><head><meta charset="utf-8" /><style>${css}</style></head><body>${inner}</body></html>`;

    await page.setContent(wrapSingle(p1Html), { waitUntil: "load" });
    await page.evaluate(() => document.fonts?.ready);
    await page.screenshot({ path: coverPngPath, type: "png" });

    await page.setContent(wrapSingle(p2Html), { waitUntil: "load" });
    await page.evaluate(() => document.fonts?.ready);
    await page.screenshot({ path: setlistPosterPath, type: "png" });

    if (sampleLyricPageHtml) {
      await page.setContent(wrapSingle(sampleLyricPageHtml), { waitUntil: "load" });
      await page.evaluate(() => document.fonts?.ready);
      await page.screenshot({ path: sampleLyricPngPath, type: "png" });
    }
    if (sampleLyricPage2Html) {
      await page.setContent(wrapSingle(sampleLyricPage2Html), { waitUntil: "load" });
      await page.evaluate(() => document.fonts?.ready);
      await page.screenshot({ path: sampleLyric2PngPath, type: "png" });
    }
  } finally {
    await browser.close();
  }

  const songsSummary = resolvedParts
    .flatMap(p => p.songs)
    .filter(s => !s.specialOnly)
    .map(s => ({
      seq: s.seq,
      title: s.title,
      matchedTitle: s.matchedTitle,
      source: s.source,
      lineCount: s.lineCount,
      pageSpan: s.pageSpan,
      preview: s.preview,
    }));

  const report = {
    ok: missingSongs.length === 0 && overflowPages.length === 0,
    slug: concert.slug,
    pdfPath,
    webReaderPath,
    webOutDir,
    setlistPosterPath,
    coverPngPath,
    sampleLyricPngPath,
    sampleLyric2PngPath,
    totalPages,
    totalLyricSongs,
    missingCount: missingSongs.length,
    missingSongs,
    overflowCount: overflowPages.length,
    overflowPages,
    songs: songsSummary,
  };
  await fs.writeFile(path.join(outDir, "manifest.json"), JSON.stringify(report, null, 2) + "\n", "utf8");
  return report;
}

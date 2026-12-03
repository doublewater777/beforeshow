import { encodeApprovedShowShareUrl } from "./shareLink.mjs";
import { renderQrSvg } from "./qrcodeSvg.mjs";

const SETLIST_PAGE_SIZE = 15;

function escapeHTML(value) {
  return String(value ?? "").replace(/[&<>"']/g, ch => ({
    "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;",
  })[ch]);
}

export function formatDateRange(show) {
  const start = String(show.date ?? "").replace(/-/g, ".");
  let base = start;
  if (show.endDate && show.endDate !== show.date) {
    const endFull = String(show.endDate).replace(/-/g, ".");
    const sameYear = start.slice(0, 5) === endFull.slice(0, 5);
    base = `${start} – ${sameYear ? endFull.slice(5) : endFull}`;
  }
  return show.hasExactStartTime && show.startTime ? `${base} ${show.startTime}` : base;
}

export function formatDisplaySongTitle(song) {
  const title = String(song?.title ?? "").trim();
  const raw = String(song?.rawTitle ?? "").trim();
  if (title && /^[\x20-\x7E]+$/.test(title)) {
    const match = raw.match(/[（(]([^()（）]*[\u4e00-\u9fff][^()（）]*)[)）]/);
    if (match && match[1]) {
      return `${title} · ${match[1].trim()}`;
    }
  }
  return title;
}

export function selectFeaturedSongs(setlist, limit = 10) {
  if (!Array.isArray(setlist) || setlist.length === 0) return [];
  if (setlist.length <= limit) return setlist.slice();

  const added = setlist.filter(s => s.isNewlyAdded);
  const regular = setlist.filter(s => !s.isNewlyAdded);
  const picked = [...added.slice(0, limit)];
  const remaining = limit - picked.length;

  if (remaining > 0 && regular.length > 0) {
    const usedIndexes = new Set();
    for (let i = 0; i < remaining && i < regular.length; i++) {
      const idx = remaining === 1
        ? regular.length - 1
        : Math.min(regular.length - 1, Math.round((i * (regular.length - 1)) / (remaining - 1)));
      if (!usedIndexes.has(idx)) {
        usedIndexes.add(idx);
        picked.push(regular[idx]);
      }
    }
    for (let i = 0; picked.length < limit && i < regular.length; i++) {
      if (!usedIndexes.has(i)) picked.push(regular[i]);
    }
  }

  return picked.slice(0, limit);
}

export function formatVenueDisplay(show) {
  const city = String(show.city || "").trim();
  const venue = String(show.venueName || "").trim();
  if (!venue) return city || "待定场馆";
  if (!city || venue.startsWith(city)) return venue;
  return `${city} · ${venue}`;
}

function computeDaySpan(show) {
  if (!show.date || !show.endDate || show.endDate === show.date) return 1;
  const start = Date.parse(`${show.date}T00:00:00Z`);
  const end = Date.parse(`${show.endDate}T00:00:00Z`);
  if (!Number.isFinite(start) || !Number.isFinite(end) || end < start) return 2;
  return Math.max(2, Math.round((end - start) / 86400000) + 1);
}

export function deriveCoverHero(show) {
  const city = String(show.city || "").trim();
  const isAmendment = show.approvalType === "amendment";
  const isFestival = show.eventCategory === "festival" || (show.artists?.length ?? 0) >= 3;
  const totalSongs = Array.isArray(show.setlist) ? show.setlist.length : 0;
  const addedCount = Array.isArray(show.setlist) ? show.setlist.filter(s => s.isNewlyAdded).length : 0;
  const artistCount = Array.isArray(show.artists) ? show.artists.length : 0;
  const daySpan = computeDaySpan(show);

  let kicker = "✦ 政务双公示 · 准予行政许可";
  if (isAmendment) {
    kicker = addedCount > 0
      ? `🔥 批文变更实锤 · 新增 ${addedCount} 首报批曲目`
      : `🔥 批文变更实锤 · ${show.amendmentSummary || "许可内容更新"}`;
  } else if (isFestival) {
    kicker = artistCount > 0
      ? `✦ 文旅审批通过 · 首批 ${artistCount} 组阵容实锤`
      : "✦ 文旅审批通过 · 官方准予许可";
  } else if (totalSongs > 0) {
    kicker = `✦ 文旅审批通过 · ${totalSongs} 首全歌单出炉`;
  }

  let heroLine1 = String(show.name || "演出过审快报").trim();
  if (isFestival) {
    heroLine1 = heroLine1
      .replace(/^\d{4}\s*/, "")
      .replace(/音乐节$/, "")
      .trim();
    if (heroLine1.length > 8) heroLine1 = heroLine1.slice(0, 8);
  } else {
    const primaryArtist = show.artists?.[0]?.name?.trim();
    if (primaryArtist) {
      const isAscii = /^[\x20-\x7E]+$/.test(primaryArtist);
      heroLine1 = isAscii
        ? primaryArtist
        : (city && !primaryArtist.includes(city) ? `${primaryArtist} · ${city}站` : primaryArtist);
    }
  }

  let heroLine2 = "";
  const l1HasCity = city && heroLine1.includes(city);
  if (isAmendment) {
    const verb = addedCount >= 3 ? "狂加" : "新增";
    heroLine2 = addedCount > 0
      ? `${verb} ${addedCount} 首新歌！共 ${totalSongs} 首过审`
      : (show.amendmentSummary || "最新变更批文正式通过");
  } else if (isFestival) {
    const dayPrefix = daySpan > 1
      ? `${l1HasCity ? "" : (city ? `${city}` : "")}连嗨 ${daySpan} 天！`
      : `${l1HasCity ? "" : (city ? `${city}站 · ` : "")}`;
    heroLine2 = artistCount > 0 ? `${dayPrefix}${artistCount} 组乐队首批过审` : `${dayPrefix}官方准予行政许可`;
  } else {
    const prefix = daySpan > 1
      ? `${l1HasCity ? "" : city}连开 ${daySpan} 天！`
      : `${l1HasCity ? "正式过审！" : (city ? `${city}站过审！` : "正式过审！")}`;
    heroLine2 = totalSongs > 0 ? `${prefix}${totalSongs} 首报批全公开` : `${prefix}政务批文已公示`;
  }

  return { kicker, heroLine1, heroLine2 };
}

function chunkSetlist(setlist, size = SETLIST_PAGE_SIZE) {
  if (!Array.isArray(setlist) || setlist.length === 0) return [];
  const pages = [];
  for (let i = 0; i < setlist.length; i += size) {
    pages.push(setlist.slice(i, i + size));
  }
  return pages;
}

function sharedEditorialStyles() {
  return `
    :root {
      --paper-bg: #EAE3D5;
      --sheet-bg: #FFFDF9;
      --tint-bg: #F7F2E7;
      --ink: #191715;
      --ink-soft: #5C5549;
      --ink-faint: #8A8173;
      --rule: #DFD8C8;
      --crimson: #D92B3A;
      --crimson-soft: #FFF0F2;
      --highlighter: #FFE169;
      --gold: #7A5C24;
    }
    * { box-sizing: border-box; margin: 0; padding: 0; }
    html, body {
      width: 1080px;
      height: 1440px;
      overflow: hidden;
      background: var(--paper-bg);
      color: var(--ink);
      font-family: -apple-system, BlinkMacSystemFont, "PingFang SC", "Hiragino Sans GB", "Helvetica Neue", sans-serif;
      -webkit-font-smoothing: antialiased;
    }
    .canvas {
      width: 1080px;
      height: 1440px;
      padding: 40px 44px;
      background-color: var(--paper-bg);
      background-image: radial-gradient(rgba(25, 23, 21, 0.065) 1.5px, transparent 1.5px);
      background-size: 24px 24px;
      display: flex;
    }
    .sheet {
      position: relative;
      width: 100%;
      height: 100%;
      background: var(--sheet-bg);
      border: 2.5px solid var(--ink);
      border-radius: 32px;
      box-shadow: 0 18px 42px rgba(28, 24, 18, 0.12);
      display: flex;
      flex-direction: column;
      overflow: hidden;
    }
    .top-crimson-bar {
      height: 12px;
      background: var(--crimson);
      width: 100%;
      flex-shrink: 0;
    }
    .masthead {
      padding: 22px 44px 16px;
      display: flex;
      align-items: center;
      justify-content: space-between;
      border-bottom: 2.5px solid var(--ink);
      position: relative;
    }
    .masthead::after {
      content: "";
      position: absolute;
      left: 44px;
      right: 44px;
      bottom: 4px;
      border-bottom: 1px solid var(--ink);
    }
    .mast-brand {
      display: flex;
      align-items: center;
      gap: 12px;
      font-size: 21px;
      font-weight: 800;
      letter-spacing: 0.06em;
      color: var(--ink);
    }
    .mast-dot {
      width: 14px;
      height: 14px;
      background: var(--crimson);
      display: inline-block;
    }
    .mast-page-pill {
      padding: 7px 20px;
      border-radius: 999px;
      background: var(--ink);
      color: var(--sheet-bg);
      font-size: 19px;
      font-weight: 700;
      letter-spacing: 0.03em;
    }
    .sheet-body {
      flex: 1;
      padding: 26px 44px 20px;
      display: flex;
      flex-direction: column;
      position: relative;
    }
    .perforation {
      position: relative;
      height: 28px;
      display: flex;
      align-items: center;
      flex-shrink: 0;
    }
    .perf-line {
      width: 100%;
      margin: 0 28px;
      border-top: 2px dashed #C5BCAE;
    }
    .notch {
      position: absolute;
      width: 36px;
      height: 36px;
      border-radius: 50%;
      background: var(--paper-bg);
      border: 2.5px solid var(--ink);
      top: -4px;
    }
    .notch-l { left: -20px; }
    .notch-r { right: -20px; }
    .stub {
      padding: 14px 44px 30px;
      display: flex;
      align-items: center;
      justify-content: space-between;
      gap: 28px;
      background: var(--sheet-bg);
      flex-shrink: 0;
    }
    .stub-left {
      display: flex;
      flex-direction: column;
      gap: 7px;
      flex: 1;
      min-width: 0;
    }
    .stub-brand-line {
      display: flex;
      align-items: center;
      gap: 12px;
      font-size: 24px;
      font-weight: 800;
      color: var(--ink);
    }
    .stub-logo-tag {
      padding: 3px 12px;
      border-radius: 8px;
      background: var(--crimson);
      color: #FFFFFF;
      font-size: 19px;
      font-weight: 800;
    }
    .stub-desc {
      font-size: 20px;
      color: var(--ink-soft);
      font-weight: 500;
    }
    .stub-permit {
      font-size: 17px;
      color: var(--ink-faint);
      white-space: nowrap;
      overflow: hidden;
      text-overflow: ellipsis;
    }
    .xhs-search-cta {
      padding: 18px 26px;
      border-radius: 22px;
      background: var(--ink);
      color: var(--sheet-bg);
      display: flex;
      flex-direction: column;
      gap: 5px;
      flex-shrink: 0;
      border: 2px solid var(--ink);
    }
    .xhs-cta-top {
      font-size: 23px;
      font-weight: 800;
      color: var(--highlighter);
      letter-spacing: 0.02em;
    }
    .xhs-cta-sub {
      font-size: 18px;
      font-weight: 600;
      color: #EAE3D5;
    }
    .qr-box {
      width: 146px;
      height: 146px;
      padding: 8px;
      border-radius: 16px;
      background: #FFFFFF;
      border: 2px solid var(--ink);
      flex-shrink: 0;
    }
    .qr-box svg { width: 100%; height: 100%; display: block; }
  `;
}

function renderStubFooter(show, { mode, qrSvg }) {
  const rightBlock = mode === "wechat" && qrSvg
    ? `<div class="qr-box">${qrSvg}</div>`
    : `<div class="xhs-search-cta">
        <div class="xhs-cta-top">App Store 搜「开场前」</div>
        <div class="xhs-cta-sub">领同款预习歌单 · 锁屏倒计时</div>
      </div>`;

  return `
    <div class="perforation">
      <div class="notch notch-l"></div>
      <div class="perf-line"></div>
      <div class="notch notch-r"></div>
    </div>
    <div class="stub">
      <div class="stub-left">
        <div class="stub-brand-line">
          <span class="stub-logo-tag">开场前</span>
          <span>BeforeShow · 现场歌单预习与散场票根</span>
        </div>
        <div class="stub-desc">${mode === "wechat" ? "长按扫码一键加入锁屏/灵动岛倒计时，同步整场报批歌单" : "免绑音乐会员试听整场报批曲目 · 演出当晚打勾记录歌单"}</div>
        <div class="stub-permit">来源：${escapeHTML(show.approvalSourcePlatform || "文旅审批公示")} · ${escapeHTML(show.approvalNo || "")} · 以现场为准</div>
      </div>
      ${rightBlock}
    </div>`;
}

function buildCoverPosterHtml(show, { shareUrl, qrSvg, totalSetlistCount, totalDocPages, mode }) {
  const isAmendment = show.approvalType === "amendment";
  const isFestival = show.eventCategory === "festival" || (show.artists?.length ?? 0) >= 3;
  const { kicker, heroLine1, heroLine2 } = deriveCoverHero(show);
  const hero1Size = heroLine1.length > 9 ? 74 : 86;
  const hero2Size = heroLine2.length > 14 ? 50 : 58;

  let highlightSection = "";
  if (isFestival && Array.isArray(show.artists) && show.artists.length > 0) {
    const headliners = show.artists.filter(a => a.tier === "headliner").map(a => a.name);
    const mains = show.artists.filter(a => a.tier === "main").map(a => a.name);
    const others = show.artists.filter(a => a.tier !== "headliner" && a.tier !== "main").map(a => a.name);
    const rawSample = show.setlist || [];
    const sampleSongs = rawSample.length
      ? `${rawSample.slice(0, 5).map(s => `《${s.title}》`).join(" ")}${rawSample.length > 5 ? ` 等 ${rawSample.length} 首` : ""}`
      : "";
    highlightSection = `
      <div class="highlight-wrap">
        <div class="hl-header">
          <span class="hl-badge">★ 阵容划重点</span>
          <span class="hl-title">过审参演乐队与艺人（共 ${show.artists.length} 组）</span>
        </div>
        <div class="fest-stack">
          ${headliners.length ? `
            <div class="fest-card fest-headliner">
              <div class="fest-tier-tag">HEADLINER · 压轴阵容</div>
              <div class="fest-names-1">${escapeHTML(headliners.join(" · "))}</div>
            </div>` : ""}
          ${mains.length ? `
            <div class="fest-card">
              <div class="fest-tier-tag" style="color: var(--gold);">MAIN STAGE · 核心阵容</div>
              <div class="fest-names-2">${escapeHTML(mains.join(" / "))}</div>
            </div>` : ""}
          ${others.length ? `
            <div class="fest-card">
              <div class="fest-tier-tag" style="color: var(--ink-soft);">APPROVED LINEUP · 同批过审</div>
              <div class="fest-names-3">${escapeHTML(others.join(" · "))}</div>
            </div>` : ""}
        </div>
        ${sampleSongs ? `<div class="swipe-bar">已报批代表曲目：${escapeHTML(sampleSongs)}</div>` : ""}
      </div>`;
  } else if (Array.isArray(show.setlist) && show.setlist.length > 0) {
    const featured = selectFeaturedSongs(show.setlist, 10);
    const secTitle = isAmendment
      ? `本次新增 & 核心代表曲目（精选 ${featured.length} 首 / 全场 ${totalSetlistCount} 首）`
      : `报批歌单主打曲目速览（精选 ${featured.length} 首 / 全场 ${totalSetlistCount} 首）`;
    highlightSection = `
      <div class="highlight-wrap">
        <div class="hl-header">
          <span class="hl-badge">★ 歌单划重点</span>
          <span class="hl-title">${escapeHTML(secTitle)}</span>
        </div>
        <div class="song-grid">
          ${featured.map(song => `
            <div class="grid-song ${song.isNewlyAdded ? "grid-song-new" : ""}">
              <span class="gs-idx">${String(song.order).padStart(2, "0")}</span>
              <span class="gs-name">${escapeHTML(formatDisplaySongTitle(song))}</span>
              ${song.isNewlyAdded ? `<span class="gs-new">+新增</span>` : ""}
            </div>
          `).join("")}
        </div>
        <div class="swipe-bar">
          <span>👈 左滑查看完整 ${totalSetlistCount} 首官方报批歌单（每页 15 首，可存图打勾）</span>
          <strong>${totalDocPages > 2 ? `全歌单 P2-${totalDocPages} ➔` : "全歌单见 P2 ➔"}</strong>
        </div>
      </div>`;
  } else {
    highlightSection = `
      <div class="highlight-wrap">
        <div class="hl-header">
          <span class="hl-badge">★ 政务许可摘要</span>
          <span class="hl-title">官方营业性演出准予行政许可核验</span>
        </div>
        <div class="fest-stack">
          <div class="fest-card fest-headliner">
            <div class="fest-tier-tag">PERMIT NO. · 行政许可决定文号</div>
            <div class="fest-names-2">${escapeHTML(show.approvalNo || "文旅审批已通过")}</div>
          </div>
          <div class="fest-card">
            <div class="fest-tier-tag" style="color: var(--gold);">AUTHORITY · 审批监管机关</div>
            <div class="fest-names-3">${escapeHTML(show.approvalSourcePlatform || "文化和旅游行政部门")}</div>
          </div>
          <div class="fest-card">
            <div class="fest-tier-tag" style="color: var(--ink-soft);">PRE-SHOW CHECKLIST · 观演前必查</div>
            <div class="fest-names-3">□ 身份证原件（强实名入场核验） · □ 满电充电宝 · □ 散场交通路线</div>
          </div>
        </div>
        <div class="swipe-bar">
          <span>📄 本批次政府双公示未附曲目单 · 后续若有变更批文将自动追更</span>
          <strong>政务官网可查 ✓</strong>
        </div>
      </div>`;
  }

  return `<!doctype html>
<html lang="zh-CN">
<head>
  <meta charset="utf-8">
  <style>
    ${sharedEditorialStyles()}
    .hero-zone {
      position: relative;
      padding-bottom: 22px;
      display: flex;
      flex-direction: column;
      gap: 14px;
    }
    .kicker-pill {
      align-self: flex-start;
      padding: 8px 20px;
      border-radius: 10px;
      background: var(--crimson);
      color: #FFFFFF;
      font-size: 23px;
      font-weight: 800;
      letter-spacing: 0.02em;
    }
    .hero-l1 {
      font-size: ${hero1Size}px;
      font-weight: 900;
      line-height: 1.08;
      letter-spacing: -0.025em;
      color: var(--ink);
      max-width: 710px;
    }
    .hero-l2-wrap {
      align-self: flex-start;
      position: relative;
      display: inline-block;
      padding: 0 10px;
      margin-left: -6px;
    }
    .hero-l2-marker {
      position: absolute;
      left: 0;
      right: 0;
      bottom: 8px;
      height: 32px;
      background: var(--highlighter);
      border-radius: 6px;
      z-index: 0;
    }
    .hero-l2 {
      position: relative;
      z-index: 1;
      font-size: ${hero2Size}px;
      font-weight: 900;
      line-height: 1.16;
      letter-spacing: -0.02em;
      color: var(--ink);
    }
    .full-show-name {
      font-size: 23px;
      font-weight: 600;
      color: var(--ink-soft);
      line-height: 1.35;
    }
    .official-seal {
      position: absolute;
      top: 4px;
      right: 6px;
      width: 172px;
      height: 172px;
      border-radius: 50%;
      border: 4px solid rgba(217, 43, 58, 0.84);
      color: rgba(217, 43, 58, 0.88);
      display: flex;
      flex-direction: column;
      align-items: center;
      justify-content: center;
      transform: rotate(-12deg);
      background: rgba(255, 253, 249, 0.72);
    }
    .seal-inner {
      width: 152px;
      height: 152px;
      border-radius: 50%;
      border: 1.5px dashed rgba(217, 43, 58, 0.72);
      display: flex;
      flex-direction: column;
      align-items: center;
      justify-content: center;
      gap: 3px;
      text-align: center;
    }
    .seal-star { font-size: 26px; line-height: 1; }
    .seal-sub { font-size: 16px; font-weight: 800; letter-spacing: 0.08em; }
    .seal-main { font-size: 28px; font-weight: 900; letter-spacing: 0.06em; font-family: "Songti SC", "STSong", serif; }
    .meta-strip {
      display: grid;
      grid-template-columns: 1fr 1.15fr;
      border-top: 2px solid var(--ink);
      border-bottom: 2px solid var(--ink);
      background: var(--tint-bg);
    }
    .meta-cell {
      padding: 18px 22px;
      display: flex;
      flex-direction: column;
      gap: 6px;
    }
    .meta-cell + .meta-cell {
      border-left: 2px solid var(--ink);
    }
    .meta-k {
      font-size: 18px;
      font-weight: 800;
      color: var(--ink-faint);
      letter-spacing: 0.06em;
    }
    .meta-v {
      font-size: 30px;
      font-weight: 850;
      color: var(--ink);
      font-variant-numeric: tabular-nums;
      line-height: 1.22;
    }
    .meta-s {
      font-size: 19px;
      color: var(--ink-soft);
      font-weight: 500;
    }
    .highlight-wrap {
      flex: 1;
      padding-top: 22px;
      display: flex;
      flex-direction: column;
      justify-content: space-between;
      gap: 14px;
    }
    .hl-header {
      display: flex;
      align-items: center;
      gap: 12px;
    }
    .hl-badge {
      padding: 4px 12px;
      border-radius: 6px;
      background: var(--highlighter);
      border: 1.5px solid var(--ink);
      font-size: 19px;
      font-weight: 800;
      color: var(--ink);
    }
    .hl-title {
      font-size: 23px;
      font-weight: 800;
      color: var(--ink);
    }
    .song-grid {
      display: grid;
      grid-template-columns: 1fr 1fr;
      gap: 8px 28px;
      flex: 1;
      align-content: center;
    }
    .grid-song {
      display: flex;
      align-items: center;
      gap: 12px;
      padding: 11px 12px;
      border-bottom: 1.5px dashed var(--rule);
    }
    .grid-song-new {
      background: var(--crimson-soft);
      border-radius: 10px;
      border-bottom: 1.5px solid rgba(217, 43, 58, 0.30);
    }
    .gs-idx {
      font-size: 20px;
      font-weight: 800;
      color: var(--ink-faint);
      font-variant-numeric: tabular-nums;
      min-width: 30px;
    }
    .gs-name {
      flex: 1;
      font-size: 25px;
      font-weight: 750;
      color: var(--ink);
      white-space: nowrap;
      overflow: hidden;
      text-overflow: ellipsis;
    }
    .gs-new {
      padding: 2px 10px;
      border-radius: 999px;
      background: var(--crimson);
      color: #FFFFFF;
      font-size: 17px;
      font-weight: 800;
      flex-shrink: 0;
    }
    .fest-stack {
      display: flex;
      flex-direction: column;
      gap: 14px;
      flex: 1;
      justify-content: center;
    }
    .fest-card {
      padding: 16px 22px;
      border-radius: 16px;
      background: var(--tint-bg);
      border: 1.5px solid var(--rule);
      border-left: 9px solid var(--ink);
      display: flex;
      flex-direction: column;
      gap: 6px;
      overflow: hidden;
    }
    .fest-headliner {
      background: #FFF7D6;
      border-color: var(--ink);
      border-left: 10px solid var(--crimson);
    }
    .fest-tier-tag {
      font-size: 18px;
      font-weight: 800;
      color: var(--crimson);
      letter-spacing: 0.05em;
    }
    .fest-names-1 { font-size: 42px; font-weight: 900; color: var(--ink); line-height: 1.25; }
    .fest-names-2 { font-size: 31px; font-weight: 800; color: var(--ink); line-height: 1.3; }
    .fest-names-3 { font-size: 25px; font-weight: 700; color: var(--ink-soft); line-height: 1.35; }
    .swipe-bar {
      padding: 13px 20px;
      border-radius: 14px;
      background: var(--tint-bg);
      border: 1.5px solid var(--rule);
      display: flex;
      align-items: center;
      justify-content: space-between;
      font-size: 20px;
      font-weight: 650;
      color: var(--ink-soft);
    }
    .swipe-bar strong { color: var(--crimson); font-weight: 800; }
  </style>
</head>
<body>
  <div class="canvas" data-share-url="${escapeHTML(shareUrl)}" data-mode="${escapeHTML(mode)}">
    <div class="sheet">
      <div class="top-crimson-bar"></div>
      <div class="masthead">
        <div class="mast-brand"><span class="mast-dot"></span><span>开场前快报 · BEFORESHOW EXPRESS</span></div>
        <div class="mast-page-pill">${totalDocPages > 1 ? `1 / ${totalDocPages} · 左滑看全歌单 ➔` : `${escapeHTML(show.city || "全国")} · 过审快报`}</div>
      </div>

      <div class="sheet-body">
        <div class="hero-zone">
          <div class="kicker-pill">${escapeHTML(kicker)}</div>
          <h1 class="hero-l1">${escapeHTML(heroLine1)}</h1>
          <div class="hero-l2-wrap">
            <span class="hero-l2-marker"></span>
            <div class="hero-l2">${escapeHTML(heroLine2)}</div>
          </div>
          <div class="full-show-name">${escapeHTML(show.name)}${isAmendment && show.amendmentSummary ? `（${escapeHTML(show.amendmentSummary)}）` : ""}</div>

          <div class="official-seal">
            <div class="seal-inner">
              <div class="seal-star">★</div>
              <div class="seal-sub">文旅审批公示</div>
              <div class="seal-main">准予许可</div>
              <div class="seal-sub">${escapeHTML(show.city || "官方")}核验</div>
            </div>
          </div>
        </div>

        <div class="meta-strip">
          <div class="meta-cell">
            <span class="meta-k">DATE · 演出排期</span>
            <span class="meta-v">${escapeHTML(formatDateRange(show))}</span>
            <span class="meta-s">批文公示：${escapeHTML(show.approvalDate || "近期公示")}</span>
          </div>
          <div class="meta-cell">
            <span class="meta-k">VENUE · 审批场馆</span>
            <span class="meta-v">${escapeHTML(formatVenueDisplay(show))}</span>
            ${show.venueAddress ? `<span class="meta-s">${escapeHTML(show.venueAddress)}</span>` : ""}
          </div>
        </div>

        ${highlightSection}
      </div>

      ${renderStubFooter(show, { mode, qrSvg })}
    </div>
  </div>
</body>
</html>`;
}

function buildSetlistPageHtml(show, songs, { pageIndex, totalPages, totalDocPages, qrSvg, mode }) {
  const pageTag = `SETLIST ${String(pageIndex + 1).padStart(2, "0")} / ${String(totalPages).padStart(2, "0")}`;
  return `<!doctype html>
<html lang="zh-CN">
<head>
  <meta charset="utf-8">
  <style>
    ${sharedEditorialStyles()}
    .setlist-header {
      display: flex;
      align-items: flex-end;
      justify-content: space-between;
      gap: 20px;
      padding-bottom: 16px;
      border-bottom: 2px solid var(--ink);
    }
    .sh-left { display: flex; flex-direction: column; gap: 6px; min-width: 0; }
    .sh-kicker { font-size: 19px; font-weight: 800; color: var(--crimson); letter-spacing: 0.05em; }
    .sh-title {
      font-size: 32px;
      font-weight: 900;
      color: var(--ink);
      white-space: nowrap;
      overflow: hidden;
      text-overflow: ellipsis;
    }
    .sh-right {
      text-align: right;
      flex-shrink: 0;
    }
    .sh-count { font-size: 28px; font-weight: 900; color: var(--ink); font-variant-numeric: tabular-nums; }
    .sh-hint { font-size: 18px; color: var(--ink-soft); font-weight: 600; }
    .checklist {
      flex: 1;
      display: flex;
      flex-direction: column;
      justify-content: flex-start;
      padding-top: 10px;
      gap: 5px;
    }
    .check-row {
      display: flex;
      align-items: center;
      gap: 16px;
      padding: 9px 16px;
      border-radius: 12px;
      border-bottom: 1px dashed var(--rule);
    }
    .check-row:nth-child(odd) {
      background: rgba(247, 242, 231, 0.65);
    }
    .check-row.is-new {
      background: var(--crimson-soft);
      border: 1.5px solid rgba(217, 43, 58, 0.35);
    }
    .chk-box {
      width: 22px;
      height: 22px;
      border-radius: 6px;
      border: 2px solid #9E9484;
      flex-shrink: 0;
      display: grid;
      place-items: center;
      font-size: 14px;
      font-weight: 900;
    }
    .check-row.is-new .chk-box {
      background: var(--crimson);
      border-color: var(--crimson);
      color: #FFFFFF;
    }
    .chk-num {
      font-size: 21px;
      font-weight: 800;
      color: var(--ink-faint);
      font-variant-numeric: tabular-nums;
      min-width: 34px;
    }
    .chk-title {
      flex: 1;
      font-size: 26px;
      font-weight: 750;
      color: var(--ink);
      white-space: nowrap;
      overflow: hidden;
      text-overflow: ellipsis;
    }
    .chk-artist {
      font-size: 20px;
      font-weight: 600;
      color: var(--ink-soft);
      max-width: 220px;
      white-space: nowrap;
      overflow: hidden;
      text-overflow: ellipsis;
    }
    .chk-badge {
      padding: 3px 12px;
      border-radius: 999px;
      background: var(--crimson);
      color: #FFFFFF;
      font-size: 17px;
      font-weight: 800;
      flex-shrink: 0;
    }
    .showday-memo {
      margin-top: auto;
      padding: 20px 24px;
      border-radius: 16px;
      background: var(--tint-bg);
      border: 1.5px solid var(--rule);
      display: flex;
      flex-direction: column;
      gap: 12px;
    }
    .memo-head {
      display: flex;
      align-items: center;
      gap: 12px;
      font-size: 19px;
      font-weight: 750;
      color: var(--ink-soft);
    }
    .memo-grid {
      display: grid;
      grid-template-columns: 1fr 1fr;
      gap: 10px 24px;
      font-size: 20px;
      color: var(--ink);
      font-weight: 650;
    }
  </style>
</head>
<body>
  <div class="canvas" data-mode="${escapeHTML(mode)}">
    <div class="sheet">
      <div class="top-crimson-bar"></div>
      <div class="masthead">
        <div class="mast-brand"><span class="mast-dot"></span><span>官方报批歌单手账 · ${escapeHTML(pageTag)}</span></div>
        <div class="mast-page-pill">${pageIndex + 2} / ${totalDocPages} · 共 ${show.setlist.length} 首可存图打勾</div>
      </div>

      <div class="sheet-body" style="padding-top: 20px;">
        <div class="setlist-header">
          <div class="sh-left">
            <span class="sh-kicker">${escapeHTML(show.city || "全国")}站 · 报批曲目清单（每页 ${SETLIST_PAGE_SIZE} 首）</span>
            <div class="sh-title">${escapeHTML(show.name)}</div>
          </div>
          <div class="sh-right">
            <div class="sh-count">P${String(pageIndex + 1).padStart(2, "0")}/${String(totalPages).padStart(2, "0")}</div>
            <div class="sh-hint">建议收藏存图预习</div>
          </div>
        </div>

        <div class="checklist">
          ${songs.map((song, i) => `
            <div class="check-row ${song.isNewlyAdded ? "is-new" : ""}">
              <span class="chk-box">${song.isNewlyAdded ? "★" : ""}</span>
              <span class="chk-num">${String(song.order ?? pageIndex * SETLIST_PAGE_SIZE + i + 1).padStart(2, "0")}</span>
              <span class="chk-title">${escapeHTML(formatDisplaySongTitle(song))}</span>
              ${song.artistName && (show.artists?.length ?? 0) > 1 ? `<span class="chk-artist">${escapeHTML(song.artistName)}</span>` : ""}
              ${song.isNewlyAdded ? `<span class="chk-badge">本次新增</span>` : ""}
            </div>
          `).join("")}
        </div>

        ${songs.length <= 10 ? `
          <div class="showday-memo">
            <div class="memo-head">
              <span class="hl-badge">★ 观演前必查清单</span>
              <span>建议连同歌单一起收藏，出发前逐项核对</span>
            </div>
            <div class="memo-grid">
              <span>□ 身份证原件（强实名入场核验必带）</span>
              <span>□ 提前试听本页重点及新增报批曲目</span>
              <span>□ 满电充电宝 / 便携纸巾 / 润喉糖</span>
              <span>□ 提前查好散场地铁末班车与网约车点</span>
            </div>
          </div>` : ""}
      </div>

      ${renderStubFooter(show, { mode, qrSvg })}
    </div>
  </div>
</body>
</html>`;
}

export function buildApprovedShowPosterPages(show, { mode = "xhs" } = {}) {
  const normalizedMode = mode === "wechat" ? "wechat" : "xhs";
  const shareUrl = show.shareUrl && show.shareUrl.startsWith("https://")
    ? show.shareUrl
    : encodeApprovedShowShareUrl(show);
  const qrSvg = normalizedMode === "wechat" ? renderQrSvg(shareUrl) : "";
  const setlistChunks = chunkSetlist(show.setlist, SETLIST_PAGE_SIZE);
  const totalDocPages = 1 + setlistChunks.length;

  const pages = [
    {
      kind: "cover",
      mode: normalizedMode,
      fileName: `${show._id || "show"}-p1-cover.png`,
      shareUrl,
      html: buildCoverPosterHtml(show, {
        shareUrl,
        qrSvg,
        totalSetlistCount: Array.isArray(show.setlist) ? show.setlist.length : 0,
        totalDocPages,
        mode: normalizedMode,
      }),
    },
  ];

  setlistChunks.forEach((songs, idx) => {
    pages.push({
      kind: "setlist",
      mode: normalizedMode,
      pageNumber: idx + 1,
      fileName: `${show._id || "show"}-p${idx + 2}-setlist-${idx + 1}.png`,
      shareUrl,
      html: buildSetlistPageHtml(show, songs, {
        pageIndex: idx,
        totalPages: setlistChunks.length,
        totalDocPages,
        qrSvg,
        mode: normalizedMode,
      }),
    });
  });

  return pages;
}

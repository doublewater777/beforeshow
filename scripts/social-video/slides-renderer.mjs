// Renders a 6-page 1080x1440 (3:4) dark-editorial "LIVEHOUSE 行前手册" multi-image carousel
// for Xiaohongshu & Weibo using headless Chrome via playwright-core (zero iOS Simulator overhead).

import { existsSync } from "node:fs";
import fs from "node:fs/promises";
import { createRequire } from "node:module";
import path from "node:path";
import { fileURLToPath } from "node:url";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const REPO_ROOT = path.resolve(__dirname, "../..");
const require = createRequire(path.join(REPO_ROOT, "package.json"));

const DEFAULT_CHROME_PATH = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome";

export function escapeHtml(input) {
  return String(input ?? "")
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;")
    .replace(/'/g, "&#39;");
}

function cleanAlbumTitle(title) {
  return String(title || "")
    .replace(/\s*-\s*(Single|EP)$/i, "")
    .trim();
}

function albumYear(releaseDateISO) {
  const m = String(releaseDateISO || "").match(/^(\d{4})/);
  return m ? m[1] : "";
}

function formatCnDate(dateStr) {
  const m = String(dateStr || "").match(/^(\d{4})-(\d{2})-(\d{2})$/);
  if (!m) return dateStr || "";
  return `${Number(m[2])}月${Number(m[3])}日`;
}

function formatShortDotDate(dateStr) {
  const m = String(dateStr || "").match(/^(\d{4})-(\d{2})-(\d{2})$/);
  if (!m) return dateStr || "";
  return `${m[2]}.${m[3]}`;
}

function formatWeekday(dateStr) {
  const m = String(dateStr || "").match(/^(\d{4})-(\d{2})-(\d{2})$/);
  if (!m) return "";
  const dt = new Date(Date.UTC(Number(m[1]), Number(m[2]) - 1, Number(m[3])));
  return ["周日", "周一", "周二", "周三", "周四", "周五", "周六"][dt.getUTCDay()] || "";
}

function isWeekendDate(dateStr) {
  const m = String(dateStr || "").match(/^(\d{4})-(\d{2})-(\d{2})$/);
  if (!m) return false;
  const dt = new Date(Date.UTC(Number(m[1]), Number(m[2]) - 1, Number(m[3])));
  const day = dt.getUTCDay();
  return day === 0 || day === 6;
}

export function computeCountdownDays(dateStr, now = new Date()) {
  const m = String(dateStr || "").match(/^(\d{4})-(\d{2})-(\d{2})$/);
  if (!m) return null;
  const cnNow = new Date(now.getTime() + 8 * 3600 * 1000);
  const todayUtc = Date.UTC(cnNow.getUTCFullYear(), cnNow.getUTCMonth(), cnNow.getUTCDate());
  const targetUtc = Date.UTC(Number(m[1]), Number(m[2]) - 1, Number(m[3]));
  return Math.max(0, Math.round((targetUtc - todayUtc) / 86400000));
}

function cleanVenueShort(venueName) {
  return String(venueName || "")
    .replace(/\s*\([^)]*\)\s*/g, "")
    .replace(/\s*（[^）]*）\s*/g, "")
    .trim();
}

function cleanArtistHeadline(show) {
  const first = show.artists?.[0]?.name?.trim();
  if (first) return first;
  return String(show.title || "").slice(0, 14).trim();
}

export function bucketAlbumsForSlides(albums = []) {
  const seen = new Set();
  const normalized = [];
  for (const album of albums) {
    const cleanTitle = cleanAlbumTitle(album.title);
    if (!cleanTitle) continue;
    const key = cleanTitle.toLowerCase();
    if (seen.has(key)) continue;
    seen.add(key);

    const trackCount = Number(album.trackCount) || 0;
    const isSingle = /\b(Single|EP)\b/i.test(String(album.title || "")) || trackCount <= 3;
    const year = albumYear(album.releaseDateISO);
    const rawTracks = Array.isArray(album.trackTitles) ? album.trackTitles : [];
    const tracks = [...new Set(rawTracks.map(t => String(t || "").trim()).filter(Boolean))].slice(0, 5);

    normalized.push({
      ...album,
      cleanTitle,
      year,
      trackCount,
      isSingle,
      tracks,
    });
  }

  // Prefer full-length studio albums for Slide 3 (sorted by trackCount desc, then year asc for chronology).
  const fullAlbums = normalized
    .filter(a => !a.isSingle)
    .sort((a, b) => (b.trackCount - a.trackCount) || String(a.year).localeCompare(String(b.year)));
  const singles = normalized.filter(a => a.isSingle);

  let coreAlbums = fullAlbums.slice(0, 3);
  if (coreAlbums.length < 3) {
    const used = new Set(coreAlbums.map(a => a.cleanTitle));
    const fill = normalized.filter(a => !used.has(a.cleanTitle)).slice(0, 3 - coreAlbums.length);
    coreAlbums = [...coreAlbums, ...fill];
  }
  // Display core albums in chronological order (oldest -> newest) when years exist.
  coreAlbums.sort((a, b) => String(a.year || "9999").localeCompare(String(b.year || "9999")));

  const coreSet = new Set(coreAlbums.map(a => a.cleanTitle));
  let extraReleases = [
    ...singles.filter(a => !coreSet.has(a.cleanTitle)),
    ...fullAlbums.filter(a => !coreSet.has(a.cleanTitle)),
  ].slice(0, 4);

  if (extraReleases.length < 4) {
    for (const a of normalized) {
      if (extraReleases.length >= 4) break;
      if (!extraReleases.some(e => e.cleanTitle === a.cleanTitle)) {
        extraReleases.push(a);
      }
    }
  }

  return {
    totalCount: albums.length || normalized.length,
    coreAlbums,
    extraReleases,
  };
}

function buildDefaultTransitSteps({ show, weekday, venueShort }) {
  const startTime = show.startTime || "20:00";
  const address = show.venueAddress || `${show.city || ""}${venueShort}`;
  const ticketNote = show.soldOut
    ? "本场票务已售罄，请务必通过原购票平台核对入场电子票与实名信息，谨防非官方渠道溢价票。"
    : show.priceRange
      ? `官方参考票价 ¥${show.priceRange}，开演前确认原购票平台实名入场与电子票二维码，提前截图防场内信号弱。`
      : "开演前确认原购票平台实名入场与电子票二维码，进场前提前调出订单页防信号波动。";

  return {
    headline: `怎么去 ${venueShort || `${show.city}现场`}<br/>时间定位一图看懂`,
    subtitle: `${weekday || "开演日"}晚间场馆周边车流密集，建议优先乘坐公共交通并预留步行时间`,
    steps: [
      {
        num: "01",
        title: "地图直接搜场馆全称",
        detail: `高德 / 百度地图搜索「${venueShort || show.venueName}」，核对地址：${address}，避免同名分店走错馆。`,
      },
      {
        num: "02",
        title: `建议提前 45–60 分钟到达`,
        detail: `演出 ${startTime} 开演，${weekday ? `${weekday}` : "当天"}晚间安检与核验排队较集中，提前到场更能从容选位。`,
      },
      {
        num: "03",
        title: "核对票务与散场返程",
        detail: ticketNote,
      },
    ],
    tip: `预计 22:00 前后散场，建议提前看好回程地铁末班车时刻；若不赶车可在场馆周边稍坐 15 分钟避开打车高峰。`,
  };
}

export function buildSlidesData({ show, albums = [], footprints = [], transitInfo = null, now = new Date() }) {
  const artist = cleanArtistHeadline(show);
  const city = show.city || "同城";
  const cnDate = formatCnDate(show.date);
  const shortDate = formatShortDotDate(show.date);
  const weekday = formatWeekday(show.date);
  const weekend = isWeekendDate(show.date);
  const venueShort = cleanVenueShort(show.venueName);
  const countdownDays = computeCountdownDays(show.date, now);
  const countdownNum = countdownDays === null ? "SOON" : String(countdownDays).padStart(2, "0");
  const countdownUnit = countdownDays === 0 ? "今晚" : "天后";
  const bucketed = bucketAlbumsForSlides(albums);

  const defaultTransit = buildDefaultTransitSteps({ show, weekday, venueShort });
  const transit = {
    headline: transitInfo?.headline || defaultTransit.headline,
    subtitle: transitInfo?.subtitle || defaultTransit.subtitle,
    steps: Array.isArray(transitInfo?.steps) && transitInfo.steps.length >= 2 ? transitInfo.steps.slice(0, 3) : defaultTransit.steps,
    tip: transitInfo?.tip || defaultTransit.tip,
  };

  const sampleTracks = bucketed.coreAlbums.flatMap(a => a.tracks).filter(Boolean).slice(0, 3);

  return {
    artist,
    city,
    cnDate,
    shortDate,
    weekday,
    weekend,
    startTime: show.startTime || "20:00",
    venueShort: venueShort || show.venueName || `${city}现场`,
    venueAddress: show.venueAddress || "",
    priceRange: show.priceRange || "",
    soldOut: Boolean(show.soldOut),
    showTitle: show.title || `${artist} ${city}站`,
    countdownDays,
    countdownNum,
    countdownUnit,
    bucketed,
    transit,
    footprints: footprints.slice(0, 9),
    footprintsTotal: Math.max(footprints.length, 15),
    sampleTracks,
  };
}

async function fileUrlOrPathToDataUrl(urlOrPath) {
  if (!urlOrPath) return null;
  const localPath = urlOrPath.startsWith("file://") ? fileURLToPath(urlOrPath) : urlOrPath;
  if (!existsSync(localPath)) return null;
  const buf = await fs.readFile(localPath);
  const ext = path.extname(localPath).toLowerCase();
  const mime = ext === ".png" ? "image/png" : ext === ".webp" ? "image/webp" : "image/jpeg";
  return `data:${mime};base64,${buf.toString("base64")}`;
}

const BASE_CSS = `
  * { box-sizing: border-box; margin: 0; padding: 0; }
  html, body {
    width: 1080px;
    height: 1440px;
    overflow: hidden;
    background: #0A0A0D;
    color: #F4F1EA;
    font-family: "PingFang SC", "Hiragino Sans GB", -apple-system, BlinkMacSystemFont, sans-serif;
    -webkit-font-smoothing: antialiased;
  }
  .slide {
    position: relative;
    width: 1080px;
    height: 1440px;
    overflow: hidden;
    background: #0A0A0D;
    display: flex;
    flex-direction: column;
    padding: 64px 64px 56px;
  }
  .bg-glow {
    position: absolute;
    inset: 0;
    pointer-events: none;
    background:
      radial-gradient(ellipse 85% 42% at 50% -6%, rgba(232, 198, 134, 0.20), transparent 68%),
      radial-gradient(ellipse 65% 45% at 88% 92%, rgba(74, 114, 158, 0.16), transparent 65%),
      linear-gradient(180deg, #0D0D11 0%, #09090C 100%);
  }
  .beam {
    position: absolute;
    top: -120px;
    width: 240px;
    height: 920px;
    background: linear-gradient(180deg, rgba(240, 206, 146, 0.11) 0%, rgba(240, 206, 146, 0.02) 55%, transparent 100%);
    filter: blur(26px);
    transform-origin: top center;
    pointer-events: none;
  }
  .beam.b1 { left: 140px; transform: rotate(-16deg); }
  .beam.b2 { right: 140px; transform: rotate(16deg); }
  .content {
    position: relative;
    z-index: 2;
    display: flex;
    flex-direction: column;
    height: 100%;
  }
  .topbar {
    display: flex;
    justify-content: space-between;
    align-items: center;
    padding-bottom: 22px;
    border-bottom: 1px solid rgba(244, 241, 234, 0.14);
    margin-bottom: 36px;
  }
  .kicker {
    display: flex;
    align-items: center;
    gap: 12px;
    font-size: 22px;
    font-weight: 600;
    letter-spacing: 2.5px;
    color: #E7C88B;
  }
  .kicker .dot {
    width: 10px;
    height: 10px;
    border-radius: 999px;
    background: #E7C88B;
    box-shadow: 0 0 12px rgba(231, 200, 139, 0.75);
  }
  .page-num {
    font-family: "SF Mono", Menlo, monospace;
    font-size: 22px;
    font-weight: 600;
    letter-spacing: 2px;
    color: rgba(244, 241, 234, 0.56);
  }
  .h1 {
    font-size: 56px;
    font-weight: 800;
    line-height: 1.2;
    letter-spacing: -0.5px;
    color: #FAF7F0;
    display: -webkit-box;
    -webkit-line-clamp: 2;
    -webkit-box-orient: vertical;
    overflow: hidden;
  }
  .h2 {
    font-size: 48px;
    font-weight: 800;
    line-height: 1.22;
    letter-spacing: -0.3px;
    color: #FAF7F0;
  }
  .sub {
    font-size: 25px;
    line-height: 1.5;
    color: rgba(244, 241, 234, 0.72);
    margin-top: 14px;
  }
  .serif-num {
    font-family: "Songti SC", "Didot", Georgia, serif;
    font-style: italic;
    font-weight: 600;
  }
  .card {
    background: rgba(255, 255, 255, 0.045);
    border: 1px solid rgba(244, 241, 234, 0.12);
    border-radius: 28px;
  }
  .card-warm {
    background: linear-gradient(135deg, rgba(231, 200, 139, 0.12) 0%, rgba(255, 255, 255, 0.03) 100%);
    border: 1px solid rgba(231, 200, 139, 0.28);
    border-radius: 28px;
  }
  .pill {
    display: inline-flex;
    align-items: center;
    padding: 7px 16px;
    border-radius: 999px;
    font-size: 21px;
    font-weight: 600;
    background: rgba(244, 241, 234, 0.09);
    border: 1px solid rgba(244, 241, 234, 0.14);
    color: #F4F1EA;
  }
  .pill-gold {
    background: rgba(231, 200, 139, 0.16);
    border: 1px solid rgba(231, 200, 139, 0.36);
    color: #F3D9A4;
  }
  .footer {
    margin-top: auto;
    padding-top: 24px;
    border-top: 1px solid rgba(244, 241, 234, 0.12);
    display: flex;
    justify-content: space-between;
    align-items: center;
    font-size: 21px;
    color: rgba(244, 241, 234, 0.55);
  }
  .brand-mark {
    display: flex;
    align-items: center;
    gap: 10px;
    color: rgba(244, 241, 234, 0.78);
    font-weight: 600;
    letter-spacing: 1px;
  }
  .brand-badge {
    display: inline-block;
    padding: 4px 12px;
    border-radius: 8px;
    background: rgba(231, 200, 139, 0.16);
    border: 1px solid rgba(231, 200, 139, 0.35);
    color: #E7C88B;
    font-size: 18px;
    letter-spacing: 1.2px;
  }
  .phone-frame {
    position: relative;
    border-radius: 44px;
    overflow: hidden;
    border: 3px solid rgba(244, 241, 234, 0.22);
    box-shadow: 0 28px 64px rgba(0, 0, 0, 0.65), 0 0 0 8px rgba(255, 255, 255, 0.03);
    background: #070709;
  }
  .phone-frame > img.raw-shot {
    display: block;
    width: 100%;
    height: 100%;
    object-fit: cover;
  }
  .ios-status {
    position: relative;
    z-index: 5;
    display: flex;
    justify-content: space-between;
    align-items: center;
    padding: 16px 24px 10px;
    font-size: 15px;
    font-weight: 700;
    color: #fff;
  }
  .ios-island {
    width: 96px;
    height: 26px;
    border-radius: 16px;
    background: #000;
  }
`;

function wrapSlide(bodyHtml) {
  return `<!DOCTYPE html>
<html lang="zh-CN">
<head>
<meta charset="utf-8" />
<style>${BASE_CSS}</style>
</head>
<body>
  <div class="slide">
    <div class="bg-glow"></div>
    <div class="beam b1"></div>
    <div class="beam b2"></div>
    <div class="content">
      ${bodyHtml}
    </div>
  </div>
</body>
</html>`;
}

function renderTossPhoneHtml({ data, albumDataUrls, rawScreenshot }) {
  if (rawScreenshot) {
    return `<div class="phone-frame" style="width:392px; height:846px;"><img class="raw-shot" src="${rawScreenshot}" /></div>`;
  }
  const featured = data.bucketed.coreAlbums[0] || { cleanTitle: data.artist, year: "", trackCount: 10 };
  const covers = albumDataUrls.length > 0 ? albumDataUrls : [];
  const placements = [
    { top: 108, left: 32, size: 96, rot: -19, z: 2, op: 0.92 },
    { top: 146, left: 262, size: 92, rot: 22, z: 2, op: 0.9 },
    { top: 230, left: 142, size: 112, rot: -8, z: 4, op: 0.98 },
    { top: 274, left: 212, size: 108, rot: 14, z: 5, op: 1.0 },
    { top: 324, left: 82, size: 118, rot: -15, z: 6, op: 1.0 },
    { top: 368, left: 174, size: 126, rot: 6, z: 7, op: 1.0 },
    { top: 478, left: 66, size: 96, rot: 18, z: 3, op: 0.94 },
    { top: 510, left: 220, size: 94, rot: -21, z: 3, op: 0.9 },
  ];
  const flyingCards = placements
    .map((p, idx) => {
      const src = covers[idx % Math.max(1, covers.length)];
      if (!src) return "";
      return `<img src="${src}" style="position:absolute; top:${p.top}px; left:${p.left}px; width:${p.size}px; height:${p.size}px; border-radius:14px; object-fit:cover; transform:rotate(${p.rot}deg); z-index:${p.z}; opacity:${p.op}; box-shadow:0 16px 32px rgba(0,0,0,0.45); border:1px solid rgba(255,255,255,0.22);" />`;
    })
    .join("");

  const bars = [10, 14, 18, 12, 22, 16, 26, 20, 30, 18, 24, 34, 22, 42, 30, 48, 36, 56, 40, 32, 24, 18, 14, 10]
    .map(
      (h, i) =>
        `<div style="width:4px; height:${h}px; border-radius:999px; background:${i === 17 ? "#FFFFFF" : "rgba(255,255,255,0.48)"};"></div>`
    )
    .join("");

  return `
    <div class="phone-frame" style="width:392px; height:846px; background:linear-gradient(180deg, #9B95A3 0%, #6D6674 42%, #292630 82%, #18171D 100%); display:flex; flex-direction:column;">
      <div class="ios-status">
        <span>09:41</span>
        <div class="ios-island"></div>
        <span style="font-size:13px;">5G 100%</span>
      </div>
      <div style="display:flex; justify-content:space-between; align-items:center; padding:8px 20px 0;">
        <div style="width:38px; height:38px; border-radius:999px; background:rgba(0,0,0,0.26); display:flex; align-items:center; justify-content:center; font-size:18px;">✕</div>
        <div style="text-align:center; max-width:240px;">
          <div style="font-size:17px; font-weight:700; color:#fff; white-space:nowrap; overflow:hidden; text-overflow:ellipsis;">${escapeHtml(featured.cleanTitle)}</div>
          <div style="font-size:13px; color:rgba(255,255,255,0.74); margin-top:2px;">${escapeHtml(data.artist)}${featured.year ? ` · ${featured.year}` : ""}</div>
        </div>
        <div style="width:38px; height:38px; border-radius:999px; background:rgba(0,0,0,0.26); display:flex; align-items:center; justify-content:center; font-size:16px;">⊞</div>
      </div>

      <div style="position:relative; flex:1; overflow:hidden;">
        ${flyingCards}
      </div>

      <div style="padding:0 24px 28px; display:flex; flex-direction:column; align-items:center; gap:18px;">
        <div style="display:flex; align-items:flex-end; justify-content:center; gap:8px; height:58px;">
          ${bars}
        </div>
        <div style="display:flex; align-items:center; gap:12px;">
          <div style="padding:13px 26px; border-radius:999px; background:#F6F5F2; color:#111; font-size:16px; font-weight:700; box-shadow:0 10px 24px rgba(0,0,0,0.35);">⇄ 帮我挑一张</div>
          <div style="width:46px; height:46px; border-radius:999px; background:rgba(255,255,255,0.16); border:1px solid rgba(255,255,255,0.22); display:flex; align-items:center; justify-content:center; font-size:18px;">🎧</div>
        </div>
      </div>
    </div>
  `;
}

function renderCurrentShowPhoneHtml({ data, posterDataUrl, rawScreenshot }) {
  if (rawScreenshot) {
    return `<div class="phone-frame" style="width:360px; height:760px;"><img class="raw-shot" src="${rawScreenshot}" /></div>`;
  }
  return `
    <div class="phone-frame" style="width:360px; height:760px; background:radial-gradient(ellipse 100% 45% at 50% 10%, rgba(232,188,120,0.34), #130E0A 52%, #070709 78%); display:flex; flex-direction:column;">
      <div class="ios-status">
        <span>09:41</span>
        <div class="ios-island" style="width:86px; height:23px;"></div>
        <span style="font-size:12px;">5G</span>
      </div>
      <div style="display:flex; justify-content:space-between; align-items:center; padding:6px 20px 0;">
        <div style="display:flex; align-items:center; gap:10px;">
          <span style="font-size:24px; font-weight:800; color:#fff;">当前</span>
          <span style="padding:4px 10px; border-radius:999px; background:rgba(255,255,255,0.12); font-size:12px; color:#F3D9A4;">${escapeHtml(data.city)}</span>
        </div>
        <div style="display:flex; gap:8px;">
          <div style="width:30px; height:30px; border-radius:999px; background:rgba(255,255,255,0.12); display:flex; align-items:center; justify-content:center; font-size:14px;">⚙</div>
          <div style="width:30px; height:30px; border-radius:999px; background:rgba(255,255,255,0.12); display:flex; align-items:center; justify-content:center; font-size:16px;">+</div>
        </div>
      </div>

      <div style="display:flex; justify-content:center; margin-top:20px;">
        <div style="width:160px; height:214px; border-radius:12px; overflow:hidden; box-shadow:0 20px 44px rgba(0,0,0,0.75); border:1px solid rgba(255,255,255,0.2);">
          ${posterDataUrl ? `<img src="${posterDataUrl}" style="width:100%; height:100%; object-fit:cover; display:block;" />` : ""}
        </div>
      </div>

      <div style="padding:20px 22px 0; flex:1; display:flex; flex-direction:column;">
        <div style="display:flex; align-items:flex-end; gap:10px;">
          <span class="serif-num" style="font-size:70px; line-height:0.9; color:#FAF7F0;">${escapeHtml(data.countdownNum)}</span>
          <div style="padding-bottom:6px;">
            <div style="font-size:18px; font-weight:700; color:#FAF7F0;">${escapeHtml(data.countdownUnit)}</div>
            <div style="font-size:13px; color:rgba(244,241,234,0.62); margin-top:2px;">${escapeHtml(data.cnDate)} ${escapeHtml(data.weekday)} ${escapeHtml(data.startTime)}</div>
          </div>
        </div>
        <div style="height:1px; background:rgba(255,255,255,0.22); margin:16px 0 12px;"></div>
        <div style="font-size:18px; font-weight:700; color:#fff; line-height:1.35; display:-webkit-box; -webkit-line-clamp:2; -webkit-box-orient:vertical; overflow:hidden;">
          ${escapeHtml(data.showTitle)}
        </div>
        <div style="margin-top:16px; padding:13px 0; border-radius:999px; background:#F6F5F2; color:#111; text-align:center; font-size:16px; font-weight:700;">
          ▶ 听几首
        </div>

        <div style="display:grid; grid-template-columns:1fr 1fr; gap:10px; margin-top:16px;">
          <div style="padding:14px; border-radius:16px; background:rgba(255,255,255,0.07); border:1px solid rgba(255,255,255,0.08);">
            <div style="display:flex; justify-content:space-between; font-size:13px;">
              <span style="font-weight:700;">同行</span>
              <span style="color:rgba(255,255,255,0.48);">和谁去</span>
            </div>
            <div style="margin-top:24px; width:24px; height:24px; border-radius:999px; background:linear-gradient(135deg,#8EAAD8,#5C739C); display:flex; align-items:center; justify-content:center; font-size:11px;">我</div>
          </div>
          <div style="padding:14px; border-radius:16px; background:rgba(255,255,255,0.07); border:1px solid rgba(255,255,255,0.08);">
            <div style="display:flex; justify-content:space-between; font-size:13px;">
              <span style="font-weight:700;">歌单</span>
              <span style="color:rgba(255,255,255,0.48);">加一首</span>
            </div>
            <div style="margin-top:26px; font-size:14px; color:rgba(255,255,255,0.45);">♪ ${data.bucketed.totalCount} 张发行</div>
          </div>
        </div>
      </div>
    </div>
  `;
}

function renderFootprintsPhoneHtml({ data, footprintDataUrls, rawScreenshot }) {
  if (rawScreenshot) {
    return `<div class="phone-frame" style="width:360px; height:760px;"><img class="raw-shot" src="${rawScreenshot}" /></div>`;
  }
  const cells = data.footprints
    .slice(0, 9)
    .map((fp, idx) => {
      const src = footprintDataUrls[idx];
      const dotDate = formatShortDotDate(String(fp.dateISO || "").slice(0, 10));
      return `
        <div>
          <div style="width:100%; aspect-ratio:3/4; border-radius:10px; overflow:hidden; background:#1B1B22; border:1px solid rgba(255,255,255,0.12);">
            ${src ? `<img src="${src}" style="width:100%; height:100%; object-fit:cover; display:block;" />` : ""}
          </div>
          <div style="display:flex; justify-content:space-between; font-size:11px; color:rgba(244,241,234,0.62); margin-top:5px;">
            <span>${escapeHtml(dotDate)}</span>
            <span>${escapeHtml(fp.city || "")}</span>
          </div>
        </div>
      `;
    })
    .join("");

  return `
    <div class="phone-frame" style="width:360px; height:760px; background:#09090C; display:flex; flex-direction:column;">
      <div class="ios-status">
        <span>09:41</span>
        <div class="ios-island" style="width:86px; height:23px;"></div>
        <span style="font-size:12px;">5G</span>
      </div>
      <div style="padding:12px 18px 0;">
        <div style="display:flex; justify-content:space-between; align-items:baseline;">
          <span style="font-size:21px; font-weight:800; color:#fff;">全部现场</span>
          <span style="font-size:13px; color:rgba(255,255,255,0.52);">${data.footprintsTotal} 场</span>
        </div>
        <div style="display:flex; align-items:baseline; gap:10px; margin:10px 0 14px;">
          <span style="font-size:28px; font-weight:300; letter-spacing:1px; color:#FAF7F0;">2026</span>
          <span style="font-size:13px; color:rgba(255,255,255,0.5);">10 场</span>
        </div>
        <div style="display:grid; grid-template-columns:repeat(3, 1fr); gap:12px 10px;">
          ${cells}
        </div>
      </div>
    </div>
  `;
}

export async function renderShowStartSlides({
  stagingDir,
  show,
  albums = [],
  footprints = [],
  posterPathOrUrl = null,
  transitInfo = null,
  now = new Date(),
  outDir = null,
}) {
  const slidesDir = outDir || path.join(stagingDir, "slides");
  await fs.mkdir(slidesDir, { recursive: true });

  const data = buildSlidesData({ show, albums, footprints, transitInfo, now });

  const posterDataUrl = await fileUrlOrPathToDataUrl(posterPathOrUrl || show.coverImageURL);
  const albumDataUrls = (
    await Promise.all(albums.map(a => fileUrlOrPathToDataUrl(a.artworkURL)))
  ).filter(Boolean);

  const coreAlbumImgs = await Promise.all(
    data.bucketed.coreAlbums.map(a => fileUrlOrPathToDataUrl(a.artworkURL))
  );
  const extraAlbumImgs = await Promise.all(
    data.bucketed.extraReleases.map(a => fileUrlOrPathToDataUrl(a.artworkURL))
  );
  const footprintDataUrls = await Promise.all(
    data.footprints.map(fp => fileUrlOrPathToDataUrl(fp.coverImageURL))
  );

  // Reuse real simulator screenshots if they already exist in stagingDir; otherwise render crisp native HTML mockups.
  const rawToss = await fileUrlOrPathToDataUrl(path.join(stagingDir, "qa-scene1-toss.png"));
  const rawCurrent = await fileUrlOrPathToDataUrl(path.join(stagingDir, "qa-scene2-current.png"));
  const rawFootprints = await fileUrlOrPathToDataUrl(path.join(stagingDir, "qa-scene3-footprints.png"));

  const statusPill = data.soldOut
    ? "已售罄场次 · 买到票必存"
    : data.priceRange
      ? `官方参考票价 ¥${escapeHtml(data.priceRange)}`
      : "热门演出 · 看前必存";

  const coreAlbumsHtml = data.bucketed.coreAlbums
    .map((alb, idx) => {
      const img = coreAlbumImgs[idx] || posterDataUrl || "";
      const roleLabels = ["入坑必听代表作", "经典曲目重温", "高频必刷收录"];
      const badge = [alb.year, alb.trackCount ? `${alb.trackCount}首` : null].filter(Boolean).join(" · ") || "代表发行";
      const trackPills = alb.tracks
        .map(t => `<span class="pill" style="padding:6px 14px; font-size:20px;">${escapeHtml(t)}</span>`)
        .join("");

      return `
        <div class="card" style="padding:26px; display:flex; gap:26px; align-items:center;">
          <img src="${img}" style="width:206px; height:206px; border-radius:20px; object-fit:cover; border:1px solid rgba(255,255,255,0.16); flex-shrink:0;" />
          <div style="flex:1; min-width:0;">
            <div style="display:flex; align-items:center; gap:12px;">
              <span class="pill pill-gold" style="padding:5px 14px; font-size:19px;">${escapeHtml(badge)}</span>
              <span style="font-size:20px; color:rgba(244,241,234,0.58);">${roleLabels[idx] || "必听收录"}</span>
            </div>
            <div style="font-size:32px; font-weight:800; margin-top:10px; color:#FAF7F0; white-space:nowrap; overflow:hidden; text-overflow:ellipsis;">《${escapeHtml(alb.cleanTitle)}》</div>
            <div style="display:flex; flex-wrap:wrap; gap:10px; margin-top:16px;">
              ${trackPills || `<span class="pill" style="padding:6px 14px; font-size:20px;">${escapeHtml(alb.cleanTitle)}</span>`}
            </div>
          </div>
        </div>
      `;
    })
    .join("");

  const extraGridHtml = data.bucketed.extraReleases
    .map((alb, idx) => {
      const img = extraAlbumImgs[idx] || posterDataUrl || "";
      const meta = [alb.year, alb.isSingle ? "Single / EP" : `${alb.trackCount || ""}首`].filter(Boolean).join(" · ");
      return `
        <div class="card" style="padding:16px; border-radius:22px;">
          <img src="${img}" style="width:100%; aspect-ratio:1/1; border-radius:14px; object-fit:cover; display:block;" />
          <div style="font-size:23px; font-weight:800; margin-top:12px; white-space:nowrap; overflow:hidden; text-overflow:ellipsis;">《${escapeHtml(alb.cleanTitle)}》</div>
          <div style="font-size:18px; color:rgba(244,241,234,0.62); margin-top:4px; white-space:nowrap; overflow:hidden; text-overflow:ellipsis;">${escapeHtml(meta || data.artist)}</div>
        </div>
      `;
    })
    .join("");

  const transitStepsHtml = data.transit.steps
    .map(
      (step, idx) => `
      <div class="card" style="padding:26px 30px; display:flex; gap:24px; align-items:flex-start;">
        <div style="min-width:64px; height:64px; border-radius:20px; background:rgba(231,200,139,0.18); border:1px solid rgba(231,200,139,0.42); display:flex; align-items:center; justify-content:center; font-size:26px; font-weight:800; color:#F3D9A4;">${escapeHtml(step.num || String(idx + 1).padStart(2, "0"))}</div>
        <div>
          <div style="font-size:28px; font-weight:800; color:#FAF7F0;">${escapeHtml(step.title)}</div>
          <div style="font-size:22px; color:rgba(244,241,234,0.78); margin-top:8px; line-height:1.52;">${escapeHtml(step.detail)}</div>
        </div>
      </div>
    `
    )
    .join("");

  const checkHeadline = data.weekend
    ? `周末奔赴${escapeHtml(data.city)}现场<br/>出门前核对这 5 件事`
    : `下班直奔${escapeHtml(data.city)}看演<br/>出门前核对这 5 件事`;

  const slides = [
    // Slide 1: Cover
    {
      name: "slide-01-cover.png",
      html: `<!DOCTYPE html>
<html lang="zh-CN">
<head>
<meta charset="utf-8" />
<style>
  ${BASE_CSS}
  .cover-backdrop {
    position: absolute;
    inset: -40px;
    background-image: url("${posterDataUrl || ""}");
    background-size: cover;
    background-position: center 22%;
    filter: blur(42px) brightness(0.32) saturate(1.1);
    transform: scale(1.08);
    z-index: 0;
  }
  .cover-scrim {
    position: absolute;
    inset: 0;
    background:
      radial-gradient(ellipse 90% 48% at 50% 6%, rgba(231, 200, 139, 0.22), transparent 62%),
      linear-gradient(180deg, rgba(10,10,13,0.52) 0%, rgba(10,10,13,0.42) 44%, rgba(10,10,13,0.94) 76%, #09090C 100%);
    z-index: 1;
  }
  .poster-stage {
    position: relative;
    display: flex;
    align-items: center;
    justify-content: center;
    margin: 4px 0 32px;
    height: 650px;
  }
  .poster-card {
    position: relative;
    width: 472px;
    height: 630px;
    border-radius: 26px;
    overflow: hidden;
    border: 2px solid rgba(244, 241, 234, 0.25);
    box-shadow: 0 36px 80px rgba(0, 0, 0, 0.72), 0 0 40px rgba(231, 200, 139, 0.14);
  }
  .poster-card img {
    width: 100%;
    height: 100%;
    object-fit: cover;
    display: block;
  }
  .float-badge-left {
    position: absolute;
    left: 6px;
    top: 44px;
    width: 222px;
    padding: 20px 22px;
    border-radius: 24px;
    background: rgba(15, 16, 22, 0.88);
    border: 1px solid rgba(231, 200, 139, 0.38);
    backdrop-filter: blur(12px);
    box-shadow: 0 18px 40px rgba(0,0,0,0.55);
  }
  .float-badge-right {
    position: absolute;
    right: 6px;
    bottom: 44px;
    max-width: 280px;
    min-width: 236px;
    padding: 20px 22px;
    border-radius: 24px;
    background: rgba(15, 16, 22, 0.90);
    border: 1px solid rgba(244, 241, 234, 0.20);
    backdrop-filter: blur(12px);
    box-shadow: 0 18px 40px rgba(0,0,0,0.55);
  }
  .toc-bar {
    margin-top: 24px;
    display: grid;
    grid-template-columns: repeat(3, 1fr);
    gap: 14px;
  }
  .toc-item {
    padding: 15px 18px;
    border-radius: 18px;
    background: rgba(255,255,255,0.06);
    border: 1px solid rgba(244,241,234,0.12);
    font-size: 21px;
    font-weight: 600;
    color: #F4F1EA;
    display: flex;
    align-items: center;
    gap: 10px;
  }
  .toc-idx {
    font-family: "SF Mono", Menlo, monospace;
    color: #E7C88B;
    font-size: 19px;
  }
</style>
</head>
<body>
  <div class="slide">
    <div class="cover-backdrop"></div>
    <div class="cover-scrim"></div>
    <div class="beam b1"></div>
    <div class="beam b2"></div>
    <div class="content">
      <div class="topbar">
        <div class="kicker"><span class="dot"></span>LIVEHOUSE 行前手册 · ${escapeHtml(data.city)}站</div>
        <div class="page-num">01 / 06</div>
      </div>

      <div class="poster-stage">
        <div class="poster-card">
          ${posterDataUrl ? `<img src="${posterDataUrl}" />` : ""}
        </div>
        <div class="float-badge-left">
          <div style="font-size:18px; color:rgba(244,241,234,0.62); letter-spacing:1.5px;">开演倒计时</div>
          <div style="display:flex; align-items:baseline; gap:8px; margin-top:6px;">
            <span class="serif-num" style="font-size:74px; line-height:0.95; color:#F3D9A4;">${escapeHtml(data.countdownNum)}</span>
            <span style="font-size:25px; font-weight:700; color:#FAF7F0;">${escapeHtml(data.countdownUnit)}</span>
          </div>
          <div style="font-size:19px; color:#E7C88B; margin-top:8px; font-weight:600;">${escapeHtml(data.shortDate)} ${escapeHtml(data.weekday)} ${escapeHtml(data.startTime)}</div>
        </div>
        <div class="float-badge-right">
          <div style="font-size:18px; color:rgba(244,241,234,0.62); letter-spacing:1px;">演出场馆</div>
          <div style="font-size:23px; font-weight:800; color:#FAF7F0; margin-top:6px; line-height:1.3;">${escapeHtml(data.venueShort)}</div>
          <div style="font-size:18px; color:rgba(244,241,234,0.74); margin-top:6px;">${escapeHtml(data.city)} · 现场实操指南</div>
        </div>
      </div>

      <div>
        <div style="display:flex; align-items:center; gap:14px; margin-bottom:14px;">
          <span class="pill pill-gold">${statusPill}</span>
          <span class="pill">6 页行前全攻略</span>
        </div>
        <div class="h1">${escapeHtml(data.artist)} · ${escapeHtml(data.city)}站行前手册</div>
        <div class="sub" style="font-size:26px; color:rgba(244,241,234,0.82); margin-top:10px; white-space:nowrap; overflow:hidden; text-overflow:ellipsis;">
          场馆定位与到场路线 · ${data.bucketed.totalCount} 张专辑预习 · 入场防踩坑清单
        </div>

        <div class="toc-bar">
          <div class="toc-item"><span class="toc-idx">02</span>场馆与时间线</div>
          <div class="toc-item"><span class="toc-idx">03-04</span>${data.bucketed.totalCount}张专辑预习</div>
          <div class="toc-item"><span class="toc-idx">05-06</span>入场&足迹留档</div>
        </div>
      </div>

      <div class="footer">
        <div class="brand-mark"><span class="brand-badge">开场前</span> BeforeShow 现场行前志</div>
        <div style="color:#E7C88B; font-weight:600;">向右滑动看完整攻略 →</div>
      </div>
    </div>
  </div>
</body>
</html>`,
    },

    // Slide 2: Venue & Transit
    {
      name: "slide-02-transit.png",
      html: wrapSlide(`
        <div class="topbar">
          <div class="kicker"><span class="dot"></span>02 · 场馆定位与到场指南</div>
          <div class="page-num">02 / 06</div>
        </div>

        <div class="h2">${data.transit.headline}</div>
        <div class="sub">${escapeHtml(data.transit.subtitle)}</div>

        <div class="card-warm" style="padding:30px 34px; margin-top:32px;">
          <div style="display:grid; grid-template-columns: 1fr 1fr; gap:20px 28px;">
            <div>
              <div style="font-size:20px; color:#E7C88B; font-weight:600; letter-spacing:1px;">演出时间</div>
              <div style="font-size:30px; font-weight:800; margin-top:6px;">${escapeHtml(data.cnDate)} ${escapeHtml(data.weekday)}</div>
              <div style="font-size:22px; color:rgba(244,241,234,0.78); margin-top:4px;">${escapeHtml(data.startTime)} 开演${data.priceRange ? ` · 参考 ¥${escapeHtml(data.priceRange)}` : ""}</div>
            </div>
            <div>
              <div style="font-size:20px; color:#E7C88B; font-weight:600; letter-spacing:1px;">演出场馆</div>
              <div style="font-size:29px; font-weight:800; margin-top:6px; line-height:1.25;">${escapeHtml(data.venueShort)}</div>
              <div style="font-size:22px; color:rgba(244,241,234,0.78); margin-top:4px;">${escapeHtml(data.city)}</div>
            </div>
          </div>
          ${
            data.venueAddress
              ? `<div style="margin-top:22px; padding-top:18px; border-top:1px solid rgba(231,200,139,0.22); font-size:22px; color:rgba(244,241,234,0.88); line-height:1.45;">📍 ${escapeHtml(data.venueAddress)}</div>`
              : ""
          }
        </div>

        <div style="margin-top:30px; display:flex; flex-direction:column; gap:20px;">
          ${transitStepsHtml}
        </div>

        <div style="margin-top:24px; padding:22px 26px; border-radius:20px; background:rgba(98, 152, 212, 0.12); border:1px solid rgba(120, 174, 232, 0.28); font-size:22px; color:rgba(244,241,234,0.88); line-height:1.5;">
          💡 <strong>贴心提醒：</strong>${escapeHtml(data.transit.tip)}
        </div>

        <div class="footer">
          <div class="brand-mark"><span class="brand-badge">开场前</span> ${escapeHtml(data.artist)} · ${escapeHtml(data.city)}站</div>
          <div>下一页：核心专辑预习清单 →</div>
        </div>
      `),
    },

    // Slide 3: Core Albums
    {
      name: "slide-03-albums.png",
      html: wrapSlide(`
        <div class="topbar">
          <div class="kicker"><span class="dot"></span>03 · 开演前听歌预习 · 核心专辑</div>
          <div class="page-num">03 / 06</div>
        </div>

        <div class="h2">进场前必刷的 ${data.bucketed.coreAlbums.length} 张专辑<br/>把合唱旋律先捡回来</div>
        <div class="sub">巡演具体曲目以现场为准，先把 ${escapeHtml(data.artist)} 的核心发行重温一遍</div>

        <div style="margin-top:32px; display:flex; flex-direction:column; gap:22px;">
          ${coreAlbumsHtml}
        </div>

        <div style="margin-top:24px; padding:22px 26px; border-radius:20px; background:rgba(231,200,139,0.10); border:1px solid rgba(231,200,139,0.25); font-size:22px; color:rgba(244,241,234,0.88); line-height:1.5;">
          🎧 <strong>预习建议：</strong>开演前每天通勤重温 1 张，前奏一响就能跟上全场节奏。
        </div>

        <div class="footer">
          <div class="brand-mark"><span class="brand-badge">开场前</span> ${escapeHtml(data.artist)} · ${escapeHtml(data.city)}站</div>
          <div>下一页：更多发行 & 冲天抛洒 →</div>
        </div>
      `),
    },

    // Slide 4: Singles + Toss Showcase
    {
      name: "slide-04-toss.png",
      html: wrapSlide(`
        <div class="topbar">
          <div class="kicker"><span class="dot"></span>04 · 曲库补全 & 预习仪式感</div>
          <div class="page-num">04 / 06</div>
        </div>

        <div class="h2">不知道从哪张听起？<br/>把 ${data.bucketed.totalCount} 张封面直接抛起来抓</div>
        <div class="sub">这几张单曲与收录也很适合在开演前单曲循环</div>

        <div style="margin-top:32px; display:grid; grid-template-columns: 420px 1fr; gap:34px; align-items:stretch;">
          <div style="display:flex; flex-direction:column; align-items:center;">
            ${renderTossPhoneHtml({ data, albumDataUrls, rawScreenshot: rawToss })}
          </div>

          <div style="display:flex; flex-direction:column; justify-content:space-between;">
            <div>
              <div style="font-size:22px; font-weight:700; color:#E7C88B; letter-spacing:1.2px; margin-bottom:18px;">值得补听的 ${data.bucketed.extraReleases.length} 张发行</div>
              <div style="display:grid; grid-template-columns: 1fr 1fr; gap:18px;">
                ${extraGridHtml}
              </div>
            </div>

            <div class="card-warm" style="padding:24px 26px; margin-top:20px;">
              <div style="font-size:25px; font-weight:800; color:#F3D9A4;">🎲 听歌「冲天抛洒」玩法</div>
              <div style="font-size:21px; color:rgba(244,241,234,0.84); margin-top:10px; line-height:1.55;">
                把演出导进「开场前」后，艺人全部专辑封面会在屏幕里满屏抛洒，按住停顿一秒随机抓一张开听，比干刷歌单更有期待感。
              </div>
            </div>
          </div>
        </div>

        <div class="footer">
          <div class="brand-mark"><span class="brand-badge">开场前</span> 听歌 · 挑一张 · 冲天抛洒</div>
          <div>下一页：入场防踩坑清单 →</div>
        </div>
      `),
    },

    // Slide 5: Checklist
    {
      name: "slide-05-checklist.png",
      html: wrapSlide(`
        <div class="topbar">
          <div class="kicker"><span class="dot"></span>05 · 入场防踩坑清单</div>
          <div class="page-num">05 / 06</div>
        </div>

        <div class="h2">${checkHeadline}</div>
        <div class="sub">面向准备打卡 ${escapeHtml(data.venueShort)} 观众的实操备忘</div>

        <div style="margin-top:34px; display:grid; grid-template-columns: 1fr 1fr; gap:24px;">
          <div class="card" style="padding:32px;">
            <div style="font-family:'SF Mono',Menlo,monospace; font-size:22px; color:#E7C88B; font-weight:700;">CHECK 01</div>
            <div style="font-size:30px; font-weight:800; margin-top:10px;">提前 45–60 分钟到</div>
            <div style="font-size:22px; color:rgba(244,241,234,0.76); margin-top:12px; line-height:1.55;">
              ${escapeHtml(data.startTime)} 正式开演，提前一小时左右到场核验安检最从容；站席想靠前排近距离看舞台建议再早一点排队。
            </div>
          </div>

          <div class="card" style="padding:32px;">
            <div style="font-family:'SF Mono',Menlo,monospace; font-size:22px; color:#E7C88B; font-weight:700;">CHECK 02</div>
            <div style="font-size:30px; font-weight:800; margin-top:10px;">证件 + 票夹提前备好</div>
            <div style="font-size:22px; color:rgba(244,241,234,0.76); margin-top:12px; line-height:1.55;">
              提前确认原购票平台实名入场与电子票规则，排队前调出订单页并随身带好证件，避免人多信号拥堵耽误进场。
            </div>
          </div>

          <div class="card" style="padding:32px;">
            <div style="font-family:'SF Mono',Menlo,monospace; font-size:22px; color:#E7C88B; font-weight:700;">CHECK 03</div>
            <div style="font-size:30px; font-weight:800; margin-top:10px;">洋葱式穿搭更舒服</div>
            <div style="font-size:22px; color:rgba(244,241,234,0.76); margin-top:12px; line-height:1.55;">
              散场晚间室外偏凉，场内站立人多开唱后很快升温，推荐「外套 + 舒适内搭」加好穿平底鞋，站两小时不累脚。
            </div>
          </div>

          <div class="card" style="padding:32px;">
            <div style="font-family:'SF Mono',Menlo,monospace; font-size:22px; color:#E7C88B; font-weight:700;">CHECK 04</div>
            <div style="font-size:30px; font-weight:800; margin-top:10px;">轻装 + 别带外饮</div>
            <div style="font-size:22px; color:rgba(244,241,234,0.76); margin-top:12px; line-height:1.55;">
              Livehouse 安检通常限制自带瓶装饮品与大件行李，尽量背斜挎小包解放双手；带上满电充电宝留到最后安可。
            </div>
          </div>
        </div>

        <div class="card-warm" style="padding:32px 34px; margin-top:24px;">
          <div style="font-family:'SF Mono',Menlo,monospace; font-size:21px; color:#E7C88B; font-weight:700;">CHECK 05 · 散场节奏</div>
          <div style="font-size:27px; font-weight:800; margin-top:8px;">错峰离场 & 留住现场记忆</div>
          <div style="font-size:22px; color:rgba(244,241,234,0.82); margin-top:8px; line-height:1.5;">
            散场瞬间场馆出口与打车点位容易排队，不赶末班车的话可以在周边稍坐 15 分钟顺便整理刚拍的返图和心仪歌单。
          </div>
        </div>

        <div class="footer">
          <div class="brand-mark"><span class="brand-badge">开场前</span> ${escapeHtml(data.artist)} · ${escapeHtml(data.city)}站</div>
          <div>最后一页：倒计时 & 年度海报墙 →</div>
        </div>
      `),
    },

    // Slide 6: Countdown + Footprints + CTA
    {
      name: "slide-06-beforeshow.png",
      html: wrapSlide(`
        <div class="topbar">
          <div class="kicker"><span class="dot"></span>06 · 从倒计时到年度足迹</div>
          <div class="page-num">06 / 06</div>
        </div>

        <div class="h2">一场演出的快乐<br/>从倒计时开始，在足迹里延续</div>
        <div class="sub">开演前每天看一眼倒计时升温，散场后把每一张海报都留成自己的现场档案</div>

        <div style="margin-top:34px; display:grid; grid-template-columns: 1fr 1fr; gap:36px; align-items:start;">
          <div style="display:flex; flex-direction:column; align-items:center;">
            ${renderCurrentShowPhoneHtml({ data, posterDataUrl, rawScreenshot: rawCurrent })}
            <div style="margin-top:18px; text-align:center;">
              <div style="font-size:26px; font-weight:800; color:#F3D9A4;">当前现场 · 倒计时</div>
              <div style="font-size:20px; color:rgba(244,241,234,0.68); margin-top:4px;">倒计时 / 听歌 / 同行一目了然</div>
            </div>
          </div>

          <div style="display:flex; flex-direction:column; align-items:center;">
            ${renderFootprintsPhoneHtml({ data, footprintDataUrls, rawScreenshot: rawFootprints })}
            <div style="margin-top:18px; text-align:center;">
              <div style="font-size:26px; font-weight:800; color:#F3D9A4;">足迹 · 全部现场海报墙</div>
              <div style="font-size:20px; color:rgba(244,241,234,0.68); margin-top:4px;">一年看过的每一场演出完整留档</div>
            </div>
          </div>
        </div>

        <div class="card-warm" style="margin-top:26px; padding:22px 30px;">
          <div style="font-size:26px; font-weight:800; color:#FAF7F0;">💬 去${escapeHtml(data.city)}看${escapeHtml(data.artist)}，你最想在现场听到哪一首？</div>
          <div style="font-size:21px; color:rgba(244,241,234,0.78); margin-top:6px;">评论区留歌名 + 蹲同场搭子，散场一起交流现场感受</div>
        </div>

        <div class="footer">
          <div class="brand-mark"><span class="brand-badge">开场前</span> BeforeShow · 记录每一次现场</div>
          <div style="color:#E7C88B;">收藏备用 · 现场见</div>
        </div>
      `),
    },
  ];

  const { chromium } = require("playwright-core");
  const executablePath = process.env.CHROME_PATH || (existsSync(DEFAULT_CHROME_PATH) ? DEFAULT_CHROME_PATH : undefined);
  const browser = await chromium.launch({
    executablePath,
    headless: true,
  });

  try {
    const page = await browser.newPage({
      viewport: { width: 1080, height: 1440 },
      deviceScaleFactor: 1,
    });
    const slidePaths = [];
    for (const slide of slides) {
      await page.setContent(slide.html, { waitUntil: "load" });
      await page.evaluate(() => document.fonts?.ready);
      const outPath = path.join(slidesDir, slide.name);
      await page.screenshot({ path: outPath, type: "png" });
      slidePaths.push(outPath);
    }
    return {
      slidesDir,
      slidePaths,
      coverPath: slidePaths[0],
      usedSimulatorScreenshots: Boolean(rawToss && rawCurrent && rawFootprints),
    };
  } finally {
    await browser.close();
  }
}

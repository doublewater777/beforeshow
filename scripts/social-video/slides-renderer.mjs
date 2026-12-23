// Renders a 6-page 1080x1440 (3:4) dark-editorial "LIVEHOUSE 行前手册" multi-image carousel
// for Xiaohongshu & Weibo using headless Chrome via playwright-core (zero iOS Simulator overhead).
//
// 70/30 organic-traffic + conversion architecture:
// - P1 (Cover), P2 (Venue & Arrival), P3 (Core Albums), P5 (Entry Checklist): clean, high-save concert guide.
// - P4 + P6: single-variable A/B/C showcase of BeforeShow's real emotional & functional value:
//   * "year-end-archive" (50% weight in Dec 15 - Jan 15): Footprints Archive Rooms + 2026 Film/Ticket Year-End Posters
//   * "widget-home"      (25%): Desktop/Lockscreen Widgets + Home Route Map / Hourly Weather / Ticket Brightness
//   * "memory-film"      (25%): 3-phase Sprocket Film Memory Fragments + Dispersal Ceremony + Footprints Wall

import { existsSync } from "node:fs";
import fs from "node:fs/promises";
import { createRequire } from "node:module";
import path from "node:path";
import { fileURLToPath } from "node:url";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const REPO_ROOT = path.resolve(__dirname, "../..");
const require = createRequire(path.join(REPO_ROOT, "package.json"));

const DEFAULT_CHROME_PATH = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome";

export const VALID_SLIDE_VARIANTS = ["year-end-archive", "widget-home", "memory-film"];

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

function computeEndClock(startTime) {
  const m = String(startTime || "20:00").match(/^(\d{1,2}):(\d{2})/);
  if (!m) return "22:00";
  const endHour = (Number(m[1]) + 2) % 24;
  return `${String(endHour).padStart(2, "0")}:${m[2]}`;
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
        title: "建议提前 45–60 分钟到达",
        detail: `演出 ${startTime} 开演，${weekday ? `${weekday}` : "当天"}晚间安检与核验排队较集中，提前到场更能从容选位。`,
      },
      {
        num: "03",
        title: "核对票务与散场返程",
        detail: ticketNote,
      },
    ],
    tip: `预计 ${computeEndClock(startTime)} 前后散场，建议提前看好回程地铁末班车时刻；若不赶车可在场馆周边稍坐 15 分钟避开打车高峰。`,
  };
}

export function buildSlidesData({
  show,
  albums = [],
  footprints = [],
  transitInfo = null,
  variant = "year-end-archive",
  now = new Date(),
}) {
  const artist = cleanArtistHeadline(show);
  const city = show.city || "同城";
  const cnDate = formatCnDate(show.date);
  const shortDate = formatShortDotDate(show.date);
  const weekday = formatWeekday(show.date);
  const weekend = isWeekendDate(show.date);
  const venueShort = cleanVenueShort(show.venueName);
  const countdownDays = computeCountdownDays(show.date, now);
  const countdownNum = countdownDays === null ? "SOON" : String(countdownDays).padStart(2, "0");
  const countdownPlain = countdownDays === null ? "—" : String(countdownDays);
  const countdownUnit = countdownDays === 0 ? "今晚" : "天后";
  const bucketed = bucketAlbumsForSlides(albums);
  const resolvedVariant = VALID_SLIDE_VARIANTS.includes(variant) ? variant : "year-end-archive";
  const showYear = String(show.date || "").slice(0, 4);
  const recapYear = showYear === "2027" ? "2026" : showYear || "2026";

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
    endTime: computeEndClock(show.startTime || "20:00"),
    venueShort: venueShort || show.venueName || `${city}现场`,
    venueAddress: show.venueAddress || "",
    priceRange: show.priceRange || "",
    soldOut: Boolean(show.soldOut),
    showTitle: show.title || `${artist} ${city}站`,
    countdownDays,
    countdownNum,
    countdownPlain,
    countdownUnit,
    bucketed,
    transit,
    footprints: footprints.slice(0, 12),
    footprintsTotal: Math.max(footprints.length, 15),
    recapYear,
    sampleTracks,
    variant: resolvedVariant,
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
    padding: 60px 64px 52px;
  }
  .bg-glow {
    position: absolute;
    inset: 0;
    pointer-events: none;
    background:
      radial-gradient(ellipse 85% 42% at 50% -6%, rgba(232, 198, 134, 0.19), transparent 68%),
      radial-gradient(ellipse 65% 45% at 88% 92%, rgba(74, 114, 158, 0.15), transparent 65%),
      linear-gradient(180deg, #0D0D11 0%, #09090C 100%);
  }
  .beam {
    position: absolute;
    top: -120px;
    width: 240px;
    height: 920px;
    background: linear-gradient(180deg, rgba(240, 206, 146, 0.10) 0%, rgba(240, 206, 146, 0.02) 55%, transparent 100%);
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
    padding-bottom: 20px;
    border-bottom: 1px solid rgba(244, 241, 234, 0.14);
    margin-bottom: 32px;
  }
  .kicker {
    display: flex;
    align-items: center;
    gap: 12px;
    font-size: 22px;
    font-weight: 600;
    letter-spacing: 2.2px;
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
    font-size: 46px;
    font-weight: 800;
    line-height: 1.22;
    letter-spacing: -0.3px;
    color: #FAF7F0;
  }
  .sub {
    font-size: 24px;
    line-height: 1.48;
    color: rgba(244, 241, 234, 0.72);
    margin-top: 12px;
  }
  .serif-num {
    font-family: "Songti SC", "Didot", Georgia, serif;
    font-style: italic;
    font-weight: 600;
  }
  .serif {
    font-family: "Songti SC", "STSong", Georgia, serif;
  }
  .card {
    background: rgba(255, 255, 255, 0.045);
    border: 1px solid rgba(244, 241, 234, 0.12);
    border-radius: 26px;
  }
  .card-warm {
    background: linear-gradient(135deg, rgba(231, 200, 139, 0.11) 0%, rgba(255, 255, 255, 0.03) 100%);
    border: 1px solid rgba(231, 200, 139, 0.28);
    border-radius: 26px;
  }
  .pill {
    display: inline-flex;
    align-items: center;
    padding: 7px 16px;
    border-radius: 999px;
    font-size: 20px;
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
    padding-top: 22px;
    border-top: 1px solid rgba(244, 241, 234, 0.12);
    display: flex;
    justify-content: space-between;
    align-items: center;
    font-size: 20px;
    color: rgba(244, 241, 234, 0.56);
  }
  .brand-mark {
    display: flex;
    align-items: center;
    gap: 10px;
    color: rgba(244, 241, 234, 0.80);
    font-weight: 600;
    letter-spacing: 0.6px;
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
    border-radius: 42px;
    overflow: hidden;
    border: 3px solid rgba(244, 241, 234, 0.22);
    box-shadow: 0 28px 64px rgba(0, 0, 0, 0.65), 0 0 0 7px rgba(255, 255, 255, 0.03);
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
    padding: 14px 22px 8px;
    font-size: 14px;
    font-weight: 700;
    color: #fff;
  }
  .ios-island {
    width: 88px;
    height: 24px;
    border-radius: 16px;
    background: #000;
  }
  .sprocket-dots {
    height: 8px;
    background-image: radial-gradient(circle, rgba(255, 255, 255, 0.17) 2px, transparent 2.4px);
    background-size: 14px 8px;
    background-repeat: repeat-x;
    background-position: 6px center;
  }
  .film-holes {
    height: 7px;
    background-image: repeating-linear-gradient(
      90deg,
      rgba(241, 234, 219, 0.22) 0px,
      rgba(241, 234, 219, 0.22) 9px,
      transparent 9px,
      transparent 18px
    );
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

// MARK: - Authentic BeforeShow iOS UI Components

function renderCurrentShowPhoneHtml({ data, posterDataUrl, rawScreenshot, width = 344, height = 706 }) {
  if (rawScreenshot) {
    return `<div class="phone-frame" style="width:${width}px; height:${height}px;"><img class="raw-shot" src="${rawScreenshot}" /></div>`;
  }
  return `
    <div class="phone-frame" style="width:${width}px; height:${height}px; background:radial-gradient(ellipse 100% 45% at 50% 10%, rgba(232,188,120,0.34), #130E0A 52%, #070709 78%); display:flex; flex-direction:column;">
      <div class="ios-status">
        <span>09:41</span>
        <div class="ios-island" style="width:82px; height:22px;"></div>
        <span style="font-size:12px;">5G</span>
      </div>
      <div style="display:flex; justify-content:space-between; align-items:center; padding:6px 20px 0;">
        <div style="display:flex; align-items:center; gap:10px;">
          <span style="font-size:22px; font-weight:800; color:#fff;">当前</span>
          <span style="padding:3px 10px; border-radius:999px; background:rgba(255,255,255,0.12); font-size:12px; color:#F3D9A4;">${escapeHtml(data.city)}</span>
        </div>
        <div style="display:flex; gap:8px;">
          <div style="width:28px; height:28px; border-radius:999px; background:rgba(255,255,255,0.12); display:flex; align-items:center; justify-content:center; font-size:13px;">⚙</div>
          <div style="width:28px; height:28px; border-radius:999px; background:rgba(255,255,255,0.12); display:flex; align-items:center; justify-content:center; font-size:15px;">+</div>
        </div>
      </div>

      <div style="display:flex; justify-content:center; margin-top:16px;">
        <div style="width:140px; height:186px; border-radius:12px; overflow:hidden; box-shadow:0 20px 44px rgba(0,0,0,0.75); border:1px solid rgba(255,255,255,0.2);">
          ${posterDataUrl ? `<img src="${posterDataUrl}" style="width:100%; height:100%; object-fit:cover; display:block;" />` : ""}
        </div>
      </div>

      <div style="padding:16px 20px 14px; flex:1; display:flex; flex-direction:column;">
        <div style="display:flex; align-items:flex-end; gap:10px;">
          <span class="serif-num" style="font-size:66px; line-height:0.9; color:#FAF7F0;">${escapeHtml(data.countdownNum)}</span>
          <div style="padding-bottom:4px;">
            <div style="font-size:17px; font-weight:700; color:#FAF7F0;">${escapeHtml(data.countdownUnit)}</div>
            <div style="font-size:12px; color:rgba(244,241,234,0.62); margin-top:2px;">${escapeHtml(data.cnDate)} ${escapeHtml(data.weekday)} ${escapeHtml(data.startTime)}</div>
          </div>
        </div>
        <div style="height:1px; background:linear-gradient(90deg, rgba(231,200,139,0.75), rgba(231,200,139,0.12), transparent); margin:12px 0 10px;"></div>
        <div class="serif" style="font-size:17px; font-weight:700; color:#fff; line-height:1.35; display:-webkit-box; -webkit-line-clamp:2; -webkit-box-orient:vertical; overflow:hidden;">
          ${escapeHtml(data.showTitle)}
        </div>
        <div style="margin-top:14px; padding:12px 0; border-radius:999px; background:#F6F5F2; color:#111; text-align:center; font-size:15px; font-weight:700;">
          ▶ 听几首
        </div>

        <div style="display:grid; grid-template-columns:1fr 1fr; gap:10px; margin-top:14px;">
          <div style="padding:12px; border-radius:16px; background:rgba(255,255,255,0.07); border:1px solid rgba(255,255,255,0.08);">
            <div style="display:flex; justify-content:space-between; font-size:12px;">
              <span style="font-weight:700;">同行</span>
              <span style="color:rgba(255,255,255,0.48);">和谁去</span>
            </div>
            <div style="margin-top:18px; display:flex; align-items:center; gap:6px;">
              <div style="width:22px; height:22px; border-radius:999px; background:linear-gradient(135deg,#8EAAD8,#5C739C); display:flex; align-items:center; justify-content:center; font-size:10px;">我</div>
              <span style="font-size:11px; color:rgba(255,255,255,0.52);">记下同行者</span>
            </div>
          </div>
          <div style="padding:12px; border-radius:16px; background:rgba(255,255,255,0.07); border:1px solid rgba(255,255,255,0.08);">
            <div style="display:flex; justify-content:space-between; font-size:12px;">
              <span style="font-weight:700;">歌单</span>
              <span style="color:rgba(255,255,255,0.48);">巡演参考</span>
            </div>
            <div style="margin-top:20px; font-size:12px; color:rgba(255,255,255,0.58);">♪ ${data.bucketed.totalCount} 张发行</div>
          </div>
        </div>
      </div>
    </div>
  `;
}

function renderTossPhoneHtml({ data, albumDataUrls, rawScreenshot, width = 344, height = 706 }) {
  if (rawScreenshot) {
    return `<div class="phone-frame" style="width:${width}px; height:${height}px;"><img class="raw-shot" src="${rawScreenshot}" /></div>`;
  }
  const featured = data.bucketed.coreAlbums[0] || { cleanTitle: data.artist, year: "", trackCount: 10 };
  const covers = albumDataUrls.length > 0 ? albumDataUrls : [];
  const scale = width / 392;
  const placements = [
    { top: 76, left: 26, size: 88, rot: -19, z: 2, op: 0.92 },
    { top: 112, left: 242, size: 86, rot: 22, z: 2, op: 0.9 },
    { top: 186, left: 126, size: 104, rot: -8, z: 4, op: 0.98 },
    { top: 224, left: 198, size: 100, rot: 14, z: 5, op: 1.0 },
    { top: 270, left: 66, size: 110, rot: -15, z: 6, op: 1.0 },
    { top: 306, left: 156, size: 116, rot: 6, z: 7, op: 1.0 },
    { top: 404, left: 54, size: 88, rot: 18, z: 3, op: 0.94 },
    { top: 432, left: 204, size: 86, rot: -21, z: 3, op: 0.9 },
  ];
  const flyingCards = placements
    .map((p, idx) => {
      const src = covers[idx % Math.max(1, covers.length)];
      if (!src) return "";
      const top = Math.round(p.top * scale);
      const left = Math.round(p.left * scale);
      const size = Math.round(p.size * scale);
      return `<img src="${src}" style="position:absolute; top:${top}px; left:${left}px; width:${size}px; height:${size}px; border-radius:14px; object-fit:cover; transform:rotate(${p.rot}deg); z-index:${p.z}; opacity:${p.op}; box-shadow:0 16px 32px rgba(0,0,0,0.45); border:1px solid rgba(255,255,255,0.22);" />`;
    })
    .join("");

  const bars = [10, 14, 18, 12, 22, 16, 26, 20, 30, 18, 24, 34, 22, 42, 30, 48, 36, 54, 38, 30, 22, 16, 12, 10]
    .map(
      (h, i) =>
        `<div style="width:4px; height:${Math.round(h * 0.85)}px; border-radius:999px; background:${i === 17 ? "#FFFFFF" : "rgba(255,255,255,0.48)"};"></div>`
    )
    .join("");

  return `
    <div class="phone-frame" style="width:${width}px; height:${height}px; background:linear-gradient(180deg, #9B95A3 0%, #6D6674 42%, #292630 82%, #18171D 100%); display:flex; flex-direction:column;">
      <div class="ios-status">
        <span>09:41</span>
        <div class="ios-island" style="width:82px; height:22px;"></div>
        <span style="font-size:12px;">5G</span>
      </div>
      <div style="display:flex; justify-content:space-between; align-items:center; padding:6px 18px 0;">
        <div style="width:32px; height:32px; border-radius:999px; background:rgba(0,0,0,0.26); display:flex; align-items:center; justify-content:center; font-size:15px;">✕</div>
        <div style="text-align:center; max-width:210px;">
          <div style="font-size:15px; font-weight:700; color:#fff; white-space:nowrap; overflow:hidden; text-overflow:ellipsis;">${escapeHtml(featured.cleanTitle)}</div>
          <div style="font-size:12px; color:rgba(255,255,255,0.74); margin-top:2px;">${escapeHtml(data.artist)}${featured.year ? ` · ${featured.year}` : ""}</div>
        </div>
        <div style="width:32px; height:32px; border-radius:999px; background:rgba(0,0,0,0.26); display:flex; align-items:center; justify-content:center; font-size:14px;">⊞</div>
      </div>

      <div style="position:relative; flex:1; overflow:hidden;">
        ${flyingCards}
      </div>

      <div style="padding:0 18px 20px; display:flex; flex-direction:column; align-items:center; gap:14px;">
        <div style="display:flex; align-items:flex-end; justify-content:center; gap:6px; height:48px;">
          ${bars}
        </div>
        <div style="display:flex; align-items:center; gap:10px;">
          <div style="padding:11px 22px; border-radius:999px; background:#F6F5F2; color:#111; font-size:14px; font-weight:700; box-shadow:0 10px 24px rgba(0,0,0,0.35);">⇄ 帮我挑一张</div>
          <div style="width:40px; height:40px; border-radius:999px; background:rgba(255,255,255,0.16); border:1px solid rgba(255,255,255,0.22); display:flex; align-items:center; justify-content:center; font-size:16px;">🎧</div>
        </div>
      </div>
    </div>
  `;
}

function renderFootprintsPhoneHtml({ data, footprintDataUrls, rawScreenshot, width = 344, height = 706 }) {
  if (rawScreenshot) {
    return `<div class="phone-frame" style="width:${width}px; height:${height}px;"><img class="raw-shot" src="${rawScreenshot}" /></div>`;
  }
  const cells = data.footprints
    .slice(0, 9)
    .map((fp, idx) => {
      const src = footprintDataUrls[idx];
      const dotDate = formatShortDotDate(String(fp.dateISO || "").slice(0, 10));
      return `
        <div>
          <div style="width:100%; aspect-ratio:3/4; border-radius:9px; overflow:hidden; background:#1B1B22; border:1px solid rgba(255,255,255,0.12);">
            ${src ? `<img src="${src}" style="width:100%; height:100%; object-fit:cover; display:block;" />` : ""}
          </div>
          <div style="display:flex; justify-content:space-between; font-size:10px; color:rgba(244,241,234,0.6); margin-top:4px; font-family:'SF Mono',Menlo,monospace;">
            <span>${escapeHtml(dotDate)}</span>
            <span>${escapeHtml(fp.city || "")}</span>
          </div>
        </div>
      `;
    })
    .join("");

  const monthDots = Array.from({ length: 12 }, (_, idx) => {
    const active = [0, 2, 3, 4, 5, 6, 8, 9, 10, 11].includes(idx);
    return `<span style="width:6px; height:6px; border-radius:999px; background:${active ? "#E7C88B" : "rgba(255,255,255,0.12)"};"></span>`;
  }).join("");

  return `
    <div class="phone-frame" style="width:${width}px; height:${height}px; background:#09090C; display:flex; flex-direction:column;">
      <div class="ios-status">
        <span>09:41</span>
        <div class="ios-island" style="width:82px; height:22px;"></div>
        <span style="font-size:12px;">5G</span>
      </div>
      <div style="padding:8px 16px 0;">
        <div style="display:flex; justify-content:space-between; align-items:baseline;">
          <span style="font-size:20px; font-weight:800; color:#fff;">全部现场</span>
          <span style="font-size:12px; color:rgba(255,255,255,0.52);">${data.footprintsTotal} 场</span>
        </div>
        <div style="display:flex; justify-content:space-between; align-items:flex-end; margin:8px 0 12px;">
          <div>
            <div style="display:flex; align-items:baseline; gap:8px;">
              <span class="serif" style="font-size:28px; color:#FAF7F0; line-height:1;">${escapeHtml(data.recapYear)}</span>
              <span style="font-size:12px; color:rgba(255,255,255,0.5);">${data.footprintsTotal} 场</span>
            </div>
            <div style="display:flex; gap:3px; margin-top:5px;">${monthDots}</div>
          </div>
          <div style="padding:5px 10px; border-radius:999px; background:rgba(255,255,255,0.09); border:1px solid rgba(255,255,255,0.15); font-size:11px; color:#FAF7F0;">
            ↑ 分享这一年
          </div>
        </div>
        <div style="display:grid; grid-template-columns:repeat(3, 1fr); gap:10px 8px;">
          ${cells}
        </div>
      </div>
    </div>
  `;
}

// Year-End Poster Pair: Dark Film ("胶片") + Warm Archival Ticket ("2026 现场年票")
// Modeled directly on FootprintYearPoster.swift & FootprintRoomPalette.swift
function renderYearEndPostersHtml({ data, posterDataUrl, footprintDataUrls }) {
  const filmCovers = [posterDataUrl, ...footprintDataUrls].filter(Boolean).slice(0, 10);
  const strip1 = filmCovers.slice(0, 5);
  const strip2 = filmCovers.slice(5, 10);

  const renderFilmStrip = imgs => `
    <div style="background:#050505; padding:7px 0;">
      <div class="film-holes" style="margin-bottom:6px;"></div>
      <div style="display:grid; grid-template-columns:repeat(5, 1fr); gap:6px; padding:0 18px;">
        ${imgs
          .map(
            src => `
          <div style="aspect-ratio:3/4; overflow:hidden; border-radius:3px; background:#1B1920;">
            <img src="${src}" style="width:100%; height:100%; object-fit:cover; display:block;" />
          </div>
        `
          )
          .join("")}
      </div>
      <div class="film-holes" style="margin-top:6px;"></div>
    </div>
  `;

  const cleanTicketName = fp => {
    const artistFirst = fp?.artists?.[0]?.name || fp?.artistName || "";
    const raw = String(artistFirst || fp?.title || fp?.name || "现场演出")
      .replace(/^【[^】]*】\s*/g, "")
      .replace(/^[「《『"']|[」》』"']$/g, "")
      .replace(/\s*202\d.*$/, "")
      .replace(/\s*[-—–｜|].*$/, "")
      .trim();
    const cleaned = raw.replace(/[、，,（(【\[_]+$/g, "").trim() || "音乐现场";
    return cleaned.length > 9 ? cleaned.slice(0, 9) : cleaned;
  };

  const fallbackArtists = [
    "落日飞车", "万能青年旅店", "椅子乐团", "告五人", "康士坦的变化球",
    "草东没有派对", "五条人", "海龟先生", "橘子海", "夏日入侵企画",
    "回春丹", "脆莓", "声音玩具", "霓虹花园",
  ];
  const rawEntries = [];
  for (let i = 0; i < 14; i += 1) {
    const fp = data.footprints[i];
    const dotDate = fp ? formatShortDotDate(String(fp.dateISO || "").slice(0, 10)) : "";
    const month = String(Math.min(11, Math.floor((i * 11) / 14) + 1)).padStart(2, "0");
    const day = String(((i * 7 + 5) % 26) + 1).padStart(2, "0");
    rawEntries.push({
      date: dotDate || `${month}.${day}`,
      name: fp ? cleanTicketName(fp) : fallbackArtists[i % fallbackArtists.length],
      highlight: false,
    });
  }
  rawEntries.sort((a, b) => a.date.localeCompare(b.date));
  const ticketEntries = [
    ...rawEntries,
    {
      date: data.shortDate || "12.26",
      name: data.artist.slice(0, 10),
      highlight: true,
    },
  ];
  const half = Math.ceil(ticketEntries.length / 2);
  const leftCol = ticketEntries.slice(0, half);
  const rightCol = ticketEntries.slice(half);

  const renderTicketCol = items =>
    items
      .map(
        item => `
      <div style="display:flex; align-items:baseline; gap:8px; padding:7px 0; border-bottom:1px solid rgba(27,26,23,0.06);">
        <span style="font-family:'SF Mono',Menlo,monospace; font-size:13px; color:#6B655A; flex-shrink:0;">${escapeHtml(item.date)}</span>
        <span class="serif" style="font-size:15.5px; font-weight:${item.highlight ? "800" : "600"}; color:${item.highlight ? "#8C6320" : "#1B1A17"}; white-space:nowrap; overflow:hidden; text-overflow:ellipsis;">${escapeHtml(item.name)}</span>
      </div>
    `
      )
      .join("");

  return `
    <div style="display:grid; grid-template-columns:1fr 1fr; gap:30px; align-items:stretch;">
      <!-- Left: BEFORESHOW · THE YEAR Film Poster (#0C0B0E) -->
      <div style="display:flex; flex-direction:column;">
        <div style="background:#0C0B0E; border:1px solid rgba(217,188,132,0.32); border-radius:20px; overflow:hidden; box-shadow:0 28px 64px rgba(0,0,0,0.68); height:640px; display:flex; flex-direction:column;">
          <div style="padding:26px 26px 14px;">
            <div style="font-size:12px; font-weight:600; letter-spacing:2.4px; color:#D9BC84;">BEFORESHOW · THE YEAR</div>
            <div class="serif" style="font-size:96px; font-weight:300; line-height:0.94; letter-spacing:-3px; color:#F5EFE2; margin-top:8px;">${escapeHtml(data.recapYear)}</div>
            <div class="serif" style="font-size:18px; font-weight:600; color:#F5EFE2; margin-top:8px;">${data.footprintsTotal} 场现场 · 32 小时 40 分钟</div>
          </div>

          <div style="display:flex; flex-direction:column; gap:6px; margin-top:4px;">
            ${renderFilmStrip(strip1)}
            ${strip2.length > 0 ? renderFilmStrip(strip2) : ""}
          </div>

          <div style="padding:18px 26px 22px; margin-top:auto; display:flex; flex-direction:column; gap:8px;">
            <div style="display:flex; align-items:baseline; gap:14px;">
              <span style="font-size:13px; color:rgba(245,239,226,0.5); width:58px;">去了</span>
              <span class="serif" style="font-size:16px; font-weight:600; color:#F5EFE2;">6 座城市 · 9 个场馆</span>
            </div>
            <div style="display:flex; align-items:baseline; gap:14px;">
              <span style="font-size:13px; color:rgba(245,239,226,0.5); width:58px;">收官站</span>
              <span class="serif" style="font-size:16px; font-weight:600; color:#F5EFE2; white-space:nowrap; overflow:hidden; text-overflow:ellipsis;">${escapeHtml(data.city)} · ${escapeHtml(data.artist)}</span>
            </div>
            <div style="font-size:12px; color:rgba(245,239,226,0.45); letter-spacing:1px; margin-top:6px;">开场前 BeforeShow</div>
          </div>
        </div>
        <div style="margin-top:14px; text-align:center;">
          <div style="font-size:23px; font-weight:800; color:#F3D9A4;">年度胶片 · THE YEAR ${escapeHtml(data.recapYear)}</div>
          <div style="font-size:18px; color:rgba(244,241,234,0.68); margin-top:3px;">今年每一张海报排进齿孔胶片条</div>
        </div>
      </div>

      <!-- Right: Warm Archival Paper Annual Ticket (#F1EADB) -->
      <div style="display:flex; flex-direction:column;">
        <div style="background:#F1EADB; color:#1B1A17; border-radius:20px; overflow:hidden; box-shadow:0 28px 64px rgba(0,0,0,0.68); height:640px; padding:28px 26px 22px; display:flex; flex-direction:column; border:1px solid #D8CEBC;">
          <div style="display:flex; justify-content:space-between; align-items:baseline;">
            <div class="serif" style="font-size:28px; font-weight:900; color:#1B1A17;">${escapeHtml(data.recapYear)} 现场年票</div>
            <div class="serif" style="font-size:16px; font-style:italic; color:#6B655A;">No. ${String(data.footprintsTotal).padStart(3, "0")}</div>
          </div>
          <div style="font-size:15px; color:#6B655A; margin-top:6px;">${data.footprintsTotal} 场现场 · 32 小时 40 分钟</div>

          <div style="border-top:1.5px dashed rgba(27,26,23,0.34); margin:16px 0 14px;"></div>

          <div style="display:grid; grid-template-columns:minmax(0,1fr) minmax(0,1fr); gap:14px; flex:1; align-content:start;">
            <div style="min-width:0;">${renderTicketCol(leftCol)}</div>
            <div style="min-width:0;">${renderTicketCol(rightCol)}</div>
          </div>

          <div style="border-top:1.5px dashed rgba(27,26,23,0.34); margin:12px 0 16px;"></div>

          <div style="display:flex; justify-content:space-between; align-items:flex-end; gap:10px;">
            <div style="display:flex; flex-direction:column; gap:6px; min-width:0;">
              <div style="font-size:14px; font-weight:600; color:#1B1A17;">最常去  ${escapeHtml(data.city)} · 4 场</div>
              <div style="font-size:14px; font-weight:600; color:#1B1A17;">共打卡  6 座城市 · 9 间场馆</div>
              <div style="font-size:12px; color:#6B655A; letter-spacing:0.8px; margin-top:4px;">开场前 BeforeShow</div>
            </div>
            <div style="width:74px; height:74px; border-radius:999px; border:2px solid #A8823F; display:flex; align-items:center; justify-content:center; transform:rotate(-10deg); flex-shrink:0; position:relative;">
              <div style="position:absolute; inset:4px; border-radius:999px; border:1px dashed rgba(168,130,63,0.68);"></div>
              <span class="serif" style="font-size:18px; font-weight:700; color:#A8823F;">${escapeHtml(data.recapYear)}</span>
            </div>
          </div>
        </div>
        <div style="margin-top:14px; text-align:center;">
          <div style="font-size:23px; font-weight:800; color:#F3D9A4;">${escapeHtml(data.recapYear)} 现场年票 · 一键留档</div>
          <div style="font-size:18px; color:rgba(244,241,234,0.68); margin-top:3px;">散场后自动排进年票清单与纪念印章</div>
        </div>
      </div>
    </div>
  `;
}

// Footprints Archive Rooms (Variant A P4) modeled on FootprintEntryTiles.swift & FootprintRoomPalette.swift
function renderArchiveRoomsSlideHtml({ data }) {
  const venueNeon = data.venueShort.replace(/[\u4e00-\u9fff]{6,}/, m => m.slice(0, 6)).slice(0, 12) || "LIVE";
  const bulbs = Array.from({ length: 18 }, () => `<span style="width:6px; height:6px; border-radius:999px; background:#FFE9BE; box-shadow:0 0 8px #FFC77A;"></span>`).join("");

  return `
    <!-- Marquee Theatre Sign (FootprintMarqueeView) -->
    <div style="margin-top:26px; background:#141210; border:2px solid #C9B48A; border-radius:22px; padding:10px 16px; box-shadow:0 18px 42px rgba(0,0,0,0.5);">
      <div style="display:flex; justify-content:space-between; padding:0 8px 8px;">${bulbs}</div>
      <div style="background:#F1EADB; color:#141210; border-radius:12px; padding:16px 22px; display:flex; justify-content:space-between; align-items:center;">
        <div>
          <div style="font-size:15px; font-weight:700; letter-spacing:2px; color:#6B655A;">BEFORESHOW · MARQUEE</div>
          <div class="serif" style="font-size:30px; font-weight:900; margin-top:2px;">已归档 ${data.footprintsTotal} 场现场 · 下一站 ${escapeHtml(data.city)}</div>
        </div>
        <div style="display:flex; align-items:center; gap:12px;">
          <div style="width:52px; height:52px; border-radius:999px; background:radial-gradient(circle at center, #C9B48A 0 18%, #1C1C20 19% 40%, #0E0E10 41% 100%); border:2px solid #C9B48A; display:flex; align-items:center; justify-content:center;">
            <div style="width:8px; height:8px; border-radius:999px; background:#141210;"></div>
          </div>
          <div style="text-align:right;">
            <div style="font-size:14px; font-weight:800; color:#141210;">No.${String(data.footprintsTotal + 1).padStart(2, "0")}</div>
            <div style="font-size:12px; color:#6B655A;">散场解锁唱片</div>
          </div>
        </div>
      </div>
      <div style="display:flex; justify-content:space-between; padding:8px 8px 0;">${bulbs}</div>
    </div>

    <!-- 2x2 Archive Rooms (FootprintEntryTiles) -->
    <div style="margin-top:24px; display:grid; grid-template-columns:1fr 1fr; gap:20px;">
      <!-- Room 1: Artist Constellation -->
      <div style="border-radius:26px; overflow:hidden; border:1px solid rgba(200,210,240,0.22); background:linear-gradient(180deg, #121A2E 0%, #04050A 100%); padding:22px 24px; display:flex; flex-direction:column; height:306px;">
        <div style="flex:1; position:relative;">
          <svg viewBox="0 0 380 150" style="width:100%; height:150px;">
            <line x1="48" y1="98" x2="128" y2="52" stroke="rgba(200,210,240,0.32)" stroke-width="1.5" />
            <line x1="128" y1="52" x2="215" y2="74" stroke="rgba(200,210,240,0.35)" stroke-width="1.5" />
            <line x1="215" y1="74" x2="296" y2="34" stroke="rgba(255,230,176,0.45)" stroke-width="1.5" />
            <line x1="215" y1="74" x2="322" y2="112" stroke="rgba(200,210,240,0.28)" stroke-width="1.5" />
            <circle cx="48" cy="98" r="5" fill="#C8D2F0" />
            <circle cx="128" cy="52" r="7" fill="#FFE6B0" />
            <circle cx="215" cy="74" r="9" fill="#FFE6B0" />
            <circle cx="215" cy="74" r="18" fill="rgba(255,230,176,0.18)" />
            <circle cx="296" cy="34" r="6" fill="#C8D2F0" />
            <circle cx="322" cy="112" r="5" fill="#C8D2F0" />
            <circle cx="86" cy="28" r="2.5" fill="rgba(200,210,240,0.5)" />
            <circle cx="262" cy="120" r="2.5" fill="rgba(200,210,240,0.5)" />
            <text x="200" y="106" fill="#FFE6B0" font-size="14" font-weight="600">${escapeHtml(data.artist.slice(0, 10))}</text>
          </svg>
        </div>
        <div style="font-size:26px; font-weight:800; color:#FAF7F0;">艺人星空</div>
        <div style="font-size:19px; color:rgba(244,241,234,0.72); margin-top:4px; line-height:1.4;">看得越多越亮，同场连线，还能当星空琴弹</div>
      </div>

      <!-- Room 2: Neon Venues -->
      <div style="border-radius:26px; overflow:hidden; border:1px solid rgba(255,199,122,0.25); background:#15110F; padding:22px 24px; display:flex; flex-direction:column; height:306px; background-image:linear-gradient(rgba(255,255,255,0.03) 1px, transparent 1px), linear-gradient(90deg, rgba(255,255,255,0.03) 1px, transparent 1px); background-size:48px 24px;">
        <div style="flex:1; display:flex; align-items:center; justify-content:center;">
          <div style="padding:18px 26px; border-radius:16px; border:2px solid rgba(255,199,122,0.55); box-shadow:0 0 24px rgba(255,138,46,0.34), inset 0 0 18px rgba(255,138,46,0.18); text-align:center; max-width:100%;">
            <div style="font-size:32px; font-weight:900; letter-spacing:2px; color:#FFF4E0; text-shadow:0 0 8px #FFC77A, 0 0 22px #FF8A2E; white-space:nowrap; overflow:hidden; text-overflow:ellipsis;">${escapeHtml(venueNeon)}</div>
            <div style="font-size:13px; color:rgba(255,230,190,0.72); letter-spacing:2px; margin-top:4px;">${escapeHtml(data.city)} · LIVEHOUSE</div>
          </div>
        </div>
        <div style="font-size:26px; font-weight:800; color:#FAF7F0;">场馆霓虹招牌</div>
        <div style="font-size:19px; color:rgba(244,241,234,0.72); margin-top:4px; line-height:1.4;">越常去越亮，很久没去的招牌会轻轻闪烁</div>
      </div>

      <!-- Room 3: City Night Map -->
      <div style="border-radius:26px; overflow:hidden; border:1px solid rgba(120,174,232,0.24); background:#0B0F14; padding:22px 24px; display:flex; flex-direction:column; height:306px;">
        <div style="flex:1; position:relative;">
          <svg viewBox="0 0 380 150" style="width:100%; height:150px;">
            <path d="M56 104 Q142 36 226 80" fill="none" stroke="rgba(231,200,139,0.55)" stroke-width="2" />
            <path d="M226 80 Q282 54 316 96" fill="none" stroke="#E7C88B" stroke-width="2" stroke-dasharray="6 5" />
            <circle cx="56" cy="104" r="6" fill="#E7C88B" />
            <circle cx="144" cy="54" r="5" fill="#E7C88B" />
            <circle cx="226" cy="80" r="8" fill="#FFE6B0" />
            <circle cx="316" cy="96" r="7" fill="none" stroke="#E7C88B" stroke-width="2.5" />
            <text x="42" y="128" fill="rgba(244,241,234,0.68)" font-size="13">上海</text>
            <text x="132" y="40" fill="rgba(244,241,234,0.68)" font-size="13">北京</text>
            <text x="212" y="106" fill="rgba(244,241,234,0.78)" font-size="13">广州</text>
            <text x="292" y="124" fill="#F3D9A4" font-size="14" font-weight="700">下一站 ${escapeHtml(data.city)}</text>
          </svg>
        </div>
        <div style="font-size:26px; font-weight:800; color:#FAF7F0;">城市巡演地图</div>
        <div style="font-size:19px; color:rgba(244,241,234,0.72); margin-top:4px; line-height:1.4;">去过的城挂上海报，下一站用虚线连过去</div>
      </div>

      <!-- Room 4: Memory Book -->
      <div style="border-radius:26px; overflow:hidden; border:1px solid rgba(217,188,132,0.28); background:#070709; padding:22px 24px; display:flex; flex-direction:column; height:306px;">
        <div style="flex:1; display:flex; align-items:center; gap:18px;">
          <div style="width:94px; height:128px; border-radius:4px 10px 10px 4px; background:linear-gradient(135deg, #211F26 0%, #121116 100%); border:1px solid rgba(217,188,132,0.48); border-left:7px solid #8A6D3B; padding:12px 10px; display:flex; flex-direction:column; justify-content:space-between; flex-shrink:0; box-shadow:0 12px 24px rgba(0,0,0,0.6);">
            <div style="font-size:9px; letter-spacing:1.4px; color:#D9BC84;">MEMORY BOOK</div>
            <div class="serif" style="font-size:20px; font-weight:700; color:#F5EFE2; line-height:1.2;">${escapeHtml(data.recapYear)}<br/>现场册</div>
            <div style="height:2px; background:rgba(217,188,132,0.5);"></div>
          </div>
          <div class="serif" style="font-size:17px; color:rgba(245,239,226,0.86); line-height:1.65;">
            “这一年，你在 9 个场馆里，一共站了 32 小时。<br/><span style="color:#E7C88B;">下一页，留给 ${escapeHtml(data.cnDate)}。</span>”
          </div>
        </div>
        <div style="font-size:26px; font-weight:800; color:#FAF7F0;">回忆册 & 现场护照</div>
        <div style="font-size:19px; color:rgba(244,241,234,0.72); margin-top:4px; line-height:1.4;">一年一章写进书里，还有后台 AAA 护照与徽针</div>
      </div>
    </div>

    <div class="card-warm" style="margin-top:22px; padding:18px 24px; font-size:21px; color:rgba(244,241,234,0.88); line-height:1.5;">
      💿 除此之外还有<strong style="color:#F3D9A4;">「这些年」年度黑胶、可吹灭蜡烛的「那年今日」、周边柜、同行与小票账本</strong>——散场后自然归档，不用手动整理。
    </div>
  `;
}

// Widgets & Home Route/Weather/Ticket Pass (Variant B P4)
// Modeled directly on CountdownWidgetViews.swift, ListeningWidgetViews.swift, CurrentShowInlineActions.swift
function renderWidgetsAndHomeSlideHtml({ data, posterDataUrl, coreAlbumImg }) {
  const albumTitle = data.bucketed.coreAlbums[0]?.cleanTitle || data.artist;
  return `
    <!-- Top Section: iOS Home Screen Widgets -->
    <div style="margin-top:24px; padding:24px; border-radius:30px; background:linear-gradient(155deg, rgba(46,56,74,0.42) 0%, rgba(16,18,24,0.72) 100%); border:1px solid rgba(255,255,255,0.14);">
      <div style="display:flex; justify-content:space-between; align-items:center; margin-bottom:16px;">
        <span style="font-size:19px; font-weight:700; color:#E7C88B; letter-spacing:1.2px;">📱 桌面 & 锁屏「开场前」小组件</span>
        <span style="font-size:17px; color:rgba(244,241,234,0.62);">>24h 按天 · ≤24h 秒级跳动 · 开演变正在现场</span>
      </div>

      <div style="display:grid; grid-template-columns: 1.55fr 1fr; gap:18px;">
        <!-- Medium Countdown Widget (CountdownWidgetViews.swift) -->
        <div style="border-radius:26px; padding:20px 22px; height:228px; display:flex; justify-content:space-between; align-items:stretch; position:relative; overflow:hidden; background:#09090C; border:1px solid rgba(255,255,255,0.15); box-shadow:0 18px 40px rgba(0,0,0,0.5);">
          <div style="position:absolute; inset:0; background:radial-gradient(circle at 0% 0%, rgba(64,110,161,0.42), transparent 58%), radial-gradient(circle at 100% 100%, rgba(231,200,139,0.28), transparent 55%); pointer-events:none;"></div>
          <div style="position:relative; z-index:1; display:flex; flex-direction:column; justify-content:space-between; min-width:0; flex:1; padding-right:16px;">
            <div style="font-size:14px; font-weight:700; letter-spacing:1.8px; color:rgba(244,241,234,0.62);">开场前</div>
            <div style="display:flex; align-items:baseline; gap:7px;">
              <span style="font-size:66px; font-weight:700; line-height:0.95; color:#FAF7F0; letter-spacing:-1px;">${escapeHtml(data.countdownPlain)}</span>
              <span style="font-size:20px; font-weight:600; color:rgba(244,241,234,0.68);">天</span>
            </div>
            <div>
              <div style="font-size:18px; font-weight:700; color:#FAF7F0; white-space:nowrap; overflow:hidden; text-overflow:ellipsis;">${escapeHtml(data.showTitle)}</div>
              <div style="font-size:14px; color:rgba(244,241,234,0.56); margin-top:2px; white-space:nowrap; overflow:hidden; text-overflow:ellipsis;">${escapeHtml(data.cnDate)} · ${escapeHtml(data.venueShort)}</div>
            </div>
          </div>
          <div style="position:relative; z-index:1; width:136px; height:184px; border-radius:14px; overflow:hidden; flex-shrink:0; border:1px solid rgba(255,255,255,0.16); box-shadow:0 10px 24px rgba(0,0,0,0.5);">
            ${posterDataUrl ? `<img src="${posterDataUrl}" style="width:100%; height:100%; object-fit:cover; display:block;" />` : ""}
          </div>
        </div>

        <!-- Medium/Small Listening Widget (ListeningWidgetViews.swift) -->
        <div style="border-radius:26px; padding:18px 20px; height:228px; display:flex; flex-direction:column; justify-content:space-between; position:relative; overflow:hidden; background:#141418; border:1px solid rgba(255,255,255,0.15); box-shadow:0 18px 40px rgba(0,0,0,0.5);">
          ${coreAlbumImg ? `<img src="${coreAlbumImg}" style="position:absolute; inset:-14px; width:calc(100% + 28px); height:calc(100% + 28px); object-fit:cover; filter:blur(22px) brightness(0.42); z-index:0;" />` : ""}
          <div style="position:relative; z-index:1; display:flex; justify-content:space-between; align-items:flex-start; gap:10px;">
            <div style="min-width:0;">
              <div style="font-size:13px; font-weight:700; color:rgba(244,241,234,0.72);">今天这张</div>
              <div style="font-size:19px; font-weight:800; color:#F3D9A4; margin-top:6px; white-space:nowrap; overflow:hidden; text-overflow:ellipsis;">《${escapeHtml(albumTitle)}》</div>
              <div style="font-size:14px; color:rgba(244,241,234,0.75); margin-top:2px;">${escapeHtml(data.artist)}</div>
            </div>
            ${coreAlbumImg ? `<img src="${coreAlbumImg}" style="width:74px; height:74px; border-radius:12px; object-fit:cover; flex-shrink:0; box-shadow:0 8px 18px rgba(0,0,0,0.45);" />` : ""}
          </div>
          <div style="position:relative; z-index:1; display:flex; justify-content:space-between; align-items:center;">
            <div style="font-size:13px; color:rgba(244,241,234,0.74);">锁屏 / 灵动岛同步倒数</div>
            <div style="width:42px; height:42px; border-radius:999px; background:rgba(255,255,255,0.92); color:#111; display:flex; align-items:center; justify-content:center; font-size:17px; font-weight:900;">▶</div>
          </div>
        </div>
      </div>
    </div>

    <!-- Bottom Section: Home Route Map Module + Hourly Show Weather + Ticket Pass -->
    <div style="margin-top:24px; display:grid; grid-template-columns: 1.15fr 1fr; gap:20px;">
      <!-- Home Route Module (CurrentShowRouteModule) -->
      <div style="border-radius:26px; overflow:hidden; background:rgba(255,255,255,0.05); border:1px solid rgba(244,241,234,0.14); display:flex; flex-direction:column;">
        <div style="height:252px; position:relative; background:#10151C; overflow:hidden;">
          <svg viewBox="0 0 480 252" style="width:100%; height:100%; display:block;">
            <rect width="480" height="252" fill="#10151C" />
            <path d="M-20 58 L490 92" stroke="#1E2733" stroke-width="14" />
            <path d="M-10 182 L490 156" stroke="#1B232E" stroke-width="10" />
            <path d="M124 -10 L166 260" stroke="#1D2632" stroke-width="12" />
            <path d="M312 -10 L282 260" stroke="#222D3C" stroke-width="16" />
            <path d="M60 120 L420 126" stroke="#171E28" stroke-width="6" />
            <path d="M220 20 L215 240" stroke="#171E28" stroke-width="6" />
            <rect x="44" y="96" width="66" height="44" rx="6" fill="#151C25" />
            <rect x="330" y="98" width="94" height="52" rx="6" fill="#151C25" />
            <!-- Pin Marker -->
            <circle cx="294" cy="118" r="28" fill="rgba(232,108,82,0.22)" />
            <circle cx="294" cy="118" r="11" fill="#E86C52" stroke="#FAF7F0" stroke-width="2.5" />
          </svg>
          <div style="position:absolute; top:16px; left:16px; padding:6px 14px; border-radius:999px; background:rgba(10,12,16,0.82); border:1px solid rgba(255,255,255,0.14); font-size:15px; color:#E7C88B; font-weight:700;">
            首页路线地图模块
          </div>
        </div>
        <div style="padding:20px 22px; display:flex; justify-content:space-between; align-items:center; gap:14px;">
          <div style="min-width:0;">
            <div class="serif" style="font-size:24px; font-weight:700; color:#FAF7F0; white-space:nowrap; overflow:hidden; text-overflow:ellipsis;">${escapeHtml(data.venueShort)}</div>
            <div style="font-size:17px; color:rgba(244,241,234,0.64); margin-top:4px; white-space:nowrap; overflow:hidden; text-overflow:ellipsis;">${escapeHtml(data.venueAddress || `${data.city}演出现场`)}</div>
          </div>
          <div style="padding:10px 18px; border-radius:999px; background:rgba(255,255,255,0.10); border:1px solid rgba(255,255,255,0.16); font-size:18px; font-weight:700; color:#FAF7F0; white-space:nowrap;">
            路线 ›
          </div>
        </div>
      </div>

      <!-- Right: Show-Hours Weather Card + Bright Ticket Pass -->
      <div style="display:flex; flex-direction:column; gap:18px;">
        <!-- Hourly Weather Card (CurrentShowWeatherCards) -->
        <div style="border-radius:26px; padding:20px 22px; background:linear-gradient(180deg, #101A2C 0%, #172338 100%); border:1px solid rgba(154,196,245,0.24); flex:1; display:flex; flex-direction:column; justify-content:space-between;">
          <div style="display:flex; justify-content:space-between; align-items:center;">
            <span style="font-size:17px; font-weight:700; color:rgba(255,255,255,0.82);">🌤 现场逐小时天气</span>
            <span style="font-size:15px; color:#9AC4F5; font-weight:600;">${escapeHtml(data.city)} · ${escapeHtml(data.cnDate)}</span>
          </div>
          <div style="display:grid; grid-template-columns:repeat(4, 1fr); gap:8px; margin-top:12px;">
            <div style="text-align:center; padding:10px 4px; border-radius:14px; background:rgba(255,255,255,0.05);">
              <div style="font-size:13px; color:rgba(255,255,255,0.6);">19:00</div>
              <div style="font-size:20px; margin:4px 0;">🌙</div>
              <div style="font-size:16px; font-weight:700;">18°</div>
            </div>
            <div style="text-align:center; padding:10px 4px; border-radius:14px; background:rgba(231,200,139,0.2); border:1px solid rgba(231,200,139,0.45);">
              <div style="font-size:13px; color:#F3D9A4; font-weight:700;">开场</div>
              <div style="font-size:20px; margin:4px 0;">✨</div>
              <div style="font-size:16px; font-weight:800;">17°</div>
            </div>
            <div style="text-align:center; padding:10px 4px; border-radius:14px; background:rgba(231,200,139,0.16); border:1px solid rgba(231,200,139,0.34);">
              <div style="font-size:13px; color:#F3D9A4; font-weight:700;">现场</div>
              <div style="font-size:20px; margin:4px 0;">🌙</div>
              <div style="font-size:16px; font-weight:800;">16°</div>
            </div>
            <div style="text-align:center; padding:10px 4px; border-radius:14px; background:rgba(255,255,255,0.05);">
              <div style="font-size:13px; color:rgba(255,255,255,0.6);">散场</div>
              <div style="font-size:20px; margin:4px 0;">🌬</div>
              <div style="font-size:16px; font-weight:700;">14°</div>
            </div>
          </div>
          <div style="font-size:16px; color:rgba(255,255,255,0.72); margin-top:10px;">高亮开场到散场时段气温，出门前一眼决定怎么穿</div>
        </div>

        <!-- Ticket Pass Brightness Pill (ShowTicketPassHeader) -->
        <div class="card-warm" style="padding:18px 22px; display:flex; align-items:center; justify-content:space-between; gap:14px;">
          <div style="min-width:0;">
            <div style="font-size:22px; font-weight:800; color:#F3D9A4;">☀️ 检票「亮票码」</div>
            <div style="font-size:17px; color:rgba(244,241,234,0.8); margin-top:4px; line-height:1.4;">打开票根自动拉满亮度 + 显示座位/检票口备注，关掉自动恢复</div>
          </div>
        </div>
      </div>
    </div>

    <!-- Bottom Strip: Dynamic Island Live Activity & Lockscreen Widgets (ShowLiveActivity / LockScreenCountdownViews) -->
    <div style="margin-top:20px; padding:20px 24px; border-radius:26px; background:rgba(255,255,255,0.045); border:1px solid rgba(244,241,234,0.12); display:grid; grid-template-columns:1.15fr 1fr; gap:20px; align-items:center;">
      <div style="display:flex; align-items:center; gap:16px; min-width:0;">
        <div style="padding:10px 18px; border-radius:999px; background:#000; border:1px solid rgba(255,255,255,0.18); display:flex; align-items:center; gap:12px; box-shadow:0 12px 28px rgba(0,0,0,0.55); flex-shrink:0;">
          <div style="width:28px; height:28px; border-radius:999px; overflow:hidden; border:1px solid rgba(255,255,255,0.22);">
            ${posterDataUrl ? `<img src="${posterDataUrl}" style="width:100%; height:100%; object-fit:cover; display:block;" />` : ""}
          </div>
          <span style="font-size:15px; font-weight:700; color:#F3D9A4; white-space:nowrap;">⏳ 03:24</span>
          <span style="width:7px; height:7px; border-radius:999px; background:#E86C52;"></span>
        </div>
        <div style="min-width:0;">
          <div style="font-size:20px; font-weight:800; color:#FAF7F0;">灵动岛实时活动</div>
          <div style="font-size:16px; color:rgba(244,241,234,0.68); margin-top:3px;">开场前自动倒计时，开演自动切正在现场</div>
        </div>
      </div>

      <div style="display:flex; align-items:center; gap:14px; padding-left:18px; border-left:1px solid rgba(244,241,234,0.12); min-width:0;">
        <div style="width:54px; height:54px; border-radius:999px; border:2px solid rgba(244,241,234,0.4); background:rgba(255,255,255,0.06); display:flex; flex-direction:column; align-items:center; justify-content:center; flex-shrink:0;">
          <span style="font-size:19px; font-weight:800; line-height:1; color:#FAF7F0;">${escapeHtml(data.countdownPlain)}</span>
          <span style="font-size:10px; color:rgba(244,241,234,0.7);">天</span>
        </div>
        <div style="min-width:0;">
          <div style="font-size:20px; font-weight:800; color:#FAF7F0;">锁屏圆形 / 长条小组件</div>
          <div style="font-size:16px; color:rgba(244,241,234,0.68); margin-top:3px;">抬手点亮屏幕就看见下一场</div>
        </div>
      </div>
    </div>
  `;
}

// Memory Fragments 3-Phase Sprocket Film + Dispersal Ceremony (Variant C P4)
// Modeled directly on MemoryContactGrid.swift & DispersalCeremonySheet.swift
function renderMemoryFilmSlideHtml({ data, posterDataUrl, albumDataUrls }) {
  const f0 = posterDataUrl || albumDataUrls[0] || "";
  const f1 = albumDataUrls[0] || f0;
  const f2 = albumDataUrls[1] || f0;
  const f3 = albumDataUrls[2] || f0;
  const f4 = albumDataUrls[3] || f1;

  const imgFrame = (src, duration = null) => `
    <div style="position:relative; aspect-ratio:3/4; border-radius:4px; overflow:hidden; background:#1B1C22;">
      ${src ? `<img src="${src}" style="width:100%; height:100%; object-fit:cover; display:block;" />` : ""}
      ${duration ? `<span style="position:absolute; right:4px; bottom:4px; padding:1px 5px; border-radius:3px; background:rgba(0,0,0,0.72); font-family:'SF Mono',Menlo,monospace; font-size:10px; color:#fff;">${duration}</span>` : ""}
    </div>
  `;
  const noteFrame = text => `
    <div style="aspect-ratio:3/4; border-radius:4px; background:#EFE7D6; color:#1B1A17; padding:7px 6px; font-size:11px; font-weight:600; line-height:1.35; overflow:hidden;">
      ${escapeHtml(text)}
    </div>
  `;

  return `
    <div style="margin-top:26px; display:grid; grid-template-columns: 426px minmax(0, 1fr); gap:28px; align-items:stretch;">
      <!-- Left: Authentic MemoryFragmentsView Phone -->
      <div class="phone-frame" style="width:426px; height:810px; background:#06080C; display:flex; flex-direction:column;">
        <div class="ios-status">
          <span>22:18</span>
          <div class="ios-island" style="width:86px; height:22px;"></div>
          <span style="font-size:12px;">5G</span>
        </div>
        <div style="text-align:center; padding:2px 16px 10px; border-bottom:1px solid rgba(255,255,255,0.06);">
          <div style="font-size:18px; font-weight:700; color:#FAF7F0;">记忆碎片</div>
          <div style="font-size:12px; color:rgba(244,241,234,0.48); margin-top:2px;">9 格 · 整晚一卷胶卷</div>
        </div>

        <div style="padding:14px 16px; display:flex; flex-direction:column; gap:14px; flex:1; overflow:hidden;">
          <!-- Phase 1: 开场前 -->
          <div>
            <div style="display:flex; align-items:baseline; gap:8px; margin-bottom:6px;">
              <span style="font-size:14px; font-weight:700; color:rgba(255,255,255,0.68);">开场前</span>
              <span style="font-family:'SF Mono',Menlo,monospace; font-size:11px; color:rgba(255,255,255,0.4);">19:15 – ${escapeHtml(data.startTime)}</span>
            </div>
            <div style="background:#0E0F12; border:1px solid rgba(255,255,255,0.08); border-radius:7px; padding:4px 6px;">
              <div class="sprocket-dots"></div>
              <div style="display:grid; grid-template-columns:repeat(4, 1fr); gap:5px; padding:4px 0;">
                ${imgFrame(f0)}
                ${noteFrame("提前一小时到场，门口已经排起长队")}
                ${imgFrame(f1)}
                <div style="aspect-ratio:3/4; border-radius:4px; background:rgba(255,255,255,0.03);"></div>
              </div>
              <div class="sprocket-dots"></div>
            </div>
          </div>

          <!-- Phase 2: 现场 -->
          <div>
            <div style="display:flex; align-items:baseline; gap:8px; margin-bottom:6px;">
              <span style="font-size:14px; font-weight:700; color:#E8C78E;">现场</span>
              <span style="font-family:'SF Mono',Menlo,monospace; font-size:11px; color:rgba(255,255,255,0.4);">${escapeHtml(data.startTime)} – ${escapeHtml(data.endTime)}</span>
            </div>
            <div style="background:#0E0F12; border:1px solid rgba(232,199,142,0.22); border-radius:7px; padding:4px 6px;">
              <div class="sprocket-dots"></div>
              <div style="display:grid; grid-template-columns:repeat(4, 1fr); gap:5px; padding:4px 0;">
                ${imgFrame(f2, "0:38")}
                ${imgFrame(f3)}
                ${noteFrame("前奏一响全场大合唱，鸡皮疙瘩起来了")}
                ${imgFrame(f4, "1:12")}
              </div>
              <div class="sprocket-dots"></div>
            </div>
          </div>

          <!-- Phase 3: 散场后 -->
          <div>
            <div style="display:flex; align-items:baseline; gap:8px; margin-bottom:6px;">
              <span style="font-size:14px; font-weight:700; color:rgba(255,255,255,0.68);">散场后</span>
              <span style="font-family:'SF Mono',Menlo,monospace; font-size:11px; color:rgba(255,255,255,0.4);">${escapeHtml(data.endTime)} –</span>
            </div>
            <div style="background:#0E0F12; border:1px solid rgba(255,255,255,0.08); border-radius:7px; padding:4px 6px;">
              <div class="sprocket-dots"></div>
              <div style="display:grid; grid-template-columns:repeat(4, 1fr); gap:5px; padding:4px 0;">
                ${noteFrame("散场晚风好舒服，耳朵还在嗡嗡响")}
                ${imgFrame(f1)}
                <div style="aspect-ratio:3/4; border-radius:4px; background:rgba(255,255,255,0.03);"></div>
                <div style="aspect-ratio:3/4; border-radius:4px; background:rgba(255,255,255,0.03);"></div>
              </div>
              <div class="sprocket-dots"></div>
            </div>
          </div>
        </div>

        <!-- Bottom MemoryRollInputBar -->
        <div style="padding:10px 16px 18px; display:flex; align-items:center; gap:10px;">
          <div style="width:40px; height:40px; border-radius:999px; background:rgba(255,255,255,0.1); display:flex; align-items:center; justify-content:center; font-size:16px;">🖼</div>
          <div style="flex:1; height:40px; border-radius:999px; background:rgba(255,255,255,0.08); display:flex; align-items:center; padding:0 14px; font-size:14px; color:rgba(255,255,255,0.45);">写一句...</div>
          <div style="width:44px; height:44px; border-radius:999px; border:2px solid #FAF7F0; display:flex; align-items:center; justify-content:center;">
            <div style="width:34px; height:34px; border-radius:999px; background:#FAF7F0;"></div>
          </div>
        </div>
      </div>

      <!-- Right Column: Dispersal Ceremony + Unlock Reveal -->
      <div style="display:flex; flex-direction:column; justify-content:space-between; gap:18px; min-width:0; height:810px;">
        <div class="card" style="padding:26px 28px;">
          <div style="font-size:18px; font-weight:700; color:#E7C88B; letter-spacing:1.2px;">🎞 三段齿孔胶卷自动归位</div>
          <div style="font-size:27px; font-weight:800; color:#FAF7F0; margin-top:8px; line-height:1.3;">不用事后翻相册排版</div>
          <div style="font-size:20px; color:rgba(244,241,234,0.78); margin-top:10px; line-height:1.55;">
            拍照、录视频、写一句当时的感受，系统按记录时间自动放进「开场前 / 现场 / 散场后」三段胶片，回头再看就是一整晚的底片。
          </div>
        </div>

        <div class="card-warm" style="padding:26px 28px;">
          <div style="font-size:18px; font-weight:700; color:#E7C88B; letter-spacing:1.2px;">🌑 散场熄灯仪式 & 散场卡</div>
          <div style="font-size:26px; font-weight:800; color:#FAF7F0; margin-top:8px;">这场怎么样？选一档情绪</div>
          <div style="display:flex; flex-wrap:wrap; gap:10px; margin-top:16px;">
            <span class="pill" style="font-size:18px; opacity:0.65;">拉完了</span>
            <span class="pill" style="font-size:18px; opacity:0.65;">NPC</span>
            <span class="pill" style="font-size:18px; opacity:0.78;">人上人</span>
            <span class="pill" style="font-size:18px; opacity:0.88;">顶级</span>
            <span class="pill pill-gold" style="font-size:19px; font-weight:800;">🔥 夯爆了</span>
          </div>
          <div style="font-size:19px; color:rgba(244,241,234,0.82); margin-top:16px; line-height:1.55;">
            散场短暂熄灯后，自动从相册抓出这晚拍下的照片拼成一张专属散场卡，不用修图就能发朋友圈。
          </div>
        </div>

        <div class="card" style="padding:24px 28px; display:flex; align-items:center; gap:20px;">
          <div style="width:68px; height:68px; border-radius:999px; background:radial-gradient(circle at center, #D9BC84 0 20%, #202026 21% 45%, #0D0D10 46% 100%); border:2px solid #D9BC84; flex-shrink:0; display:flex; align-items:center; justify-content:center;">
            <div style="width:10px; height:10px; border-radius:999px; background:#0A0A0D;"></div>
          </div>
          <div style="min-width:0;">
            <div style="font-size:17px; color:#E7C88B; font-weight:700;">刚解锁 · 第 ${data.footprintsTotal + 1} 张数字唱片</div>
            <div style="font-size:22px; font-weight:800; color:#FAF7F0; margin-top:4px;">散场原地揭晓，同步归档进足迹</div>
            <div style="font-size:18px; color:rgba(244,241,234,0.68); margin-top:4px;">每去一场解锁一张编号唱片，点开即放</div>
          </div>
        </div>
      </div>
    </div>
  `;
}

// MARK: - Main Renderer

export async function renderShowStartSlides({
  stagingDir,
  show,
  albums = [],
  footprints = [],
  posterPathOrUrl = null,
  transitInfo = null,
  variant = "year-end-archive",
  now = new Date(),
  outDir = null,
}) {
  const slidesDir = outDir || path.join(stagingDir, "slides");
  await fs.mkdir(slidesDir, { recursive: true });

  const data = buildSlidesData({ show, albums, footprints, transitInfo, variant, now });

  const posterDataUrl = await fileUrlOrPathToDataUrl(posterPathOrUrl || show.coverImageURL);
  const albumDataUrls = (
    await Promise.all(albums.map(a => fileUrlOrPathToDataUrl(a.artworkURL)))
  ).filter(Boolean);

  const coreAlbumImgs = await Promise.all(
    data.bucketed.coreAlbums.map(a => fileUrlOrPathToDataUrl(a.artworkURL))
  );
  const footprintDataUrls = await Promise.all(
    data.footprints.map(fp => fileUrlOrPathToDataUrl(fp.coverImageURL))
  );

  // Reuse real simulator screenshots if they already exist in stagingDir; otherwise render high-fidelity HTML mockups.
  const rawToss = await fileUrlOrPathToDataUrl(path.join(stagingDir, "qa-scene1-toss.png"));
  const rawCurrent = await fileUrlOrPathToDataUrl(path.join(stagingDir, "qa-scene2-current.png"));
  const rawFootprints = await fileUrlOrPathToDataUrl(path.join(stagingDir, "qa-scene3-footprints.png"));

  const statusPill = data.soldOut
    ? "已售罄场次 · 买到票必存"
    : data.priceRange
      ? `官方参考票价 ¥${escapeHtml(data.priceRange)}`
      : "热门演出 · 看前必存";

  const tocThird =
    data.variant === "year-end-archive"
      ? `入场&${data.recapYear}年票`
      : data.variant === "widget-home"
        ? "入场&桌面组件"
        : "入场&记忆胶卷";

  const coreAlbumsHtml = data.bucketed.coreAlbums
    .map((alb, idx) => {
      const img = coreAlbumImgs[idx] || posterDataUrl || "";
      const roleLabels = ["入坑必听代表作", "经典曲目重温", "高频必刷收录"];
      const badge = [alb.year, alb.trackCount ? `${alb.trackCount}首` : null].filter(Boolean).join(" · ") || "代表发行";
      const trackPills = alb.tracks
        .map(t => `<span class="pill" style="padding:6px 14px; font-size:20px;">${escapeHtml(t)}</span>`)
        .join("");

      return `
        <div class="card" style="padding:24px 26px; display:flex; gap:24px; align-items:center;">
          <img src="${img}" style="width:198px; height:198px; border-radius:20px; object-fit:cover; border:1px solid rgba(255,255,255,0.16); flex-shrink:0;" />
          <div style="flex:1; min-width:0;">
            <div style="display:flex; align-items:center; gap:12px;">
              <span class="pill pill-gold" style="padding:5px 14px; font-size:19px;">${escapeHtml(badge)}</span>
              <span style="font-size:20px; color:rgba(244,241,234,0.58);">${roleLabels[idx] || "必听收录"}</span>
            </div>
            <div style="font-size:32px; font-weight:800; margin-top:10px; color:#FAF7F0; white-space:nowrap; overflow:hidden; text-overflow:ellipsis;">《${escapeHtml(alb.cleanTitle)}》</div>
            <div style="display:flex; flex-wrap:wrap; gap:10px; margin-top:15px;">
              ${trackPills || `<span class="pill" style="padding:6px 14px; font-size:20px;">${escapeHtml(alb.cleanTitle)}</span>`}
            </div>
          </div>
        </div>
      `;
    })
    .join("");

  const transitStepsHtml = data.transit.steps
    .map(
      (step, idx) => `
      <div class="card" style="padding:25px 28px; display:flex; gap:22px; align-items:flex-start;">
        <div style="min-width:60px; height:60px; border-radius:18px; background:rgba(231,200,139,0.18); border:1px solid rgba(231,200,139,0.42); display:flex; align-items:center; justify-content:center; font-size:25px; font-weight:800; color:#F3D9A4;">${escapeHtml(step.num || String(idx + 1).padStart(2, "0"))}</div>
        <div style="min-width:0; flex:1;">
          <div style="font-size:27px; font-weight:800; color:#FAF7F0;">${escapeHtml(step.title)}</div>
          <div style="font-size:21px; color:rgba(244,241,234,0.78); margin-top:8px; line-height:1.5;">${escapeHtml(step.detail)}</div>
        </div>
      </div>
    `
    )
    .join("");

  const checkHeadline = data.weekend
    ? `周末奔赴${escapeHtml(data.city)}现场<br/>出门前核对这 5 件事`
    : `下班直奔${escapeHtml(data.city)}看演<br/>出门前核对这 5 件事`;

  // Slide 4 varies cleanly by A/B/C group (1 focused BeforeShow value per variant)
  const slide4 =
    data.variant === "year-end-archive"
      ? {
          name: "slide-04-archive.png",
          html: wrapSlide(`
            <div class="topbar">
              <div class="kicker"><span class="dot"></span>04 · 散场自动归档 · 专属存档房间</div>
              <div class="page-num">04 / 06</div>
            </div>

            <div class="h2">散场不是结束<br/>这一晚会自动落进你的现场档案</div>
            <div class="sub">平时看演习惯用「开场前」归档，每一场都会长成星星、霓虹招牌与回忆册</div>

            ${renderArchiveRoomsSlideHtml({ data })}

            <div class="footer">
              <div class="brand-mark"><span class="brand-badge">开场前</span> 足迹 · 存档房间</div>
              <div>下一页：入场防踩坑清单 →</div>
            </div>
          `),
        }
      : data.variant === "widget-home"
        ? {
            name: "slide-04-widgets.png",
            html: wrapSlide(`
              <div class="topbar">
                <div class="kicker"><span class="dot"></span>04 · 开场前小组件 & 当天首页</div>
                <div class="page-num">04 / 06</div>
              </div>

              <div class="h2">买完票到开演那几天<br/>把倒计时和路线直接放手边</div>
              <div class="sub">桌面/锁屏小组件每天倒数升温，当天首页一站看场馆路线、逐小时天气与亮票码</div>

              ${renderWidgetsAndHomeSlideHtml({ data, posterDataUrl, coreAlbumImg: coreAlbumImgs[0] || posterDataUrl })}

              <div class="footer">
                <div class="brand-mark"><span class="brand-badge">开场前</span> 桌面小组件 & 当天现场</div>
                <div>下一页：入场防踩坑清单 →</div>
              </div>
            `),
          }
        : {
            name: "slide-04-memory.png",
            html: wrapSlide(`
              <div class="topbar">
                <div class="kicker"><span class="dot"></span>04 · 记忆碎片胶卷 & 散场仪式</div>
                <div class="page-num">04 / 06</div>
              </div>

              <div class="h2">别让这一晚<br/>只剩相册里杂乱的视频</div>
              <div class="sub">拍的照片和写下的一句话，按时间自动落成「开场前 / 现场 / 散场后」整晚一卷胶卷</div>

              ${renderMemoryFilmSlideHtml({ data, posterDataUrl, albumDataUrls })}

              <div class="footer">
                <div class="brand-mark"><span class="brand-badge">开场前</span> 记忆碎片 · 散场仪式</div>
                <div>下一页：入场防踩坑清单 →</div>
              </div>
            `),
          };

  // Slide 6 varies cleanly by A/B/C group (keeps tasteful, non-hard-sell attribution)
  const slide6 =
    data.variant === "year-end-archive"
      ? {
          name: "slide-06-beforeshow.png",
          html: wrapSlide(`
            <div class="topbar">
              <div class="kicker"><span class="dot"></span>06 · ${escapeHtml(data.recapYear)} 年终总结 · 分享这一年</div>
              <div class="page-num">06 / 06</div>
            </div>

            <div class="h2">看完年底这场现场<br/>顺手出你的 ${escapeHtml(data.recapYear)} 年度胶片与现场年票</div>
            <div class="sub">一年看过的全部现场自动排进齿孔胶片与年票清单，年底发朋友圈刚刚好</div>

            <div style="margin-top:26px;">
              ${renderYearEndPostersHtml({ data, posterDataUrl, footprintDataUrls })}
            </div>

            <div class="card-warm" style="margin-top:22px; padding:20px 26px;">
              <div style="font-size:25px; font-weight:800; color:#FAF7F0;">💬 你 ${escapeHtml(data.recapYear)} 一共看了几场现场？这场是你的收官场吗？</div>
              <div style="font-size:20px; color:rgba(244,241,234,0.78); margin-top:6px;">评论区留今年最难忘的一场 + 蹲同场搭子</div>
            </div>

            <div class="footer">
              <div class="brand-mark"><span class="brand-badge">开场前</span> BeforeShow · 秀动链接可直接解析添加现场</div>
              <div style="color:#E7C88B;">收藏备用 · 现场见</div>
            </div>
          `),
        }
      : data.variant === "widget-home"
        ? {
            name: "slide-06-beforeshow.png",
            html: wrapSlide(`
              <div class="topbar">
                <div class="kicker"><span class="dot"></span>06 · 当前现场 & 帮我挑一张</div>
                <div class="page-num">06 / 06</div>
              </div>

              <div class="h2">不知道从哪张听起？<br/>在「开场前」把封面抛起来随机抓</div>
              <div class="sub">开演前每天看倒计时升温，用「帮我挑一张」与「本场歌单」提前进入状态</div>

              <div style="margin-top:28px; display:grid; grid-template-columns: 1fr 1fr; gap:36px; align-items:start;">
                <div style="display:flex; flex-direction:column; align-items:center;">
                  ${renderCurrentShowPhoneHtml({ data, posterDataUrl, rawScreenshot: rawCurrent })}
                  <div style="margin-top:16px; text-align:center;">
                    <div style="font-size:24px; font-weight:800; color:#F3D9A4;">当前现场 · 倒计时</div>
                    <div style="font-size:19px; color:rgba(244,241,234,0.68); margin-top:4px;">倒计时 / 路线 / 同行 / 歌单一目了然</div>
                  </div>
                </div>

                <div style="display:flex; flex-direction:column; align-items:center;">
                  ${renderTossPhoneHtml({ data, albumDataUrls, rawScreenshot: rawToss })}
                  <div style="margin-top:16px; text-align:center;">
                    <div style="font-size:24px; font-weight:800; color:#F3D9A4;">听 · 帮我挑一张</div>
                    <div style="font-size:19px; color:rgba(244,241,234,0.68); margin-top:4px;">${data.bucketed.totalCount} 张专辑封面满屏抛洒随机开听</div>
                  </div>
                </div>
              </div>

              <div class="card-warm" style="margin-top:24px; padding:20px 28px;">
                <div style="font-size:25px; font-weight:800; color:#FAF7F0;">💬 去${escapeHtml(data.city)}看${escapeHtml(data.artist)}，你最想在现场听到哪一首？</div>
                <div style="font-size:20px; color:rgba(244,241,234,0.78); margin-top:6px;">评论区留歌名 + 蹲同场搭子，散场一起交流现场感受</div>
              </div>

              <div class="footer">
                <div class="brand-mark"><span class="brand-badge">开场前</span> BeforeShow · 秀动链接可直接解析添加现场</div>
                <div style="color:#E7C88B;">收藏备用 · 现场见</div>
              </div>
            `),
          }
        : {
            name: "slide-06-beforeshow.png",
            html: wrapSlide(`
              <div class="topbar">
                <div class="kicker"><span class="dot"></span>06 · 散场自然归档 · 全部现场海报墙</div>
                <div class="page-num">06 / 06</div>
              </div>

              <div class="h2">一场演出的快乐<br/>从倒计时开始，在足迹里延续</div>
              <div class="sub">开演前每天倒数升温，散场后每一张海报和记忆碎片都自动收进你的现场档案</div>

              <div style="margin-top:28px; display:grid; grid-template-columns: 1fr 1fr; gap:36px; align-items:start;">
                <div style="display:flex; flex-direction:column; align-items:center;">
                  ${renderCurrentShowPhoneHtml({ data, posterDataUrl, rawScreenshot: rawCurrent })}
                  <div style="margin-top:16px; text-align:center;">
                    <div style="font-size:24px; font-weight:800; color:#F3D9A4;">当前现场 · 倒计时</div>
                    <div style="font-size:19px; color:rgba(244,241,234,0.68); margin-top:4px;">倒计时 / 听歌 / 同行 / 记忆一目了然</div>
                  </div>
                </div>

                <div style="display:flex; flex-direction:column; align-items:center;">
                  ${renderFootprintsPhoneHtml({ data, footprintDataUrls, rawScreenshot: rawFootprints })}
                  <div style="margin-top:16px; text-align:center;">
                    <div style="font-size:24px; font-weight:800; color:#F3D9A4;">足迹 · 全部现场海报墙</div>
                    <div style="font-size:19px; color:rgba(244,241,234,0.68); margin-top:4px;">年底一键「分享这一年」出年度海报</div>
                  </div>
                </div>
              </div>

              <div class="card-warm" style="margin-top:24px; padding:20px 28px;">
                <div style="font-size:25px; font-weight:800; color:#FAF7F0;">💬 去${escapeHtml(data.city)}看${escapeHtml(data.artist)}，你最想在现场听到哪一首？</div>
                <div style="font-size:20px; color:rgba(244,241,234,0.78); margin-top:6px;">评论区留歌名 + 蹲同场搭子，散场一起交流现场感受</div>
              </div>

              <div class="footer">
                <div class="brand-mark"><span class="brand-badge">开场前</span> BeforeShow · 秀动链接可直接解析添加现场</div>
                <div style="color:#E7C88B;">收藏备用 · 现场见</div>
              </div>
            `),
          };

  const slides = [
    // Slide 1: Cover (High-CTR Editorial Boarding Pass — pure concert hook, zero hard-sell)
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
          <div class="toc-item"><span class="toc-idx">03</span>${data.bucketed.totalCount}张专辑预习</div>
          <div class="toc-item"><span class="toc-idx">04-06</span>${escapeHtml(tocThird)}</div>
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

    // Slide 2: Venue & Transit (Clean organic guide)
    {
      name: "slide-02-transit.png",
      html: wrapSlide(`
        <div class="topbar">
          <div class="kicker"><span class="dot"></span>02 · 场馆定位与到场指南</div>
          <div class="page-num">02 / 06</div>
        </div>

        <div class="h2">${data.transit.headline}</div>
        <div class="sub">${escapeHtml(data.transit.subtitle)}</div>

        <div class="card-warm" style="padding:28px 32px; margin-top:28px;">
          <div style="display:grid; grid-template-columns: 1fr 1fr; gap:18px 28px;">
            <div>
              <div style="font-size:19px; color:#E7C88B; font-weight:600; letter-spacing:1px;">演出时间</div>
              <div style="font-size:29px; font-weight:800; margin-top:6px;">${escapeHtml(data.cnDate)} ${escapeHtml(data.weekday)}</div>
              <div style="font-size:21px; color:rgba(244,241,234,0.78); margin-top:4px;">${escapeHtml(data.startTime)} 开演${data.priceRange ? ` · 参考 ¥${escapeHtml(data.priceRange)}` : ""}</div>
            </div>
            <div>
              <div style="font-size:19px; color:#E7C88B; font-weight:600; letter-spacing:1px;">演出场馆</div>
              <div style="font-size:28px; font-weight:800; margin-top:6px; line-height:1.25;">${escapeHtml(data.venueShort)}</div>
              <div style="font-size:21px; color:rgba(244,241,234,0.78); margin-top:4px;">${escapeHtml(data.city)}</div>
            </div>
          </div>
          ${
            data.venueAddress
              ? `<div style="margin-top:20px; padding-top:16px; border-top:1px solid rgba(231,200,139,0.22); font-size:21px; color:rgba(244,241,234,0.88); line-height:1.45;">📍 ${escapeHtml(data.venueAddress)}</div>`
              : ""
          }
        </div>

        <div style="margin-top:26px; display:flex; flex-direction:column; gap:18px;">
          ${transitStepsHtml}
        </div>

        <div style="margin-top:22px; padding:20px 24px; border-radius:20px; background:rgba(98, 152, 212, 0.12); border:1px solid rgba(120, 174, 232, 0.28); font-size:21px; color:rgba(244,241,234,0.88); line-height:1.5;">
          💡 <strong>贴心提醒：</strong>${escapeHtml(data.transit.tip)}
        </div>

        <div class="footer">
          <div class="brand-mark"><span class="brand-badge">开场前</span> ${escapeHtml(data.artist)} · ${escapeHtml(data.city)}站</div>
          <div>下一页：核心专辑预习清单 →</div>
        </div>
      `),
    },

    // Slide 3: Core Albums (Clean organic guide)
    {
      name: "slide-03-albums.png",
      html: wrapSlide(`
        <div class="topbar">
          <div class="kicker"><span class="dot"></span>03 · 开演前听歌预习 · 核心专辑</div>
          <div class="page-num">03 / 06</div>
        </div>

        <div class="h2">进场前必刷的 ${data.bucketed.coreAlbums.length} 张专辑<br/>把合唱旋律先捡回来</div>
        <div class="sub">巡演具体曲目以现场为准，先把 ${escapeHtml(data.artist)} 的核心发行重温一遍</div>

        <div style="margin-top:30px; display:flex; flex-direction:column; gap:20px;">
          ${coreAlbumsHtml}
        </div>

        <div style="margin-top:24px; padding:22px 26px; border-radius:20px; background:rgba(231,200,139,0.10); border:1px solid rgba(231,200,139,0.25); font-size:22px; color:rgba(244,241,234,0.88); line-height:1.5;">
          🎧 <strong>预习建议：</strong>开演前每天通勤重温 1 张，前奏一响就能跟上全场节奏。
        </div>

        <div class="footer">
          <div class="brand-mark"><span class="brand-badge">开场前</span> ${escapeHtml(data.artist)} · ${escapeHtml(data.city)}站</div>
          <div>下一页：${data.variant === "year-end-archive" ? "散场存档房间" : data.variant === "widget-home" ? "桌面小组件 & 路线" : "记忆碎片胶卷"} →</div>
        </div>
      `),
    },

    // Slide 4: Single-variable BeforeShow value showcase
    slide4,

    // Slide 5: Checklist (Clean organic guide)
    {
      name: "slide-05-checklist.png",
      html: wrapSlide(`
        <div class="topbar">
          <div class="kicker"><span class="dot"></span>05 · 入场防踩坑清单</div>
          <div class="page-num">05 / 06</div>
        </div>

        <div class="h2">${checkHeadline}</div>
        <div class="sub">面向准备打卡 ${escapeHtml(data.venueShort)} 观众的实操备忘</div>

        <div style="margin-top:30px; display:grid; grid-template-columns: 1fr 1fr; gap:22px;">
          <div class="card" style="padding:30px;">
            <div style="font-family:'SF Mono',Menlo,monospace; font-size:21px; color:#E7C88B; font-weight:700;">CHECK 01</div>
            <div style="font-size:29px; font-weight:800; margin-top:10px;">提前 45–60 分钟到</div>
            <div style="font-size:21px; color:rgba(244,241,234,0.76); margin-top:12px; line-height:1.55;">
              ${escapeHtml(data.startTime)} 正式开演，提前一小时左右到场核验安检最从容；站席想靠前排近距离看舞台建议再早一点排队。
            </div>
          </div>

          <div class="card" style="padding:30px;">
            <div style="font-family:'SF Mono',Menlo,monospace; font-size:21px; color:#E7C88B; font-weight:700;">CHECK 02</div>
            <div style="font-size:29px; font-weight:800; margin-top:10px;">证件 + 票夹提前备好</div>
            <div style="font-size:21px; color:rgba(244,241,234,0.76); margin-top:12px; line-height:1.55;">
              提前确认原购票平台实名入场与电子票规则，排队前调出订单页并随身带好证件，避免人多信号拥堵耽误进场。
            </div>
          </div>

          <div class="card" style="padding:30px;">
            <div style="font-family:'SF Mono',Menlo,monospace; font-size:21px; color:#E7C88B; font-weight:700;">CHECK 03</div>
            <div style="font-size:29px; font-weight:800; margin-top:10px;">洋葱式穿搭更舒服</div>
            <div style="font-size:21px; color:rgba(244,241,234,0.76); margin-top:12px; line-height:1.55;">
              散场晚间室外偏凉，场内站立人多开唱后很快升温，推荐「外套 + 舒适内搭」加好穿平底鞋，站两小时不累脚。
            </div>
          </div>

          <div class="card" style="padding:30px;">
            <div style="font-family:'SF Mono',Menlo,monospace; font-size:21px; color:#E7C88B; font-weight:700;">CHECK 04</div>
            <div style="font-size:29px; font-weight:800; margin-top:10px;">轻装 + 别带外饮</div>
            <div style="font-size:21px; color:rgba(244,241,234,0.76); margin-top:12px; line-height:1.55;">
              Livehouse 安检通常限制自带瓶装饮品与大件行李，尽量背斜挎小包解放双手；带上满电充电宝留到最后安可。
            </div>
          </div>
        </div>

        <div class="card-warm" style="padding:30px 32px; margin-top:22px;">
          <div style="font-family:'SF Mono',Menlo,monospace; font-size:20px; color:#E7C88B; font-weight:700;">CHECK 05 · 散场节奏</div>
          <div style="font-size:26px; font-weight:800; margin-top:8px;">错峰离场 & 留住现场记忆</div>
          <div style="font-size:21px; color:rgba(244,241,234,0.82); margin-top:8px; line-height:1.5;">
            散场瞬间场馆出口与打车点位容易排队，不赶末班车的话可以在周边稍坐 15 分钟顺便整理刚拍的返图和心仪歌单。
          </div>
        </div>

        <div class="footer">
          <div class="brand-mark"><span class="brand-badge">开场前</span> ${escapeHtml(data.artist)} · ${escapeHtml(data.city)}站</div>
          <div>最后一页：${data.variant === "year-end-archive" ? `${data.recapYear} 年终总结年票` : data.variant === "widget-home" ? "当前现场 & 挑歌" : "足迹海报墙"} →</div>
        </div>
      `),
    },

    // Slide 6: Single-variable payoff + tasteful attribution
    slide6,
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
      variant: data.variant,
      slidesDir,
      slidePaths,
      coverPath: slidePaths[0],
      usedSimulatorScreenshots: Boolean(rawToss && rawCurrent && rawFootprints),
    };
  } finally {
    await browser.close();
  }
}

import crypto from "node:crypto";
import fs from "node:fs/promises";
import path from "node:path";

const APP_STORE_URL = "https://apps.apple.com/app/id6780078298";

const CITY_SLUG_MAP = {
  上海: "shanghai",
  北京: "beijing",
  广州: "guangzhou",
  深圳: "shenzhen",
  成都: "chengdu",
  杭州: "hangzhou",
  南京: "nanjing",
  武汉: "wuhan",
  重庆: "chongqing",
  西安: "xian",
  苏州: "suzhou",
  天津: "tianjin",
  长沙: "changsha",
  郑州: "zhengzhou",
  青岛: "qingdao",
  厦门: "xiamen",
  福州: "fuzhou",
  宁波: "ningbo",
  合肥: "hefei",
  济南: "jinan",
  佛山: "foshan",
  东莞: "dongguan",
  昆明: "kunming",
  沈阳: "shenyang",
  大连: "dalian",
  哈尔滨: "haerbin",
  太原: "taiyuan",
  海口: "haikou",
  三亚: "sanya",
  南昌: "nanchang",
  贵阳: "guiyang",
  南宁: "nanning",
  珠海: "zhuhai",
  无锡: "wuxi",
  常州: "changzhou",
  温州: "wenzhou",
  泉州: "quanzhou",
  石家庄: "shijiazhuang",
  长春: "changchun",
  兰州: "lanzhou",
  乌鲁木齐: "wulumuqi",
  呼和浩特: "huhehaote",
  银川: "yinchuan",
  西宁: "xining",
  香港: "hongkong",
  澳门: "macau",
  台北: "taipei",
};

export function escapeHtml(value) {
  return String(value ?? "")
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;")
    .replace(/'/g, "&#39;");
}

function safeJsonLd(obj) {
  return JSON.stringify(obj)
    .replace(/</g, "\\u003c")
    .replace(/>/g, "\\u003e")
    .replace(/&/g, "\\u0026");
}

export function citySlugOf(city) {
  const clean = String(city || "").trim().replace(/市$/, "");
  if (CITY_SLUG_MAP[clean]) return CITY_SLUG_MAP[clean];
  if (/^[a-z0-9-]+$/i.test(clean)) return clean.toLowerCase();
  const hash = crypto.createHash("sha1").update(clean || "other").digest("hex").slice(0, 8);
  return `city-${hash}`;
}

function formatDateText(show) {
  const start = String(show.date || "").trim();
  const end = String(show.endDate || "").trim();
  const time = /^\d{2}:\d{2}$/.test(show.startTime || "") ? ` ${show.startTime}` : "";
  if (end && end !== start) return `${start} – ${end}${time}`;
  return `${start}${time}`;
}

function isoDateTime(dateStr, timeStr) {
  if (!dateStr) return undefined;
  const safeTime = /^\d{2}:\d{2}$/.test(timeStr || "") ? timeStr : "19:30";
  return `${dateStr}T${safeTime}:00+08:00`;
}

const SHARED_STYLES = `
:root{color-scheme:dark;--bg:#07070b;--surface:rgba(245,241,233,.05);--border:rgba(245,241,233,.13);--text:#f5f1e9;--soft:#b6b0bc;--muted:#827c8c;--accent:#f5f1e9;--crimson:#d92b3a}
*{box-sizing:border-box;margin:0;padding:0}
body{min-height:100dvh;background:radial-gradient(ellipse 80% 42% at 50% 0%,rgba(217,43,58,.14),rgba(255,179,107,.06) 45%,transparent 72%),var(--bg);color:var(--text);font-family:-apple-system,BlinkMacSystemFont,"SF Pro Text","PingFang SC","Hiragino Sans GB",sans-serif;line-height:1.6;-webkit-font-smoothing:antialiased}
a{color:inherit;text-decoration:none}
.wrap{max-width:780px;margin:0 auto;padding:24px 20px 64px}
.crumb{display:flex;flex-wrap:wrap;gap:8px;align-items:center;font-size:13px;color:var(--soft);margin-bottom:20px}
.crumb a:hover{color:var(--text);text-decoration:underline}
.hero{background:var(--surface);border:1px solid var(--border);border-radius:18px;padding:22px;margin-bottom:18px}
.badge-row{display:flex;flex-wrap:wrap;gap:8px;margin-bottom:12px}
.badge{display:inline-flex;align-items:center;padding:3px 10px;border-radius:999px;font-size:12px;border:1px solid var(--border);color:var(--soft)}
.badge-live{border-color:rgba(217,43,58,.45);color:#ff9aa3;background:rgba(217,43,58,.12)}
h1{font-size:clamp(22px,4.2vw,30px);line-height:1.28;letter-spacing:-.02em;margin-bottom:14px}
.meta{display:grid;grid-template-columns:repeat(auto-fit,minmax(210px,1fr));gap:10px 16px;font-size:14px;color:var(--soft);margin-bottom:18px}
.meta strong{display:block;font-size:11px;font-weight:500;color:var(--muted);margin-bottom:2px}
.cta-row{display:flex;flex-wrap:wrap;gap:10px;margin-top:6px}
.btn{display:inline-flex;align-items:center;justify-content:center;padding:11px 18px;border-radius:12px;font-size:14px;font-weight:600;border:1px solid var(--border)}
.btn-primary{background:var(--text);color:#0b0b10;border-color:var(--text)}
.btn-secondary{background:rgba(245,241,233,.08);color:var(--text)}
.section{background:var(--surface);border:1px solid var(--border);border-radius:16px;padding:18px 20px;margin-bottom:16px}
.section h2{font-size:16px;margin-bottom:12px;letter-spacing:-.01em}
.song-list{list-style:none;display:grid;grid-template-columns:repeat(auto-fill,minmax(210px,1fr));gap:8px 14px}
.song-item{display:flex;gap:8px;font-size:13.5px;color:var(--text);padding:6px 0;border-bottom:1px solid rgba(245,241,233,.07)}
.song-num{color:var(--muted);font-variant-numeric:tabular-nums;min-width:24px}
.pill-list{display:flex;flex-wrap:wrap;gap:8px}
.pill{padding:6px 12px;border-radius:999px;background:rgba(245,241,233,.07);border:1px solid var(--border);font-size:13px;color:var(--soft)}
.pill:hover,.pill-active{color:var(--text);border-color:rgba(245,241,233,.35)}
.show-grid{display:grid;grid-template-columns:repeat(auto-fill,minmax(230px,1fr));gap:12px}
.show-card{display:flex;flex-direction:column;gap:6px;padding:14px;border-radius:14px;background:rgba(245,241,233,.04);border:1px solid var(--border)}
.show-card:hover{border-color:rgba(245,241,233,.32)}
.show-card-title{font-size:14.5px;font-weight:600;line-height:1.38}
.show-card-meta{font-size:12.5px;color:var(--soft)}
footer{margin-top:28px;font-size:12px;color:var(--muted);display:flex;flex-wrap:wrap;justify-content:space-between;gap:8px}
`;

export function renderShowSeoPage(show, { siteOrigin = "https://beforeshow.doublewaterapps.com", relatedShows = [] } = {}) {
  const origin = siteOrigin.replace(/\/$/, "");
  const city = String(show.city || "").trim();
  const citySlug = citySlugOf(city);
  const canonicalUrl = `${origin}/approvals/show/${encodeURIComponent(show._id)}/`;
  const cityUrl = `/approvals/city/${citySlug}/`;
  const shareHref = show.shareToken ? `/s/${encodeURIComponent(show.shareToken)}` : APP_STORE_URL;
  const setlist = Array.isArray(show.setlist) ? show.setlist : [];
  const artists = (show.artists || [])
    .map(a => (typeof a === "string" ? a : a?.name))
    .map(v => String(v || "").trim())
    .filter(Boolean);
  const dateText = formatDateText(show);

  const titleSuffix = setlist.length > 0 ? "演出时间、场馆与报批歌单" : "演出时间与官方报批信息";
  const pageTitle = `${show.name}（${city}）${titleSuffix} | 开场前 BeforeShow`;
  const descParts = [
    `${show.name}官方过审信息：${dateText}`,
    city && show.venueName ? `${city}·${show.venueName}` : city || show.venueName,
    artists.length > 0 ? `阵容：${artists.slice(0, 4).join(" / ")}` : "",
    setlist.length > 0 ? `含 ${setlist.length} 首官方报批歌单` : "",
    show.approvalNo ? `批文号 ${show.approvalNo}` : "",
    "打开《开场前 BeforeShow》iOS App 一键开启锁屏倒计时与演出预习。",
  ].filter(Boolean);
  const description = descParts.join("，");

  const jsonLd = {
    "@context": "https://schema.org",
    "@type": "MusicEvent",
    name: show.name,
    startDate: isoDateTime(show.date, show.startTime),
    ...(show.endDate ? { endDate: isoDateTime(show.endDate, "22:30") } : {}),
    eventStatus: "https://schema.org/EventScheduled",
    eventAttendanceMode: "https://schema.org/OfflineEventAttendanceMode",
    location: {
      "@type": "Place",
      name: show.venueName || city,
      address: {
        "@type": "PostalAddress",
        addressLocality: city,
        streetAddress: show.venueAddress || show.venueName || city,
        addressCountry: "CN",
      },
    },
    ...(artists.length > 0
      ? {
          performer: artists.map(name => ({
            "@type": "MusicGroup",
            name,
          })),
        }
      : {}),
    ...(show.coverImageURL ? { image: [show.coverImageURL] } : {}),
    url: canonicalUrl,
    description,
  };

  const setlistSection =
    setlist.length > 0
      ? `<section class="section">
          <h2>官方报批歌单（共 ${setlist.length} 首）</h2>
          <ol class="song-list">
            ${setlist
              .map(
                (song, idx) =>
                  `<li class="song-item"><span class="song-num">${String(song.order ?? idx + 1).padStart(2, "0")}</span><span>${escapeHtml(song.title)}${song.isNewlyAdded ? " · 新增" : ""}</span></li>`
              )
              .join("")}
          </ol>
        </section>`
      : "";

  const relatedSection =
    relatedShows.length > 0
      ? `<section class="section">
          <h2>${escapeHtml(city)}更多近期官方过审演出</h2>
          <div class="show-grid">
            ${relatedShows
              .slice(0, 6)
              .map(
                item => `<a class="show-card" href="/approvals/show/${encodeURIComponent(item._id)}/">
                  <div class="show-card-title">${escapeHtml(item.name)}</div>
                  <div class="show-card-meta">${escapeHtml(formatDateText(item))} · ${escapeHtml(item.venueName || item.city)}</div>
                </a>`
              )
              .join("")}
          </div>
        </section>`
      : "";

  return `<!doctype html>
<html lang="zh-CN">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover" />
  <title>${escapeHtml(pageTitle)}</title>
  <meta name="description" content="${escapeHtml(description)}" />
  <link rel="canonical" href="${escapeHtml(canonicalUrl)}" />
  <link rel="icon" href="/app-icon.png" type="image/png" />
  <meta property="og:type" content="website" />
  <meta property="og:title" content="${escapeHtml(pageTitle)}" />
  <meta property="og:description" content="${escapeHtml(description)}" />
  <meta property="og:url" content="${escapeHtml(canonicalUrl)}" />
  ${show.coverImageURL ? `<meta property="og:image" content="${escapeHtml(show.coverImageURL)}" />` : ""}
  <script type="application/ld+json">${safeJsonLd(jsonLd)}</script>
  <style>${SHARED_STYLES}</style>
</head>
<body>
  <main class="wrap">
    <nav class="crumb" aria-label="面包屑导航">
      <a href="/">开场前</a>
      <span>/</span>
      <a href="/approvals/">全国过审快报</a>
      <span>/</span>
      <a href="${cityUrl}">${escapeHtml(city)}演出</a>
    </nav>

    <article class="hero">
      <div class="badge-row">
        <span class="badge badge-live">官方文旅过审</span>
        <span class="badge">${escapeHtml(city)}</span>
        ${setlist.length > 0 ? `<span class="badge">报批歌单 ${setlist.length} 首</span>` : ""}
      </div>
      <h1>${escapeHtml(show.name)}</h1>
      <div class="meta">
        <div><strong>演出日期</strong>${escapeHtml(dateText)}</div>
        <div><strong>演出场馆</strong>${escapeHtml(show.venueName || "待公布")}${show.venueAddress ? ` · ${escapeHtml(show.venueAddress)}` : ""}</div>
        ${artists.length > 0 ? `<div><strong>报批阵容</strong>${escapeHtml(artists.join(" / "))}</div>` : ""}
        ${show.approvalNo ? `<div><strong>审批文号</strong>${escapeHtml(show.approvalNo)}</div>` : ""}
      </div>
      <div class="cta-row">
        <a class="btn btn-primary" href="${shareHref}">在开场前 App 一键倒数与预习</a>
        <a class="btn btn-secondary" href="${APP_STORE_URL}" rel="noopener">App Store 下载《开场前》</a>
      </div>
    </article>

    ${setlistSection}

    <section class="section">
      <h2>官方公示来源</h2>
      <p style="font-size:13.5px;color:var(--soft);margin-bottom:10px">
        本页演出与曲目信息整理自官方文旅部门公开行政许可信息（${escapeHtml(show.approvalSourcePlatform || "政府文旅官网")}），实际演出现场曲目与时间以主办方最终公布为准。
      </p>
      <a class="pill" href="${escapeHtml(show.approvalSourceURL)}" target="_blank" rel="noopener noreferrer">查看政府官网原公示 ↗</a>
    </section>

    ${relatedSection}

    <footer>
      <span>开场前 BeforeShow · 在灯亮之前，先进入状态</span>
      <a href="${cityUrl}">查看${escapeHtml(city)}全部过审演出 →</a>
    </footer>
  </main>
</body>
</html>
`;
}

export function renderCitySeoPage(
  city,
  shows,
  { siteOrigin = "https://beforeshow.doublewaterapps.com", allCities = [] } = {}
) {
  const origin = siteOrigin.replace(/\/$/, "");
  const slug = citySlugOf(city);
  const canonicalUrl = `${origin}/approvals/city/${slug}/`;
  const setlistCount = shows.filter(s => Array.isArray(s.setlist) && s.setlist.length > 0).length;
  const pageTitle = `${city}近期官方过审演唱会与音乐节排期（${shows.length} 场）| 开场前 BeforeShow`;
  const description = `实时汇总${city} ${shows.length} 场政府文旅官方过审演唱会、音乐节与 Livehouse 排期${setlistCount > 0 ? `（含 ${setlistCount} 场官方报批歌单）` : ""}，打开《开场前》一键添加锁屏倒计时与行前听歌预习。`;

  const jsonLd = {
    "@context": "https://schema.org",
    "@type": "ItemList",
    name: `${city}官方过审演出列表`,
    numberOfItems: shows.length,
    itemListElement: shows.slice(0, 50).map((show, idx) => ({
      "@type": "ListItem",
      position: idx + 1,
      name: show.name,
      url: `${origin}/approvals/show/${encodeURIComponent(show._id)}/`,
    })),
  };

  return `<!doctype html>
<html lang="zh-CN">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover" />
  <title>${escapeHtml(pageTitle)}</title>
  <meta name="description" content="${escapeHtml(description)}" />
  <link rel="canonical" href="${escapeHtml(canonicalUrl)}" />
  <link rel="icon" href="/app-icon.png" type="image/png" />
  <meta property="og:type" content="website" />
  <meta property="og:title" content="${escapeHtml(pageTitle)}" />
  <meta property="og:description" content="${escapeHtml(description)}" />
  <meta property="og:url" content="${escapeHtml(canonicalUrl)}" />
  <script type="application/ld+json">${safeJsonLd(jsonLd)}</script>
  <style>${SHARED_STYLES}</style>
</head>
<body>
  <main class="wrap">
    <nav class="crumb" aria-label="面包屑导航">
      <a href="/">开场前</a>
      <span>/</span>
      <a href="/approvals/">全国过审快报</a>
      <span>/</span>
      <span>${escapeHtml(city)}</span>
    </nav>

    <section class="hero">
      <div class="badge-row">
        <span class="badge badge-live">每日自动同步 *.gov.cn</span>
        <span class="badge">${shows.length} 场即将开演</span>
        ${setlistCount > 0 ? `<span class="badge">${setlistCount} 场含报批歌单</span>` : ""}
      </div>
      <h1>${escapeHtml(city)}官方过审演唱会与音乐节排期</h1>
      <p style="font-size:14px;color:var(--soft);margin-bottom:16px">${escapeHtml(description)}</p>
      <div class="cta-row">
        <a class="btn btn-primary" href="${APP_STORE_URL}" rel="noopener">App Store 下载《开场前》</a>
        <a class="btn btn-secondary" href="/approvals/">切换全国交互筛选版</a>
      </div>
    </section>

    <section class="section">
      <h2>${escapeHtml(city)}演出列表</h2>
      <div class="show-grid">
        ${shows
          .map(show => {
            const songCount = Array.isArray(show.setlist) ? show.setlist.length : 0;
            return `<a class="show-card" href="/approvals/show/${encodeURIComponent(show._id)}/">
              <div class="show-card-title">${escapeHtml(show.name)}</div>
              <div class="show-card-meta">${escapeHtml(formatDateText(show))}</div>
              <div class="show-card-meta">${escapeHtml(show.venueName || show.city)}${songCount > 0 ? ` · 报批歌单 ${songCount} 首` : ""}</div>
            </a>`;
          })
          .join("")}
      </div>
    </section>

    ${
      allCities.length > 1
        ? `<section class="section">
            <h2>全国其他热门城市</h2>
            <div class="pill-list">
              ${allCities
                .slice(0, 24)
                .map(
                  c =>
                    `<a class="pill${c.slug === slug ? " pill-active" : ""}" href="/approvals/city/${c.slug}/">${escapeHtml(c.city)} (${c.count})</a>`
                )
                .join("")}
            </div>
          </section>`
        : ""
    }

    <footer>
      <span>开场前 BeforeShow · 在灯亮之前，先进入状态</span>
      <a href="/approvals/">返回全国过审快报 →</a>
    </footer>
  </main>
</body>
</html>
`;
}

export function renderSitemapXml({
  siteOrigin = "https://beforeshow.doublewaterapps.com",
  lastmod,
  cities = [],
  shows = [],
}) {
  const origin = siteOrigin.replace(/\/$/, "");
  const entries = [
    { loc: `${origin}/`, lastmod, changefreq: "weekly", priority: "1.0" },
    { loc: `${origin}/approvals/`, lastmod, changefreq: "daily", priority: "0.9" },
    { loc: `${origin}/link-guide/`, lastmod: "2026-08-10", changefreq: "monthly", priority: "0.6" },
    { loc: `${origin}/playlist-guide/`, lastmod: "2026-11-14", changefreq: "monthly", priority: "0.6" },
    { loc: `${origin}/privacy/`, lastmod: "2026-08-18", changefreq: "monthly", priority: "0.4" },
    { loc: `${origin}/terms/`, lastmod: "2026-08-18", changefreq: "monthly", priority: "0.4" },
  ];

  for (const c of cities) {
    entries.push({
      loc: `${origin}/approvals/city/${c.slug}/`,
      lastmod,
      changefreq: "daily",
      priority: "0.8",
    });
  }

  for (const show of shows) {
    const hasSetlist = Array.isArray(show.setlist) && show.setlist.length > 0;
    entries.push({
      loc: `${origin}/approvals/show/${encodeURIComponent(show._id)}/`,
      lastmod,
      changefreq: "weekly",
      priority: hasSetlist ? "0.8" : "0.7",
    });
  }

  const body = entries
    .map(
      e =>
        `  <url>\n    <loc>${escapeHtml(e.loc)}</loc>\n    <lastmod>${escapeHtml(e.lastmod)}</lastmod>\n    <changefreq>${e.changefreq}</changefreq>\n    <priority>${e.priority}</priority>\n  </url>`
    )
    .join("\n");

  return `<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n${body}\n</urlset>\n`;
}

export async function buildApprovalsSeoPages(
  shows,
  { publicDir, siteOrigin = "https://beforeshow.doublewaterapps.com", lastmod } = {}
) {
  const approvalsDir = path.join(publicDir, "approvals");
  const showRoot = path.join(approvalsDir, "show");
  const cityRoot = path.join(approvalsDir, "city");

  await fs.rm(showRoot, { recursive: true, force: true });
  await fs.rm(cityRoot, { recursive: true, force: true });
  await fs.mkdir(showRoot, { recursive: true });
  await fs.mkdir(cityRoot, { recursive: true });

  const byCity = new Map();
  for (const show of shows) {
    const city = String(show.city || "其他").trim() || "其他";
    if (!byCity.has(city)) byCity.set(city, []);
    byCity.get(city).push(show);
  }

  const allCities = [...byCity.entries()]
    .map(([city, list]) => ({ city, slug: citySlugOf(city), count: list.length, shows: list }))
    .sort((a, b) => b.count - a.count || a.city.localeCompare(b.city, "zh-CN"));

  for (const entry of allCities) {
    const dir = path.join(cityRoot, entry.slug);
    await fs.mkdir(dir, { recursive: true });
    const html = renderCitySeoPage(entry.city, entry.shows, { siteOrigin, allCities });
    await fs.writeFile(path.join(dir, "index.html"), html, "utf8");
  }

  for (const show of shows) {
    const city = String(show.city || "其他").trim() || "其他";
    const relatedShows = (byCity.get(city) || []).filter(item => item._id !== show._id);
    const dir = path.join(showRoot, show._id);
    await fs.mkdir(dir, { recursive: true });
    const html = renderShowSeoPage(show, { siteOrigin, relatedShows });
    await fs.writeFile(path.join(dir, "index.html"), html, "utf8");
  }

  const sitemapXml = renderSitemapXml({
    siteOrigin,
    lastmod: lastmod || new Date().toISOString().slice(0, 10),
    cities: allCities,
    shows,
  });
  await fs.writeFile(path.join(publicDir, "sitemap.xml"), sitemapXml, "utf8");

  return {
    showPageCount: shows.length,
    cityPageCount: allCities.length,
    sitemapUrls: 6 + allCities.length + shows.length,
  };
}

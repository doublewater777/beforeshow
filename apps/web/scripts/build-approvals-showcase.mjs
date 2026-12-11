import fs from "node:fs/promises";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { buildApprovalsSeoPages } from "./build-approvals-seo.mjs";
import { GOV_APPROVED_SHOWS } from "./data/gov-approved-shows.mjs";
import { generateSocialCopyPack } from "./poster-renderer/copywriter.mjs";
import { buildPublishPacks } from "./poster-renderer/publishPack.mjs";
import { loadArtistArtworkCache } from "./poster-renderer/fetchArtistArtwork.mjs";
import { encodeQrMatrix } from "./poster-renderer/qrcodeSvg.mjs";
import { renderApprovedShowCovers } from "./poster-renderer/renderPoster.mjs";
import { encodeApprovedShowShareUrl } from "./poster-renderer/shareLink.mjs";
import {
  deriveCoverHero,
  formatDateRange,
  formatDisplaySongTitle,
  formatVenueDisplay,
  selectFeaturedSongs,
} from "./poster-renderer/template.mjs";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const PUBLIC_DIR = path.resolve(__dirname, "../public");
const PUBLIC_APPROVALS_DIR = path.join(PUBLIC_DIR, "approvals");
const PUBLIC_COVERS_DIR = path.join(PUBLIC_APPROVALS_DIR, "covers");
const SITE_ORIGIN = "https://beforeshow.doublewaterapps.com";
const SHARED_FN_DIR = path.resolve(__dirname, "../functions/_shared");
const IOS_RESOURCES_DIR = path.resolve(__dirname, "../../ios/BeforeShow/Resources");
const PACK_OUT_DIR = "/tmp/beforeshow-publish-pack";
const STANDALONE_APP_DIR = "/tmp/beforeshow-app";
const CRAWLED_DATA_PATH = path.join(__dirname, "data/gov-crawled-shows.json");
const TODAY_CUTOFF = new Intl.DateTimeFormat("en-CA", {
  timeZone: "Asia/Shanghai",
  year: "numeric",
  month: "2-digit",
  day: "2-digit",
}).format(new Date());

function unixAtShanghai(dateStr, timeStr = "00:00") {
  const safeTime = /^\d{2}:\d{2}$/.test(timeStr || "") ? timeStr : "19:30";
  const iso = `${dateStr}T${safeTime}:00+08:00`;
  return Math.floor(Date.parse(iso) / 1000);
}

function normTitleKey(name) {
  return String(name || "")
    .toLowerCase()
    .replace(/[\s\-—·•「」《》【】()（）“”"']/g, "")
    .slice(0, 22);
}

function normPermitKey(permit) {
  const s = String(permit || "").replace(/[\s\[\]〔〕()（）号]/g, "");
  if (!s || /文旅审批已通过|近期公示/.test(s)) return "";
  return s;
}

async function loadMergedOfficialShows() {
  let crawled = [];
  try {
    const raw = JSON.parse(await fs.readFile(CRAWLED_DATA_PATH, "utf8"));
    if (Array.isArray(raw?.shows)) crawled = raw.shows;
  } catch {}

  const merged = [];
  const seenIds = new Set();
  const seenPermits = new Set();
  const seenCityDateTitle = new Set();
  const seenCityDateArtist = new Set();

  // Curated records first so official setlists & exact times always win
  for (const item of [...GOV_APPROVED_SHOWS, ...crawled]) {
    const effectiveEnd = item.endDate || item.date || "";
    if (!effectiveEnd || effectiveEnd < TODAY_CUTOFF) continue;

    if (!item._id || seenIds.has(item._id)) continue;
    let parsedUrl;
    try {
      parsedUrl = new URL(item.approvalSourceURL);
    } catch {
      throw new Error(`Invalid approvalSourceURL on ${item._id}: ${item.approvalSourceURL}`);
    }
    if (!/\.gov\.cn$/i.test(parsedUrl.hostname)) {
      throw new Error(
        `[STRICT GOV-ONLY VIOLATION] ${item._id} uses non-gov domain "${parsedUrl.hostname}" (${item.approvalSourceURL})`
      );
    }

    const permitKey = normPermitKey(item.approvalNo);
    const titleKey = `${item.city}|${item.date}|${normTitleKey(item.name)}`;
    const primaryArtist = item.artists?.[0]?.name?.trim()?.toLowerCase() || "";
    const artistKey = primaryArtist ? `${item.city}|${item.date}|${primaryArtist}` : "";

    if ((permitKey && seenPermits.has(permitKey)) || seenCityDateTitle.has(titleKey) || (artistKey && seenCityDateArtist.has(artistKey))) {
      continue;
    }

    seenIds.add(item._id);
    if (permitKey) seenPermits.add(permitKey);
    seenCityDateTitle.add(titleKey);
    if (artistKey) seenCityDateArtist.add(artistKey);
    merged.push(item);
  }
  return merged;
}

const RAW_SHOWS = (await loadMergedOfficialShows()).sort((a, b) => {
  const aHasSetlist = Array.isArray(a.setlist) && a.setlist.length > 0;
  const bHasSetlist = Array.isArray(b.setlist) && b.setlist.length > 0;
  if (aHasSetlist !== bHasSetlist) return aHasSetlist ? -1 : 1;
  if (a.date !== b.date) return a.date.localeCompare(b.date);
  return a._id.localeCompare(b._id);
});

const artistArtworkCache = await loadArtistArtworkCache();

const enrichedShows = RAW_SHOWS.map(show => {
  const startDayUnix = unixAtShanghai(show.date, "00:00");
  const startTimeUnix = unixAtShanghai(show.date, show.startTime || "19:30");
  const endDayUnix = show.endDate ? unixAtShanghai(show.endDate, "00:00") : null;
  const isFestival = show.eventCategory === "festival" || /音乐节/.test(String(show.name || ""));
  const artistAvatarsMap = {};
  if (!isFestival) {
    for (const artist of show.artists || []) {
      const artistName = artist?.name?.trim();
      const entry = artistName ? artistArtworkCache[artistName] : null;
      if (typeof entry?.photoURL === "string" && /^https?:\/\//i.test(entry.photoURL)) {
        artistAvatarsMap[artistName] = entry.photoURL;
      }
    }
  }
  const primaryArtistName = show.artists?.[0]?.name?.trim();
  const artistAvatarURL =
    (primaryArtistName && artistAvatarsMap[primaryArtistName]) || null;
  const artistAvatars = Object.keys(artistAvatarsMap).length > 0 ? artistAvatarsMap : null;
  const customCoverURL =
    typeof show.coverImageURL === "string" && /^https?:\/\//i.test(show.coverImageURL.trim())
      ? show.coverImageURL.trim()
      : null;
  const coverImageURL = customCoverURL || `${SITE_ORIGIN}/approvals/covers/${show._id}.jpg`;
  const withTimes = {
    ...show,
    artistAvatarURL,
    artistAvatars,
    coverImageURL: customCoverURL,
    startDayUnix,
    startTimeUnix,
    endDayUnix,
    endTimeUnix: null,
  };
  const shareUrl = encodeApprovedShowShareUrl(withTimes);
  withTimes.coverImageURL = coverImageURL;
  const shareToken = shareUrl.split("/s/")[1];
  const qr = encodeQrMatrix(shareUrl);
  const qrBits = qr.modules.map(row => Array.from(row).join("")).join("");
  const hero = deriveCoverHero(withTimes);
  const featuredSongs = selectFeaturedSongs(withTimes.setlist || [], 10).map(s => ({
    order: s.order,
    displayTitle: formatDisplaySongTitle(s),
    isNewlyAdded: Boolean(s.isNewlyAdded),
  }));
  const full = {
    ...withTimes,
    shareUrl,
    shareToken,
    posterMeta: {
      hero,
      dateDisplay: formatDateRange(withTimes),
      venueDisplay: formatVenueDisplay(withTimes),
      featuredSongs,
      qrSize: qr.size,
      qrBits,
    },
  };
  const copyPack = generateSocialCopyPack(full);
  return { ...full, copyPack };
});

// 1. Write lightweight fallback catalog for Cloudflare Pages `/s/[token]`
await fs.mkdir(SHARED_FN_DIR, { recursive: true });
const fnCatalogMap = {};
for (const s of enrichedShows) {
  fnCatalogMap[s._id] = {
    _id: s._id,
    approvalType: s.approvalType,
    amendmentSummary: s.amendmentSummary,
    artists: s.artists,
    setlist: s.setlist,
  };
}
await fs.writeFile(
  path.join(SHARED_FN_DIR, "approvedCatalog.js"),
  `// Auto-generated by scripts/build-approvals-showcase.mjs\nexport const APPROVED_SHOWS_FALLBACK = ${JSON.stringify(fnCatalogMap, null, 2)};\n`,
  "utf8"
);

// 2. Write production Web catalog (`catalog.js` + `catalog.json` for iOS live sync)
const webCatalog = enrichedShows.map(show => {
  const setlistPages = Math.ceil((show.setlist?.length || 0) / 15);
  return {
    ...show,
    sharePageHref: `/s/${show.shareToken}`,
    guideHref: `/playlist-guide/`,
    pageCount: 1 + setlistPages,
    posterAssets: null,
  };
});

await fs.mkdir(PUBLIC_APPROVALS_DIR, { recursive: true });
await fs.writeFile(
  path.join(PUBLIC_APPROVALS_DIR, "catalog.js"),
  `window.__BS_APPROVALS_CATALOG__ = ${JSON.stringify(webCatalog, null, 2)};\n`,
  "utf8"
);

const iosSeedItems = enrichedShows.map(s => ({
  id: s._id,
  region: s.region,
  city: s.city,
  name: s.name,
  date: s.date,
  startTime: s.startTime,
  hasExactStartTime: s.hasExactStartTime,
  endDate: s.endDate,
  venueName: s.venueName,
  venueAddress: s.venueAddress,
  approvalNo: s.approvalNo,
  approvalSourcePlatform: s.approvalSourcePlatform,
  approvalSourceURL: s.approvalSourceURL,
  approvalType: s.approvalType,
  amendmentSummary: s.amendmentSummary,
  artists: s.artists.map(a => a.name),
  setlist: s.setlist.map(song => ({
    order: song.order,
    title: song.title,
    artistName: song.artistName,
    isNewlyAdded: song.isNewlyAdded,
  })),
  coverImageURL: s.coverImageURL,
  artistAvatarURL: s.artistAvatarURL,
  ...(s.artistAvatars ? { artistAvatars: s.artistAvatars } : {}),
  shareUrl: s.shareUrl,
}));

await fs.writeFile(
  path.join(PUBLIC_APPROVALS_DIR, "catalog.json"),
  JSON.stringify({ ok: true, updatedAt: TODAY_CUTOFF, shows: iosSeedItems }, null, 2) + "\n",
  "utf8"
);

// 2b. Generate static SEO landing pages for every city & approved show + refresh sitemap.xml
const seoSummary = await buildApprovalsSeoPages(enrichedShows, {
  publicDir: PUBLIC_DIR,
  siteOrigin: SITE_ORIGIN,
  lastmod: TODAY_CUTOFF,
});

// 3. Write bundled offline seed into iOS Resources so the iOS App channel opens instantaneously
await fs.mkdir(IOS_RESOURCES_DIR, { recursive: true });
await fs.writeFile(
  path.join(IOS_RESOURCES_DIR, "approved_shows_seed.json"),
  JSON.stringify({ ok: true, updatedAt: TODAY_CUTOFF, shows: iosSeedItems }, null, 2) + "\n",
  "utf8"
);

// 4. Build web/app cover JPGs + local standalone finished app + featured PNG publish packs on macOS
if (process.platform === "darwin" && !process.argv.includes("--web-only")) {
  await fs.mkdir(PUBLIC_COVERS_DIR, { recursive: true });
  const activeCoverNames = new Set(enrichedShows.map(s => `${s._id}.jpg`));
  for (const existingFile of await fs.readdir(PUBLIC_COVERS_DIR)) {
    if (existingFile.endsWith(".jpg") && !activeCoverNames.has(existingFile)) {
      await fs.rm(path.join(PUBLIC_COVERS_DIR, existingFile), { force: true });
    }
  }
  await renderApprovedShowCovers(enrichedShows, { outputDir: PUBLIC_COVERS_DIR });

  const { onRequestGet: renderSharePage } = await import("../functions/s/[token].js");
  const featuredPackShows = [
    ...enrichedShows.filter(s => (s.setlist?.length || 0) > 0),
    ...enrichedShows.filter(s => (s.setlist?.length || 0) === 0).slice(0, 16),
  ];
  const packSummary = await buildPublishPacks(featuredPackShows, { outputRoot: PACK_OUT_DIR });
  const packById = new Map(packSummary.packs.map(p => [p.id, p]));

  await fs.rm(STANDALONE_APP_DIR, { recursive: true, force: true });
  await fs.mkdir(path.join(STANDALONE_APP_DIR, "approvals"), { recursive: true });
  await fs.mkdir(path.join(STANDALONE_APP_DIR, "share"), { recursive: true });
  await fs.mkdir(path.join(STANDALONE_APP_DIR, "playlist-guide"), { recursive: true });

  await fs.copyFile(path.join(PUBLIC_DIR, "app-icon.png"), path.join(STANDALONE_APP_DIR, "app-icon.png"));
  await fs.copyFile(
    path.join(PUBLIC_DIR, "playlist-guide/export-sheet.jpg"),
    path.join(STANDALONE_APP_DIR, "playlist-guide/export-sheet.jpg")
  );
  const guideHtml = (await fs.readFile(path.join(PUBLIC_DIR, "playlist-guide/index.html"), "utf8"))
    .replace(/href="\/"/g, 'href="../approvals/index.html"')
    .replace(/src="\/playlist-guide\/export-sheet\.jpg"/g, 'src="./export-sheet.jpg"')
    .replace(/href="\/app-icon\.png"/g, 'href="../app-icon.png"');
  await fs.writeFile(path.join(STANDALONE_APP_DIR, "playlist-guide/index.html"), guideHtml, "utf8");
  await fs.cp(PACK_OUT_DIR, path.join(STANDALONE_APP_DIR, "posters"), { recursive: true });
  await fs.cp(PUBLIC_COVERS_DIR, path.join(STANDALONE_APP_DIR, "approvals/covers"), { recursive: true });

  for (const show of enrichedShows) {
    const response = await Promise.resolve(
      renderSharePage({
        request: { headers: { get: name => (name.toLowerCase() === "accept-language" ? "zh-CN" : "") } },
        params: { token: show.shareToken },
        env: {},
        loadApproval: async () => show,
      })
    );
    let shareHtml = await response.text();
    shareHtml = shareHtml
      .replace(/https?:\/\/[^/]+\/app-icon\.png/g, "../app-icon.png")
      .replace(/https?:\/\/[^/]+\/approvals\/covers\//g, "../approvals/covers/")
      .replace(/href="\/app-icon\.png"/g, 'href="../app-icon.png"')
      .replace(
        "<body>",
        '<body><a href="../approvals/index.html" style="position:fixed;top:16px;left:16px;z-index:30;padding:7px 14px;border-radius:999px;background:rgba(255,255,255,0.12);border:1px solid rgba(255,255,255,0.2);color:#F5F1E9;font-size:13px;font-weight:600;text-decoration:none;backdrop-filter:blur(10px);">← 返回过审快报</a>'
      );
    await fs.writeFile(path.join(STANDALONE_APP_DIR, `share/${show._id}.html`), shareHtml, "utf8");
  }

  const standaloneCatalog = enrichedShows.map(show => {
    const folder = `${show.date}-${show._id}`;
    const pack = packById.get(show._id);
    const setlistPages = Math.ceil((show.setlist?.length || 0) / 15);
    if (!pack) {
      return {
        ...show,
        sharePageHref: `../share/${show._id}.html`,
        guideHref: `../playlist-guide/index.html`,
        pageCount: 1 + setlistPages,
        posterAssets: null,
      };
    }
    const xhsCount = pack.xhsImageCount || 1;
    const xhsPosterUrls = [`../posters/${folder}/xhs/${show._id}-p1-cover.png`];
    for (let i = 1; i < xhsCount; i++) {
      xhsPosterUrls.push(`../posters/${folder}/xhs/${show._id}-p${i + 1}-setlist-${i}.png`);
    }
    return {
      ...show,
      sharePageHref: `../share/${show._id}.html`,
      guideHref: `../playlist-guide/index.html`,
      pageCount: xhsCount,
      posterAssets: {
        xhs: xhsPosterUrls,
        wechatQr: `../posters/${folder}/wechat/${show._id}-p1-cover.png`,
      },
    };
  });

  await fs.copyFile(path.join(PUBLIC_APPROVALS_DIR, "index.html"), path.join(STANDALONE_APP_DIR, "approvals/index.html"));
  await fs.writeFile(
    path.join(STANDALONE_APP_DIR, "approvals/catalog.js"),
    `window.__BS_APPROVALS_CATALOG__ = ${JSON.stringify(standaloneCatalog, null, 2)};\n`,
    "utf8"
  );
  await fs.writeFile(
    path.join(STANDALONE_APP_DIR, "index.html"),
    '<!doctype html><meta charset="utf-8"><meta http-equiv="refresh" content="0;url=./approvals/index.html"><title>开场前 · 演出过审快报</title>',
    "utf8"
  );
}

const regionSet = new Set(enrichedShows.map(s => s.region));
const citySet = new Set(enrichedShows.map(s => s.city));
console.log(
  `Built ${enrichedShows.length} pure *.gov.cn approved shows across ${regionSet.size} regions & ${citySet.size} cities (${seoSummary.showPageCount} show SEO pages, ${seoSummary.cityPageCount} city SEO pages, ${seoSummary.sitemapUrls} sitemap URLs).`
);

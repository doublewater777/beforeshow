import { execFile } from "node:child_process";
import fs from "node:fs/promises";
import path from "node:path";
import { promisify } from "node:util";
import vm from "node:vm";

const execFileAsync = promisify(execFile);
import {
  fetchShowStartDetail,
  parseShowStartDetail,
} from "../../apps/cloudbase-functions/src/functions/parseShowLink/showstartParser.js";

export const HOT_CITIES = [
  { name: "上海", code: "21" },
  { name: "北京", code: "10" },
  { name: "广州", code: "20" },
  { name: "深圳", code: "755" },
  { name: "成都", code: "28" },
  { name: "杭州", code: "571" },
  { name: "南京", code: "25" },
  { name: "武汉", code: "27" },
  { name: "重庆", code: "23" },
  { name: "西安", code: "29" },
];

// Live music genres on ShowStart: 独立(26), 摇滚(2), 流行(3), 民谣(1), HipHop(6), 电子(4)
export const MUSIC_STYLE_CODES = [26, 2, 3, 1, 6, 4];

const NON_MUSIC_NOISE_RE =
  /话剧|歌剧|脱口秀|魔术|戏剧|音乐剧|相声|儿童|亲子|展览|漫展|嘉年华|烛光|致敬|粉丝.*派对|音乐派对|生日sp|生日会|酒水畅饮|喜剧|舞台剧|舞蹈剧场|曲艺|秦腔|京剧|昆剧|市民音乐会|钢琴独奏|大提琴|小提琴|交响|管弦|芭蕾|沉浸式|游乐|探险馆|减压馆|偶像日|地下偶像|拼盘派对|专场派对|DJ派对|蹦迪|酒局|随机舞蹈|K-?POP派对/i;

const GENERIC_ARTIST_RE = /^(嘉宾|神秘嘉宾|特邀嘉宾|dj|mc|host|live|band|乐队|演出|群星)$/i;

const WEB_HEADERS = {
  "user-agent":
    "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36",
  "accept-language": "zh-CN,zh;q=0.9,en;q=0.8",
};

function sleep(ms) {
  return new Promise(resolve => setTimeout(resolve, ms));
}

export function shanghaiTodayISO(offsetDays = 0) {
  return new Intl.DateTimeFormat("en-CA", {
    timeZone: "Asia/Shanghai",
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
  }).format(new Date(Date.now() + offsetDays * 86_400_000));
}

export function normalizeText(value) {
  return String(value || "")
    .toLowerCase()
    .replace(/[\s·•・\-—–_（）()【】\[\]「」『』《》'"’“”.,!?/\\&+]/g, "");
}

export function isNonMusicNoise(title) {
  return NON_MUSIC_NOISE_RE.test(String(title || ""));
}

export function parseShowStartDateTime(showTime) {
  const m = String(showTime || "").match(/(\d{4})[./-](\d{1,2})[./-](\d{1,2})(?:\s+(\d{1,2}):(\d{2}))?/);
  if (!m) return null;
  const [, y, mo, d, h = "20", mi = "00"] = m;
  const date = `${y}-${mo.padStart(2, "0")}-${d.padStart(2, "0")}`;
  const time = `${h.padStart(2, "0")}:${mi}`;
  const iso = `${date}T${time}:00+08:00`;
  const ms = Date.parse(iso);
  return Number.isFinite(ms) ? { date, time, iso, ms } : null;
}

export async function fetchShowStartCityStylePage({ cityCode, showStyle, pageNo = 1, pageSize = 20 }) {
  const url = `https://www.showstart.com/event/list?pageNo=${pageNo}&pageSize=${pageSize}&cityCode=${cityCode}&showStyle=${showStyle}`;
  const res = await fetch(url, { headers: WEB_HEADERS });
  if (!res.ok) {
    throw new Error(`ShowStart list HTTP ${res.status} for city=${cityCode} style=${showStyle}`);
  }
  const html = await res.text();
  const match = html.match(/window\.__NUXT__=([\s\S]*?)<\/script>/);
  if (!match) {
    throw new Error(`ShowStart list missing __NUXT__ payload for city=${cityCode}`);
  }
  const ctx = { window: {} };
  vm.runInNewContext(`window.__NUXT__=${match[1]}`, ctx, { timeout: 2000 });
  const data = ctx.window?.__NUXT__?.data?.[0];
  return Array.isArray(data?.listData) ? data.listData : [];
}

/**
 * Fetches upcoming live music shows for a city in ShowStart list order (earliest upcoming first),
 * deduplicated by activityId across music styles and filtered for real live music shows.
 */
export async function fetchShowStartCityShows({
  cityCode,
  cityName,
  pageNo = 1,
  styles = MUSIC_STYLE_CODES,
  minStartOffsetHours = 12,
}) {
  const seenIds = new Set();
  const merged = [];
  const minMs = Date.now() + minStartOffsetHours * 3_600_000;

  for (const showStyle of styles) {
    try {
      const rows = await fetchShowStartCityStylePage({ cityCode, showStyle, pageNo, pageSize: 20 });
      for (const row of rows) {
        const id = String(row?.id || "").trim();
        if (!id || seenIds.has(id)) continue;
        seenIds.add(id);

        const title = String(row?.title || "").trim();
        if (!title || isNonMusicNoise(title)) continue;

        const dt = parseShowStartDateTime(row?.showTime);
        if (!dt || dt.ms < minMs) continue;

        const performersRaw = String(row?.performers || "").trim();
        if (!performersRaw) continue;

        merged.push({
          activityId: id,
          title,
          poster: String(row?.poster || "").trim(),
          performers: performersRaw,
          price: String(row?.price || "").trim(),
          showTime: String(row?.showTime || "").trim(),
          siteName: String(row?.siteName || "").trim(),
          cityName: String(row?.cityName || cityName || "").replace(/市$/, ""),
          cityCode: String(cityCode),
          soldOut: Boolean(row?.soldOut),
          startMs: dt.ms,
          date: dt.date,
          startTime: dt.time,
          startTimeISO: dt.iso,
          sourceURL: `https://wap.showstart.com/pages/activity/detail/detail?activityId=${id}`,
        });
      }
    } catch {
      // Keep scanning other styles if one genre page transiently fails.
    }
    await sleep(120);
  }

  // Follow ShowStart list chronology top-to-bottom within the city.
  merged.sort((a, b) => a.startMs - b.startMs || Number(a.activityId) - Number(b.activityId));
  return merged;
}

export async function fetchEnrichedShowStartEvent(candidate) {
  const raw = await fetchShowStartDetail({ activityId: String(candidate.activityId) });
  const parsed = parseShowStartDetail(raw);
  const artistNames = (parsed.artist || candidate.performers || "")
    .split(/[,，/、]/)
    .map(s => s.trim())
    .filter(s => s.length > 0 && !GENERIC_ARTIST_RE.test(s));

  const date = parsed.date || candidate.date;
  const startTime = parsed.startTime || candidate.startTime || "20:00";
  const startTimeISO = `${date}T${startTime}:00+08:00`;

  return {
    activityId: String(candidate.activityId),
    title: parsed.name || candidate.title,
    city: (parsed.city || candidate.cityName || "").replace(/市$/, ""),
    cityCode: String(candidate.cityCode || ""),
    date,
    startTime,
    startTimeISO,
    venueName: parsed.venueName || candidate.siteName || "",
    venueAddress: parsed.venueAddr || "",
    priceRange: parsed.priceRange || candidate.price || "",
    coverImageURL: parsed.coverImageURL || candidate.poster || "",
    artists: artistNames.map((name, idx) => ({
      name,
      avatarURL: parsed.artistAvatarURLs?.[idx] || null,
    })),
    sourceURL: `https://wap.showstart.com/pages/activity/detail/detail?activityId=${candidate.activityId}`,
    soldOut: Boolean(candidate.soldOut),
    hotScore: Number(raw?.hotScore ?? 0) || 0,
    startMs: candidate.startMs ?? (Date.parse(startTimeISO) || 0),
  };
}

function splitArtistSearchCandidates(rawName) {
  const trimmed = String(rawName || "").trim();
  const candidates = [trimmed];
  // e.g. "花墙FancyWall" -> ["花墙FancyWall", "花墙", "FancyWall"]
  // e.g. "Kawa乐队" -> ["Kawa乐队", "Kawa"]
  const withoutBandSuffix = trimmed.replace(/(乐队|乐团|组合|男团|女团|四重奏|三重奏|五重奏)$/, "").trim();
  if (withoutBandSuffix && withoutBandSuffix.length >= 2 && withoutBandSuffix !== trimmed) {
    candidates.push(withoutBandSuffix);
  }
  const cjkPart = trimmed.match(/[\u4e00-\u9fff]{2,}/g)?.join("") || "";
  const latinPart = trimmed.match(/[A-Za-z][A-Za-z0-9\s.'-]{2,}/g)?.join(" ").trim() || "";
  if (cjkPart && cjkPart !== trimmed) candidates.push(cjkPart);
  if (latinPart && latinPart !== trimmed) candidates.push(latinPart);
  return [...new Set(candidates)];
}

export function isMatchingITunesArtist(queryName, result) {
  const artistName = String(result?.artistName || "");
  let linkSlug = "";
  try {
    const u = new URL(result?.artistLinkUrl || "");
    const parts = u.pathname.split("/").filter(Boolean);
    const artistIdx = parts.indexOf("artist");
    if (artistIdx !== -1 && parts[artistIdx + 1]) {
      linkSlug = decodeURIComponent(parts[artistIdx + 1]);
    }
  } catch {
    // ignore invalid URL
  }

  const normArtist = normalizeText(artistName);
  const normSlug = normalizeText(linkSlug);

  for (const candidate of splitArtistSearchCandidates(queryName)) {
    const normQ = normalizeText(candidate);
    if (!normQ) continue;
    if (normArtist === normQ || normSlug === normQ) return true;
    if (normQ.length >= 2 && (normArtist.includes(normQ) || normSlug.includes(normQ))) return true;
    if (normArtist.length >= 2 && normQ.includes(normArtist)) return true;
    if (normSlug.length >= 2 && normQ.includes(normSlug)) return true;
  }
  return false;
}

function upgradeITunesArtwork(url) {
  if (!url) return null;
  return String(url).replace(/\/\d+x\d+bb\.(jpg|png|webp)$/i, "/600x600bb.jpg");
}

async function fetchJsonSafe(url) {
  const res = await fetch(url, { headers: { "user-agent": WEB_HEADERS["user-agent"] } });
  if (!res.ok) return null;
  try {
    return await res.json();
  } catch {
    return null;
  }
}

export async function lookupArtistITunesCatalog(artistName) {
  const searchTerms = splitArtistSearchCandidates(artistName);
  const countries = ["cn", "hk", "us"];

  for (const country of countries) {
    for (const term of searchTerms) {
      const searchUrl = `https://itunes.apple.com/search?term=${encodeURIComponent(term)}&media=music&entity=musicArtist&country=${country}&limit=6`;
      const data = await fetchJsonSafe(searchUrl);
      const matched = (data?.results || []).find(
        r => r?.wrapperType === "artist" && r?.artistId && isMatchingITunesArtist(artistName, r)
      );
      if (!matched) continue;

      const artistId = String(matched.artistId);
      const [albumData, songData] = await Promise.all([
        fetchJsonSafe(`https://itunes.apple.com/lookup?id=${artistId}&entity=album&country=${country}&limit=25`),
        fetchJsonSafe(`https://itunes.apple.com/lookup?id=${artistId}&entity=song&country=${country}&limit=20`),
      ]);

      const rawSongs = (songData?.results || []).filter(r => r?.wrapperType === "track" && r?.kind === "song");
      const fallbackTrackTitles = [...new Set(rawSongs.map(s => String(s.trackName || "").trim()).filter(Boolean))];
      const tracksByCollection = new Map();
      for (const song of rawSongs) {
        const cid = String(song.collectionId || "");
        if (!cid) continue;
        const list = tracksByCollection.get(cid) || [];
        if (song.trackName) list.push(String(song.trackName));
        tracksByCollection.set(cid, list);
      }

      const seenAlbumKeys = new Set();
      const albums = [];
      for (const item of albumData?.results || []) {
        if (item?.wrapperType !== "collection" || !item?.collectionId) continue;
        const artworkURL = upgradeITunesArtwork(item.artworkUrl100 || item.artworkUrl60);
        if (!artworkURL) continue;
        const title = String(item.collectionName || "").trim();
        const dedupeKey = normalizeText(title.replace(/\s*-\s*(single|ep)$/i, ""));
        if (!title || seenAlbumKeys.has(dedupeKey)) continue;
        seenAlbumKeys.add(dedupeKey);

        const collectionTracks = tracksByCollection.get(String(item.collectionId)) || [];
        albums.push({
          id: String(item.collectionId),
          title,
          artistID: artistId,
          artistName: String(item.artistName || matched.artistName || artistName),
          artworkURL,
          releaseDateISO: item.releaseDate || null,
          trackCount: Number(item.trackCount) || 8,
          trackTitles: collectionTracks.length > 0 ? collectionTracks : fallbackTrackTitles.slice(0, 6),
        });
      }

      // Sort full albums & newer releases first so 冲天抛洒 leads with iconic records.
      albums.sort((a, b) => {
        const aFull = a.trackCount >= 4 ? 1 : 0;
        const bFull = b.trackCount >= 4 ? 1 : 0;
        if (bFull !== aFull) return bFull - aFull;
        return String(b.releaseDateISO || "").localeCompare(String(a.releaseDateISO || ""));
      });

      const previewSongs = rawSongs
        .filter(s => typeof s.previewUrl === "string" && s.previewUrl.startsWith("http"))
        .map(s => ({
          trackId: String(s.trackId || ""),
          title: String(s.trackName || ""),
          artistName: String(s.artistName || matched.artistName || artistName),
          albumTitle: String(s.collectionName || ""),
          previewUrl: s.previewUrl,
          artworkURL: upgradeITunesArtwork(s.artworkUrl100),
        }));

      if (albums.length > 0) {
        return {
          queryName: artistName,
          artistID: artistId,
          appleMusicName: String(matched.artistName || artistName),
          country,
          albums,
          previewSongs,
        };
      }
    }
  }
  return null;
}

/**
 * Resolves Apple Music / iTunes discography + preview audio for a ShowStart show's artists.
 * Returns null if fewer than `minAlbums` distinct album covers or no preview audio is available.
 */
export async function resolveShowITunesAssets(show, { minAlbums = 4, maxAlbums = 16 } = {}) {
  const matchedArtists = [];
  const allAlbums = [];
  const seenAlbumIDs = new Set();
  const previewSongs = [];

  for (const artist of show.artists.slice(0, 4)) {
    const catalog = await lookupArtistITunesCatalog(artist.name);
    if (!catalog) continue;
    matchedArtists.push({
      name: artist.name,
      appleMusicArtistID: catalog.artistID,
      avatarURL: artist.avatarURL || catalog.albums[0]?.artworkURL || null,
      appleMusicName: catalog.appleMusicName,
    });
    for (const album of catalog.albums) {
      if (seenAlbumIDs.has(album.id)) continue;
      seenAlbumIDs.add(album.id);
      allAlbums.push(album);
    }
    previewSongs.push(...catalog.previewSongs);
    if (allAlbums.length >= maxAlbums && previewSongs.length > 0) break;
  }

  if (allAlbums.length < minAlbums || previewSongs.length === 0) {
    return null;
  }

  return {
    artists: matchedArtists,
    albums: allAlbums.slice(0, maxAlbums),
    previewSong: previewSongs[0],
  };
}

export async function optimizeImageForSimulator(srcPath, { maxDimension = 640 } = {}) {
  if (!srcPath) return null;
  const outPath = srcPath.replace(/\.(png|webp|jpeg|jpg)$/i, ".opt.jpg");
  try {
    await execFileAsync("sips", [
      "-s",
      "format",
      "jpeg",
      "-s",
      "formatOptions",
      "88",
      "-Z",
      String(maxDimension),
      srcPath,
      "--out",
      outPath,
    ]);
    await fs.rm(srcPath, { force: true });
    return outPath;
  } catch {
    return srcPath;
  }
}

export async function downloadAssetToFile(url, destPath, { maxImageDimension = null } = {}) {
  if (!url) return null;
  await fs.mkdir(path.dirname(destPath), { recursive: true });
  const res = await fetch(url, { headers: { "user-agent": WEB_HEADERS["user-agent"] } });
  if (!res.ok) return null;
  const buf = Buffer.from(await res.arrayBuffer());
  if (buf.length < 512) return null;
  await fs.writeFile(destPath, buf);
  if (maxImageDimension) {
    return optimizeImageForSimulator(destPath, { maxDimension: maxImageDimension });
  }
  return destPath;
}

const FOOTPRINT_PAST_DATES = [
  "2026-11-22T20:00:00+08:00",
  "2026-11-08T19:30:00+08:00",
  "2026-10-25T20:00:00+08:00",
  "2026-10-11T19:30:00+08:00",
  "2026-09-20T20:00:00+08:00",
  "2026-08-29T19:30:00+08:00",
  "2026-07-18T20:00:00+08:00",
  "2026-06-14T19:30:00+08:00",
  "2026-05-03T19:00:00+08:00",
  "2026-03-21T20:00:00+08:00",
  "2025-12-14T20:00:00+08:00",
  "2025-11-09T19:30:00+08:00",
  "2025-09-27T20:00:00+08:00",
  "2025-08-16T19:30:00+08:00",
  "2025-06-22T20:00:00+08:00",
  "2025-05-02T19:00:00+08:00",
  "2025-03-15T20:00:00+08:00",
  "2025-01-18T19:30:00+08:00",
];

/**
 * Maintains a cached pool of real concert posters from ShowStart across multiple Chinese cities
 * so 「足迹 -> 全部现场」 always renders a rich, authentic multi-year poster wall.
 */
export async function loadOrBuildFootprintsPool({
  stateRoot,
  excludeActivityId = null,
  excludeArtistNames = [],
  count = 15,
}) {
  const cacheDir = path.join(stateRoot, "footprints-cache");
  const manifestPath = path.join(cacheDir, "pool.json");
  await fs.mkdir(cacheDir, { recursive: true });

  let pool = [];
  try {
    const parsed = JSON.parse(await fs.readFile(manifestPath, "utf8"));
    if (Array.isArray(parsed)) {
      const valid = [];
      for (const item of parsed) {
        if (item.localCoverPath) {
          try {
            const stat = await fs.stat(item.localCoverPath);
            if (stat.size > 1000) {
              // Auto-downscale legacy multi-MB PNGs to crisp Retina-sized JPEGs so simulator scrolling stays 60fps.
              if (stat.size > 250_000 || !item.localCoverPath.endsWith(".opt.jpg")) {
                item.localCoverPath = await optimizeImageForSimulator(item.localCoverPath, { maxDimension: 640 });
              }
              valid.push(item);
            }
          } catch {
            // missing file, drop
          }
        }
      }
      pool = valid;
      if (pool.length > 0) {
        await fs.writeFile(manifestPath, JSON.stringify(pool, null, 2) + "\n", "utf8");
      }
    }
  } catch {
    pool = [];
  }

  const distinctCities = new Set(pool.map(p => p.city));
  if (pool.length < count + 3 || distinctCities.size < 4) {
    const existingIds = new Set(pool.map(p => String(p.activityId)));
    const seedCities = HOT_CITIES.slice(0, 6);
    const perCityBuckets = [];
    for (const city of seedCities) {
      const bucket = [];
      try {
        const rows = await fetchShowStartCityStylePage({ cityCode: city.code, showStyle: 26, pageNo: 1, pageSize: 10 });
        const rockRows = await fetchShowStartCityStylePage({ cityCode: city.code, showStyle: 2, pageNo: 1, pageSize: 8 });
        for (const row of [...rows, ...rockRows]) {
          if (bucket.length >= 4) break;
          const id = String(row?.id || "").trim();
          const title = String(row?.title || "").trim();
          const poster = String(row?.poster || "").trim();
          if (!id || existingIds.has(id) || !title || !poster || isNonMusicNoise(title)) continue;
          const ext = poster.toLowerCase().includes(".png") ? "png" : "jpg";
          const localCoverPath = path.join(cacheDir, `fp-${id}.${ext}`);
          const saved = await downloadAssetToFile(poster, localCoverPath, { maxImageDimension: 640 });
          if (!saved) continue;
          existingIds.add(id);
          const artistNames = String(row?.performers || "")
            .split(/[,，/、]/)
            .map(s => s.trim())
            .filter(Boolean)
            .slice(0, 3);
          bucket.push({
            activityId: id,
            name: title,
            city: String(row?.cityName || city.name).replace(/市$/, ""),
            venueName: String(row?.siteName || "").trim() || `${city.name} Livehouse`,
            artistNames: artistNames.length > 0 ? artistNames : [title.slice(0, 10)],
            localCoverPath: saved,
          });
        }
      } catch {
        // continue to next city
      }
      if (bucket.length > 0) perCityBuckets.push(bucket);
    }
    // Interleave cities round-robin so 「全部现场」 displays diverse cities across rows.
    const interleaved = [];
    for (let round = 0; round < 4; round += 1) {
      for (const bucket of perCityBuckets) {
        if (bucket[round]) interleaved.push(bucket[round]);
      }
    }
    pool = [...interleaved, ...pool.filter(item => !interleaved.some(x => x.activityId === item.activityId))];
    await fs.writeFile(manifestPath, JSON.stringify(pool, null, 2) + "\n", "utf8");
  }

  const excludedNorms = new Set(excludeArtistNames.map(normalizeText).filter(Boolean));
  const filtered = pool.filter(item => {
    if (excludeActivityId && String(item.activityId) === String(excludeActivityId)) return false;
    if (item.artistNames.some(a => excludedNorms.has(normalizeText(a)))) return false;
    return true;
  });

  return filtered.slice(0, count).map((item, idx) => ({
    name: item.name,
    city: item.city,
    venueName: item.venueName,
    dateISO: FOOTPRINT_PAST_DATES[idx % FOOTPRINT_PAST_DATES.length],
    coverImageURL: `file://${item.localCoverPath}`,
    artistNames: item.artistNames,
    rating: idx % 3 === 0 ? 5 : 4,
  }));
}

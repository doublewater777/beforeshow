import fs from "node:fs/promises";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { GOV_APPROVED_SHOWS } from "../data/gov-approved-shows.mjs";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const CACHE_PATH = path.resolve(__dirname, "../data/artist-artwork-cache.json");

function normalizeKey(raw) {
  return String(raw || "")
    .normalize("NFKC")
    .toLowerCase()
    .replace(/[\s·•・\-—–_'"`()（）《》「」【】\[\],.!！?？:：/\\&+]+/g, "");
}

function cleanQueryVariants(raw) {
  const trimmed = String(raw || "").trim();
  const variants = [];
  const withoutParens = trimmed.replace(/\s*[（(][^()（）]*[)）]\s*/g, " ").replace(/\s+/g, " ").trim();
  if (withoutParens) variants.push(withoutParens);
  const parenMatch = trimmed.match(/[（(]([^()（）]+)[)）]/);
  if (parenMatch && parenMatch[1]) {
    const inner = parenMatch[1].trim();
    if (inner && !variants.includes(inner)) variants.push(inner);
  }
  if (trimmed && !variants.includes(trimmed)) variants.push(trimmed);
  return variants.filter(v => v.length >= 2);
}

function isUsableArtistPhoto(url) {
  if (typeof url !== "string" || !/^https:\/\/is\d+-ssl\.mzstatic\.com\/image\/thumb\//i.test(url)) {
    return false;
  }
  // Reject Apple Music default generic card images
  if (/apple-music|music-og|default/i.test(url)) return false;
  return true;
}

function upgradeArtworkUrl(url) {
  return url.replace(/\/\d+x\d+[^/.]*\.(jpg|jpeg|png|webp)(\?.*)?$/i, "/800x800cc.jpg");
}

function namesMatch(queryName, candidateName) {
  const q = normalizeKey(queryName);
  const c = normalizeKey(candidateName);
  if (!q || !c) return false;
  if (q === c) return true;
  // Allow containment when one includes both Chinese and English names (e.g., "Joanna 王若琳" vs "王若琳")
  if (q.length >= 2 && c.length >= 2 && (q.includes(c) || c.includes(q))) return true;
  return false;
}

async function fetchWithTimeout(url, options = {}, timeoutMs = 8000) {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), timeoutMs);
  try {
    return await fetch(url, { ...options, signal: controller.signal });
  } finally {
    clearTimeout(timer);
  }
}

const sleep = ms => new Promise(resolve => setTimeout(resolve, ms));

async function fetchItunesJson(searchUrl) {
  const res = await fetchWithTimeout(searchUrl, { headers: { Accept: "application/json" } }, 4500);
  if (!res.ok) return null;
  return res.json();
}

async function lookupAppleMusicArtist(rawName) {
  const variants = cleanQueryVariants(rawName);
  if (variants.length === 0) return null;
  const query = variants[0];
  if (/群星|多位|知名|乐团联合|交响乐团|管弦乐团|合唱团|民族乐团|爱乐乐团|儿童|话剧/.test(query)) {
    return null;
  }

  const country = /[\u4e00-\u9fff]/.test(query) ? "cn" : "us";
  try {
    const searchUrl = `https://itunes.apple.com/search?term=${encodeURIComponent(query)}&entity=musicArtist&country=${country}&limit=5`;
    const json = await fetchItunesJson(searchUrl);
    if (!json) return null;
    const results = Array.isArray(json.results) ? json.results : [];
    const matched = results.find(r => namesMatch(query, r.artistName))
      || (results.length === 1 ? results[0] : null);
    if (!matched || !matched.artistLinkUrl) return null;

    const pageRes = await fetchWithTimeout(matched.artistLinkUrl, {
      headers: {
        "User-Agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15",
        "Accept-Language": "zh-CN,zh;q=0.9,en;q=0.8",
      },
    }, 5000);
    if (!pageRes.ok) return null;
    const html = await pageRes.text();
    const ogMatch = html.match(/<meta\s+property="og:image"\s+content="([^"]+)"/i)
      || html.match(/<meta\s+content="([^"]+)"\s+property="og:image"/i);
    if (ogMatch && isUsableArtistPhoto(ogMatch[1])) {
      return {
        artistId: String(matched.artistId),
        artistName: matched.artistName,
        photoURL: upgradeArtworkUrl(ogMatch[1]),
        source: `apple-music-${country}`,
      };
    }
  } catch {
    return null;
  }
  return null;
}

export async function loadArtistArtworkCache() {
  try {
    const raw = await fs.readFile(CACHE_PATH, "utf8");
    return JSON.parse(raw);
  } catch {
    return {};
  }
}

export async function syncArtistArtworkCache({ force = false, retryNull = false, concurrency = 4 } = {}) {
  const cache = force ? {} : await loadArtistArtworkCache();
  const names = [];
  const seen = new Set();
  for (const show of GOV_APPROVED_SHOWS) {
    const primary = show.artists?.[0]?.name?.trim();
    if (primary && !seen.has(primary)) {
      seen.add(primary);
      names.push(primary);
    }
  }

  const todo = names.filter(name => !(name in cache) || (retryNull && !cache[name]));
  let idx = 0;
  let hits = 0;

  async function worker() {
    while (idx < todo.length) {
      const current = todo[idx++];
      const found = await lookupAppleMusicArtist(current);
      cache[current] = found;
      if (found) hits++;
    }
  }

  await Promise.all(Array.from({ length: Math.min(concurrency, Math.max(1, todo.length)) }, worker));

  const sorted = Object.fromEntries(Object.keys(cache).sort().map(k => [k, cache[k]]));
  await fs.writeFile(CACHE_PATH, JSON.stringify(sorted, null, 2) + "\n", "utf8");
  const totalWithPhoto = Object.values(sorted).filter(v => v && v.photoURL).length;
  console.log(`Artist artwork cache updated: ${totalWithPhoto}/${names.length} headliner artists have Apple Music portraits (newly fetched: ${hits}/${todo.length}).`);
  return sorted;
}

const isMain = process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url);
if (isMain) {
  await syncArtistArtworkCache({
    force: process.argv.includes("--force"),
    retryNull: process.argv.includes("--retry-null"),
  });
}

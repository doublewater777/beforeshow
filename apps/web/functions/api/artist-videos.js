// YouTube live videos for an artist, for the app's 看 page outside mainland China.
// Search costs 100 of the key's 10,000 daily quota units, so every answer is cached for a day.
const CACHE_SECONDS = 86400;
const LIMIT = 10;
const API = "https://www.googleapis.com/youtube/v3";

function json(body, status = 200, maxAge = 0) {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      "Content-Type": "application/json; charset=utf-8",
      "Cache-Control": maxAge ? `public, max-age=${maxAge}` : "no-store",
    },
  });
}

function decodeEntities(text) {
  return String(text ?? "")
    .replace(/&quot;/g, '"')
    .replace(/&#39;/g, "'")
    .replace(/&lt;/g, "<")
    .replace(/&gt;/g, ">")
    .replace(/&amp;/g, "&");
}

function normalized(text) {
  return String(text ?? "").normalize("NFKC").toLowerCase().replace(/\s+/g, " ").trim();
}

// PT1H2M3S → "1:02:03", PT4M5S → "4:05".
export function formatDuration(iso) {
  const match = /^PT(?:(\d+)H)?(?:(\d+)M)?(?:(\d+)S)?$/.exec(String(iso ?? ""));
  if (!match) return "";
  const [hours, minutes, seconds] = match.slice(1).map((value) => Number(value ?? 0));
  const pad = (value) => String(value).padStart(2, "0");
  return hours ? `${hours}:${pad(minutes)}:${pad(seconds)}` : `${minutes}:${pad(seconds)}`;
}

export async function searchArtistVideos(artist, { apiKey, fetch = globalThis.fetch }) {
  const search = new URL(`${API}/search`);
  search.search = new URLSearchParams({
    part: "snippet",
    type: "video",
    videoEmbeddable: "true",
    maxResults: "25",
    q: `${artist} live`,
    key: apiKey,
  }).toString();
  const searchResponse = await fetch(search.toString());
  if (!searchResponse.ok) throw new Error(`YouTube search failed: ${searchResponse.status}`);
  const wanted = normalized(artist);
  // Search drifts into unrelated hits; keep videos whose title or channel names the artist.
  const hits = ((await searchResponse.json()).items ?? [])
    .filter((item) => item?.id?.videoId)
    .filter((item) => normalized(decodeEntities(item.snippet?.title)).includes(wanted)
      || normalized(item.snippet?.channelTitle).includes(wanted))
    .slice(0, LIMIT);
  if (hits.length === 0) return [];

  const details = new URL(`${API}/videos`);
  details.search = new URLSearchParams({
    part: "contentDetails,statistics",
    id: hits.map((item) => item.id.videoId).join(","),
    key: apiKey,
  }).toString();
  const detailsResponse = await fetch(details.toString());
  const byID = new Map();
  if (detailsResponse.ok) {
    for (const item of (await detailsResponse.json()).items ?? []) byID.set(item.id, item);
  }

  return hits.map((item) => {
    const detail = byID.get(item.id.videoId);
    const thumbnails = item.snippet?.thumbnails ?? {};
    return {
      id: item.id.videoId,
      title: decodeEntities(item.snippet?.title),
      author: decodeEntities(item.snippet?.channelTitle),
      playCount: Number(detail?.statistics?.viewCount ?? 0),
      duration: formatDuration(detail?.contentDetails?.duration),
      coverURL: (thumbnails.high ?? thumbnails.medium ?? thumbnails.default)?.url ?? null,
    };
  });
}

export async function onRequestGet(context) {
  const url = new URL(context.request.url);
  const artist = (url.searchParams.get("q") ?? "").trim();
  if (!artist || artist.length > 100) return json({ ok: false, error: "invalid query" }, 400);
  if (!context.env.YOUTUBE_API_KEY) return json({ ok: false, error: "not configured" }, 503);

  const cache = globalThis.caches?.default;
  const cacheKey = new Request(`https://cache.beforeshow/artist-videos?q=${encodeURIComponent(normalized(artist))}`);
  const cached = await cache?.match(cacheKey);
  if (cached) return cached;

  try {
    const videos = await searchArtistVideos(artist, { apiKey: context.env.YOUTUBE_API_KEY });
    const response = json({ ok: true, videos }, 200, CACHE_SECONDS);
    context.waitUntil?.(cache?.put(cacheKey, response.clone()));
    return response;
  } catch {
    return json({ ok: false, error: "search failed" }, 502);
  }
}

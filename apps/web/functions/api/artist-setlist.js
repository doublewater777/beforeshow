// Tour setlist reference proxy for BeforeShow Listening & Setlist sheet.
// Queries Setlist.fm API v1.0 when SETLISTFM_API_KEY is configured and aggregates
// recurring songs across the artist's recent live shows; falls back to iTunes Search
// top tracks so the feature works smoothly worldwide even without a Setlist.fm key.
const CACHE_SECONDS = 86400;
const MAX_SONGS = 24;

function json(body, status = 200, maxAge = 0) {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      "Content-Type": "application/json; charset=utf-8",
      "Cache-Control": maxAge ? `public, max-age=${maxAge}` : "no-store",
    },
  });
}

function normalized(text) {
  return String(text ?? "").normalize("NFKC").toLowerCase().replace(/\s+/g, " ").trim();
}

export function aggregateSetlistFmShows(setlists, artistName, maxSongs = MAX_SONGS) {
  const wanted = normalized(artistName);
  const matching = (Array.isArray(setlists) ? setlists : []).filter((item) => {
    const name = normalized(item?.artist?.name);
    if (!name) return false;
    return name === wanted || name.includes(wanted) || wanted.includes(name);
  });

  const targetShows = (matching.length > 0 ? matching : (setlists ?? []))
    .filter((item) => extractSongsFromSetlist(item).length > 0)
    .slice(0, 5);

  if (targetShows.length === 0) {
    return { songs: [], tourName: null, showCount: 0 };
  }

  const counts = new Map();
  let tourName = null;

  for (const show of targetShows) {
    if (!tourName && show?.tour?.name) {
      tourName = String(show.tour.name).trim();
    }
    const seenInShow = new Set();
    const songs = extractSongsFromSetlist(show);
    songs.forEach((title, index) => {
      const key = normalized(title);
      if (!key || seenInShow.has(key)) return;
      seenInShow.add(key);
      const entry = counts.get(key) ?? {
        title,
        playCount: 0,
        orderSum: 0,
      };
      entry.playCount += 1;
      entry.orderSum += index;
      counts.set(key, entry);
    });
  }

  const ranked = [...counts.values()]
    .sort((a, b) => {
      if (b.playCount !== a.playCount) return b.playCount - a.playCount;
      return a.orderSum / a.playCount - b.orderSum / b.playCount;
    })
    .slice(0, maxSongs)
    .map((entry) => ({
      title: entry.title,
      playCount: entry.playCount,
    }));

  return {
    songs: ranked,
    tourName,
    showCount: targetShows.length,
  };
}

function extractSongsFromSetlist(setlist) {
  const sets = setlist?.sets?.set;
  if (!Array.isArray(sets)) return [];
  const songs = [];
  for (const set of sets) {
    for (const song of set?.song ?? []) {
      if (song?.tape) continue;
      const name = String(song?.name ?? "").trim();
      if (name) songs.push(name);
    }
  }
  return songs;
}

export async function fetchSetlistFmTour(artist, { apiKey, fetch = globalThis.fetch }) {
  const url = new URL("https://api.setlist.fm/rest/1.0/search/setlists");
  url.searchParams.set("artistName", artist);
  url.searchParams.set("p", "1");

  const response = await fetch(url.toString(), {
    headers: {
      Accept: "application/json",
      "x-api-key": apiKey,
      "User-Agent": "BeforeShow/1.1",
    },
  });
  if (!response.ok) {
    throw new Error(`Setlist.fm request failed: ${response.status}`);
  }
  const data = await response.json();
  const aggregated = aggregateSetlistFmShows(data?.setlist ?? [], artist);
  return {
    source: "setlistfm",
    artist,
    tourName: aggregated.tourName,
    sampleShowCount: aggregated.showCount,
    songs: aggregated.songs,
  };
}

export async function fetchItunesTopTracks(artist, { country = "US", fetch = globalThis.fetch }) {
  const url = new URL("https://itunes.apple.com/search");
  url.searchParams.set("term", artist);
  url.searchParams.set("entity", "song");
  url.searchParams.set("attribute", "artistTerm");
  url.searchParams.set("limit", "25");
  url.searchParams.set("country", country);

  const response = await fetch(url.toString(), {
    headers: {
      Accept: "application/json",
      "User-Agent": "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Mobile/15E148"
    },
  });
  if (!response.ok) {
    throw new Error(`iTunes search failed: ${response.status}`);
  }
  const data = await response.json();
  const wanted = normalized(artist);
  const exact = (data?.results ?? []).filter((item) => {
    const artistField = normalized(item?.artistName);
    return artistField && (artistField.includes(wanted) || wanted.includes(artistField));
  });
  const candidates = exact.length > 0 ? exact : (data?.results ?? []);
  const seen = new Set();
  const songs = [];

  for (const item of candidates) {
    const title = String(item?.trackName ?? "").trim();
    const key = normalized(title);
    if (!title || seen.has(key)) continue;
    seen.add(key);
    songs.push({
      title,
      playCount: 1,
      appleMusicSongID: item?.trackId ? String(item.trackId) : undefined,
    });
    if (songs.length >= 16) break;
  }

  return {
    source: "itunes_top",
    artist,
    tourName: null,
    sampleShowCount: 0,
    songs,
  };
}

export async function fetchDeezerTopTracks(artist, { fetch = globalThis.fetch }) {
  const url = new URL("https://api.deezer.com/search");
  url.searchParams.set("q", artist);
  url.searchParams.set("limit", "25");

  const response = await fetch(url.toString(), {
    headers: { Accept: "application/json", "User-Agent": "BeforeShow/1.1" },
  });
  if (!response.ok) {
    throw new Error(`Deezer search failed: ${response.status}`);
  }
  const data = await response.json();
  const wanted = normalized(artist);
  const seen = new Set();
  const songs = [];

  for (const item of data?.data ?? []) {
    const artistField = normalized(item?.artist?.name);
    if (artistField && !artistField.includes(wanted) && !wanted.includes(artistField)) {
      continue;
    }
    const title = String(item?.title_short ?? item?.title ?? "").trim();
    const key = normalized(title);
    if (!title || seen.has(key)) continue;
    seen.add(key);
    songs.push({ title, playCount: 1 });
    if (songs.length >= 16) break;
  }

  return {
    source: "deezer_top",
    artist,
    tourName: null,
    sampleShowCount: 0,
    songs,
  };
}

export async function handleArtistSetlistRequest(request, env = {}, { fetch = globalThis.fetch } = {}) {
  const url = new URL(request.url);
  const artist = (url.searchParams.get("artist") ?? url.searchParams.get("q") ?? "").trim();
  const country = (url.searchParams.get("country") ?? "US").trim().toUpperCase().slice(0, 2) || "US";
  if (!artist || artist.length > 100) {
    return json({ ok: false, error: "invalid artist" }, 400);
  }

  if (env?.SETLISTFM_API_KEY) {
    try {
      const result = await fetchSetlistFmTour(artist, {
        apiKey: env.SETLISTFM_API_KEY,
        fetch,
      });
      if (result.songs.length > 0) {
        return json({ ok: true, ...result }, 200, CACHE_SECONDS);
      }
    } catch {
      // Fall through to track catalog fallbacks.
    }
  }

  try {
    const fallback = await fetchItunesTopTracks(artist, { country, fetch });
    if (fallback.songs.length > 0) {
      return json({ ok: true, ...fallback }, 200, CACHE_SECONDS);
    }
  } catch {
    // Fall through to Deezer when Apple blocks edge egress.
  }

  try {
    const deezer = await fetchDeezerTopTracks(artist, { fetch });
    if (deezer.songs.length > 0) {
      return json({ ok: true, ...deezer }, 200, CACHE_SECONDS);
    }
    return json({ ok: true, source: "empty", artist, tourName: null, sampleShowCount: 0, songs: [] }, 200, 3600);
  } catch {
    return json({ ok: false, error: "setlist lookup failed" }, 502);
  }
}

export async function onRequestGet(context) {
  const url = new URL(context.request.url);
  const artist = (url.searchParams.get("artist") ?? url.searchParams.get("q") ?? "").trim();
  const country = (url.searchParams.get("country") ?? "US").trim().toUpperCase().slice(0, 2) || "US";
  const cache = globalThis.caches?.default;
  const cacheKey = new Request(
    `https://cache.beforeshow/artist-setlist?artist=${encodeURIComponent(normalized(artist))}&country=${encodeURIComponent(country)}`
  );
  const cached = await cache?.match(cacheKey);
  if (cached) return cached;

  const response = await handleArtistSetlistRequest(context.request, context.env);
  if (response.status === 200) {
    context.waitUntil?.(cache?.put(cacheKey, response.clone()));
  }
  return response;
}

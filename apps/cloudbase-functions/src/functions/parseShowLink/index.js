import { normalizeUrl, resolveRedirectUrl, UnsupportedPlatformError } from "./platformDetector.js";
import { fetchDamaiDetail, parseDamaiDetail, NotAShowError } from "./damaiParser.js";
import { fetchShowStartDetail, parseShowStartDetail } from "./showstartParser.js";
import { fetchMaoyanPerformance, parseMaoyanPerformance } from "./maoyanParser.js";
import { fetchAndParseTicketPage } from "./ticketPageParser.js";
import { fetchAndParseLiveNationPage } from "./liveNationParser.js";
import { fetchAndParsePiaoxingqiu } from "./piaoxingqiuParser.js";
import { fetchFenwandaoProjectInfo, parseFenwandaoProject } from "./fenwandaoParser.js";
import { fetchNetEaseMusicConcert, parseNetEaseMusicConcert } from "./neteaseMusicParser.js";
import { fetchTicketmasterEvent, parseTicketmasterEvent } from "./ticketmasterParser.js";

const PUBLIC_PAGE_PLATFORMS = new Set([
  "fenwandao",
  "ticketmaster",
  "dice",
  "axs"
]);

export { UnsupportedPlatformError, NotAShowError };

export async function parseShowLink(url, options = {}) {
  const resolvedUrl = await resolveRedirectUrl(url, { fetch: options.fetch });
  const normalized = normalizeUrl(resolvedUrl);

  if (normalized.platform === "damai") {
    const detail = await fetchDamaiDetail({
      itemId: normalized.itemId,
      fetch: options.fetch
    });
    return parseDamaiDetail(detail);
  }

  if (normalized.platform === "showstart") {
    const detail = await fetchShowStartDetail({
      activityId: normalized.activityId,
      fetch: options.fetch
    });
    return parseShowStartDetail(detail);
  }

  if (normalized.platform === "maoyan") {
    if (!normalized.eventId) {
      throw new UnsupportedPlatformError(url);
    }
    return apiThenPublicPage({
      api: async () => parseMaoyanPerformance(await fetchMaoyanPerformance({
        performanceId: normalized.eventId,
        fetch: options.fetch
      })),
      page: () => fetchAndParseTicketPage({
        url: `https://show.maoyan.com/detail/${encodeURIComponent(normalized.eventId)}`,
        source: normalized.platform,
        fetch: options.fetch
      })
    });
  }

  if (normalized.platform === "neteasemusic") {
    if (!normalized.eventId) {
      throw new UnsupportedPlatformError(url);
    }
    const detail = await fetchNetEaseMusicConcert({
      concertId: normalized.eventId,
      fetch: options.fetch
    });
    return parseNetEaseMusicConcert(detail);
  }

  if (normalized.platform === "livenation") {
    return fetchAndParseLiveNationPage({
      url: normalized.canonicalUrl,
      fetch: options.fetch
    });
  }

  if (normalized.platform === "ticketmaster") {
    const page = () => fetchAndParseTicketPage({
      url: normalized.canonicalUrl,
      source: normalized.platform,
      fetch: options.fetch
    });
    // Ticketmaster answers 403 to the public page from our mainland server; the Discovery API is not blocked.
    const apiKey = options.ticketmasterApiKey ?? process.env.TICKETMASTER_API_KEY;
    if (!normalized.eventId || !apiKey) return page();
    return apiThenPublicPage({
      api: async () => parseTicketmasterEvent(await fetchTicketmasterEvent({
        eventId: normalized.eventId,
        canonicalUrl: normalized.canonicalUrl,
        apiKey,
        fetch: options.fetch
      })),
      page
    });
  }

  if (normalized.platform === "piaoxingqiu" && normalized.eventId) {
    return apiThenPublicPage({
      api: () => fetchAndParsePiaoxingqiu({
        eventId: normalized.eventId,
        canonicalUrl: normalized.canonicalUrl,
        fetch: options.fetch
      }),
      page: () => fetchAndParseTicketPage({
        url: normalized.canonicalUrl,
        source: normalized.platform,
        fetch: options.fetch
      })
    });
  }

  if (normalized.platform === "fenwandao" && normalized.eventId) {
    return apiThenPublicPage({
      api: async () => parseFenwandaoProject(await fetchFenwandaoProjectInfo({
        projectId: normalized.eventId,
        fetch: options.fetch
      })),
      page: () => fetchAndParseTicketPage({
        url: normalized.canonicalUrl,
        source: normalized.platform,
        fetch: options.fetch
      })
    });
  }

  if (normalized.platform === "piaoxingqiu" || PUBLIC_PAGE_PLATFORMS.has(normalized.platform)) {
    return fetchAndParseTicketPage({
      url: normalized.canonicalUrl,
      source: normalized.platform,
      fetch: options.fetch
    });
  }

  throw new UnsupportedPlatformError(url);
}

async function apiThenPublicPage({ api, page }) {
  try {
    const draft = await api();
    if (!isUsableDraft(draft)) {
      throw new Error("Ticket API returned an unusable event draft");
    }
    return draft;
  } catch (apiError) {
    try {
      return await page();
    } catch (pageError) {
      const error = new Error(pageError?.message ?? "Public event page parsing failed");
      error.cause = apiError;
      error.pageCause = pageError;
      throw error;
    }
  }
}

function isUsableDraft(draft) {
  return Boolean(
    draft
      && typeof draft.name === "string"
      && draft.name.trim()
      && typeof draft.date === "string"
      && draft.date.trim()
  );
}

import { normalizeUrl, resolveRedirectUrl, UnsupportedPlatformError } from "./platformDetector.js";
import { fetchAndParseTicketPage } from "./ticketPageParser.js";
import { fetchAndParseLiveNationPage } from "./liveNationParser.js";
import { fetchTicketmasterEvent, parseTicketmasterEvent } from "./ticketmasterParser.js";

export const OVERSEAS_PLATFORMS = new Set([
  "ticketmaster",
  "dice",
  "axs",
  "livenation",
  "eventbrite",
  "bandsintown",
  "kktix",
  "tixcraft",
  "cityline",
  "eplus",
  "pia",
  "ltike",
  "sistic"
]);

export { UnsupportedPlatformError };

/**
 * Web-standard / Workers-safe parser for overseas ticket platforms
 * (zero Node built-in imports, shared by CloudBase and Cloudflare Pages).
 */
export async function parseOverseasShowLink(url, options = {}) {
  const resolvedUrl = await resolveRedirectUrl(url, { fetch: options.fetch });
  const normalized = normalizeUrl(resolvedUrl);

  if (!OVERSEAS_PLATFORMS.has(normalized.platform)) {
    throw new UnsupportedPlatformError(url);
  }

  return parseNormalizedOverseasShow(normalized, options);
}

export async function parseNormalizedOverseasShow(normalized, options = {}) {
  const apiKey = options.ticketmasterApiKey
    ?? (typeof process !== "undefined" ? process.env?.TICKETMASTER_API_KEY : undefined);

  if (normalized.platform === "livenation") {
    const page = () => fetchAndParseLiveNationPage({
      url: normalized.canonicalUrl,
      fetch: options.fetch
    });
    if (!normalized.eventId || !apiKey) return page();
    return apiThenPublicPage({
      api: async () => {
        const draft = parseTicketmasterEvent(await fetchTicketmasterEvent({
          eventId: normalized.eventId,
          canonicalUrl: normalized.canonicalUrl,
          apiKey,
          fetch: options.fetch
        }));
        return { ...draft, source: "livenation" };
      },
      page
    });
  }

  if (normalized.platform === "ticketmaster") {
    const page = () => fetchAndParseTicketPage({
      url: normalized.canonicalUrl,
      source: normalized.platform,
      fetch: options.fetch
    });
    // Ticketmaster answers 403 to the public page from datacenter IPs; the Discovery API is not blocked.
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

  return fetchAndParseTicketPage({
    url: normalized.canonicalUrl,
    source: normalized.platform,
    fetch: options.fetch
  });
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

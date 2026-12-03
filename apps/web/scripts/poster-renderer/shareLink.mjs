const SITE = "https://beforeshow.doublewaterapps.com";

export function encodeApprovedShowShareUrl(show, { site = SITE } = {}) {
  if (!show || typeof show.name !== "string" || !show.name.trim()) {
    throw new Error("ApprovedShow requires a non-empty name");
  }
  if (!Number.isSafeInteger(show.startDayUnix) || !Number.isSafeInteger(show.startTimeUnix)) {
    throw new Error("ApprovedShow requires integer startDayUnix and startTimeUnix");
  }

  const artists = Array.isArray(show.artists)
    ? show.artists
        .map(item => (typeof item === "string" ? item : item?.name))
        .filter(name => typeof name === "string" && name.trim() !== "")
        .map(name => name.trim().slice(0, 60))
        .slice(0, 5)
    : [];

  const payload = {
    v: 1,
    n: show.name.trim().slice(0, 200),
    d: show.startDayUnix,
    t: show.startTimeUnix,
  };

  if (Number.isSafeInteger(show.endDayUnix)) payload.e = show.endDayUnix;
  if (Number.isSafeInteger(show.endTimeUnix)) payload.f = show.endTimeUnix;
  if (typeof show.timeZoneIdentifier === "string" && show.timeZoneIdentifier.trim()) {
    payload.z = show.timeZoneIdentifier.trim().slice(0, 64);
  }
  if (Number.isInteger(show.timeZoneSecondsFromGMT) && Math.abs(show.timeZoneSecondsFromGMT) <= 64800) {
    payload.s = show.timeZoneSecondsFromGMT;
  }
  if (typeof show.city === "string" && show.city.trim()) {
    payload.c = show.city.trim().slice(0, 200);
  }
  if (typeof show.venueName === "string" && show.venueName.trim()) {
    payload.l = show.venueName.trim().slice(0, 200);
  }
  if (typeof show.venueAddress === "string" && show.venueAddress.trim()) {
    payload.va = show.venueAddress.trim().slice(0, 200);
  }
  if (artists.length > 0) {
    payload.a = artists;
  }
  if (typeof show._id === "string" && /^[a-z0-9-]{3,64}$/.test(show._id.trim())) {
    payload.aid = show._id.trim();
  }
  if (typeof show.coverImageURL === "string" && /^https?:\/\//i.test(show.coverImageURL.trim()) && show.coverImageURL.trim().length <= 200) {
    payload.p = show.coverImageURL.trim();
  }
  if (typeof show.sourceURL === "string" && /^https?:\/\//i.test(show.sourceURL.trim()) && show.sourceURL.trim().length <= 500) {
    payload.u = show.sourceURL.trim();
  }

  const token = Buffer.from(JSON.stringify(payload), "utf8").toString("base64url");
  return `${site.replace(/\/$/, "")}/s/${token}`;
}

export function decodeShareUrlPayload(urlString) {
  const url = new URL(urlString);
  const match = url.pathname.match(/^\/s\/([A-Za-z0-9_-]+)$/);
  if (!match) return null;
  return JSON.parse(Buffer.from(match[1], "base64url").toString("utf8"));
}

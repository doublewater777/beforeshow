const COLLECTION = "approvedShows";
const ID_PATTERN = /^[a-z0-9-]{3,64}$/;
const ALLOWED_STATUSES = new Set(["pending_review", "published", "approved", "all"]);

async function defaultLoadById(id) {
  const { default: cloudbase } = await import("@cloudbase/node-sdk");
  const app = cloudbase.init({});
  const db = app.database();
  const result = await db.collection(COLLECTION).doc(id).get();
  const data = result?.data;
  if (Array.isArray(data)) return data[0] ?? null;
  return data && typeof data === "object" ? data : null;
}

async function defaultListRecent({ limit = 60, status = "all", city = "" } = {}) {
  const { default: cloudbase } = await import("@cloudbase/node-sdk");
  const app = cloudbase.init({});
  const db = app.database();
  const where = { isWorthPublishing: true };
  if (status && status !== "all" && status !== "approved") {
    where.publishStatus = status;
  }
  if (city) where.city = city;
  const capped = Math.min(200, Math.max(1, Number(limit) || 60));
  const result = await db
    .collection(COLLECTION)
    .where(where)
    .orderBy("date", "desc")
    .limit(capped)
    .get();
  return Array.isArray(result?.data) ? result.data : [];
}

export async function handleGetApprovedShow(id, { loadById = defaultLoadById } = {}) {
  const trimmed = typeof id === "string" ? id.trim() : "";
  if (!ID_PATTERN.test(trimmed)) {
    return { status: 400, body: { ok: false, error: "invalid id" } };
  }
  const show = await loadById(trimmed);
  if (!show) {
    return { status: 404, body: { ok: false, error: "not found" } };
  }
  return { status: 200, body: { ok: true, show } };
}

export async function handleListApprovedShows(query = {}, { listRecent = defaultListRecent } = {}) {
  const status = ALLOWED_STATUSES.has(query.status) ? query.status : "all";
  const city = typeof query.city === "string" ? query.city.trim().slice(0, 20) : "";
  const limit = Math.min(200, Math.max(1, Number(query.limit) || 60));
  const shows = await listRecent({ limit, status, city });
  return { status: 200, body: { ok: true, count: shows.length, shows } };
}

export async function main(event = {}, _context = {}, options = {}) {
  const qs = event?.queryStringParameters ?? event ?? {};
  const result = qs.list === "recent"
    ? await handleListApprovedShows(qs, options)
    : await handleGetApprovedShow(qs.id ?? "", options);

  return {
    statusCode: result.status,
    headers: {
      "Content-Type": "application/json; charset=utf-8",
      "Access-Control-Allow-Origin": "*",
      "Cache-Control": result.status === 200 ? "public, max-age=180" : "no-store",
    },
    body: JSON.stringify(result.body),
  };
}

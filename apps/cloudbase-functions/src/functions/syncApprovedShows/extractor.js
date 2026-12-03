import { createHash } from "node:crypto";
import { encodeApprovedShowShareUrl } from "./shareToken.js";

const DEFAULT_BASE_URL = "https://dashscope.aliyuncs.com/compatible-mode/v1";
const DEFAULT_MODEL = "qwen3.7-flash";
const SHANGHAI_OFFSET_SECONDS = 28800;

export const EXTRACTION_SYSTEM_PROMPT = `你是中国营业性演出行政许可结构化提取引擎。请将输入的政务公示文本提取为严格合法的 JSON 对象，不要包含 Markdown 代码块或任何解释。
输出 JSON 字段结构：
{
  "approvalNo": "批文号字符串",
  "parentApprovalNo": "原批文号或 null",
  "approvalType": "new 或 amendment",
  "amendmentSummary": "若为变更批文用一句话概括新增亮点，否则 null",
  "approvalDate": "YYYY-MM-DD",
  "eventCategory": "concert | festival | livehouse | theater_classical | bar_residency | other",
  "isWorthPublishing": true,
  "changeStatus": "scheduled | postponed | canceled",
  "name": "干净的演出标题（去除冗余增加曲目字样）",
  "rawApprovalTitle": "原始演出名称",
  "date": "YYYY-MM-DD",
  "startTime": "HH:mm 或空字符串",
  "endDate": "多日演出结束日 YYYY-MM-DD 或 null",
  "endTime": "HH:mm 或 null",
  "city": "城市名（不含市后缀）",
  "venueName": "纯净场馆名（不含括号内街道地址）",
  "venueAddress": "街道门牌详细地址或 null",
  "artists": [{ "name": "艺人名", "tier": "headliner | main | lineup | guest", "isNewlyAdded": false }],
  "setlist": [{ "order": 1, "title": "曲目名", "rawTitle": "原始曲目文本", "artistName": "演唱者", "isNewlyAdded": false }]
}`;

export function cleanSongTitle(rawTitle) {
  const raw = String(rawTitle ?? "").trim();
  const unwrapped = raw.replace(/^[《〈「『"']+|[》〉」』"']+$/g, "").trim();
  // Strip trailing Chinese translation parentheses on foreign titles, e.g. "ROAR（咆哮）" -> "ROAR"
  const latinWithZhGloss = unwrapped.match(/^([A-Za-z0-9\s.,'!&/?:-]{2,}?)\s*[（(][\u4e00-\u9fff，、。！？\s]+[)）]$/);
  if (latinWithZhGloss) {
    return latinWithZhGloss[1].trim();
  }
  return unwrapped;
}

export function cleanCityName(city) {
  return String(city ?? "")
    .trim()
    .replace(/(?:特别行政区|壮族自治区|维吾尔自治区|回族自治区|自治区|省|市)$/, "")
    .trim();
}

export function buildDeterministicApprovalId(city, approvalNo, fallbackSeed = "") {
  const prefixMap = {
    上海: "sh", 北京: "bj", 广州: "gz", 深圳: "sz",
    杭州: "hz", 成都: "cd", 南京: "nj", 武汉: "wh", 长沙: "cs",
  };
  const prefix = prefixMap[city] || "cn";
  const digits = String(approvalNo ?? "").match(/\d+/g);
  if (digits && digits.length >= 2) {
    const slug = `${prefix}-${digits.join("-")}`.toLowerCase().slice(0, 48);
    if (/^[a-z0-9-]{3,64}$/.test(slug)) return slug;
  }
  const hash = createHash("sha1").update(`${city}|${approvalNo}|${fallbackSeed}`).digest("hex").slice(0, 10);
  return `${prefix}-${hash}`;
}

export function shanghaiDateToUnixSeconds(dateStr, timeStr = "00:00") {
  const dateMatch = /^(\d{4})-(\d{2})-(\d{2})$/.exec(String(dateStr ?? "").trim());
  if (!dateMatch) throw new Error(`Invalid date format: ${dateStr}`);
  const timeMatch = /^(\d{2}):(\d{2})$/.exec(String(timeStr ?? "00:00").trim());
  if (!timeMatch) throw new Error(`Invalid time format: ${timeStr}`);

  const [, y, m, d] = dateMatch.map(Number);
  const [, hh, mm] = timeMatch.map(Number);
  const utcMidnightMs = Date.UTC(y, m - 1, d, hh, mm, 0);
  return Math.floor(utcMidnightMs / 1000) - SHANGHAI_OFFSET_SECONDS;
}

export function normalizeApprovedShow(raw, meta = {}) {
  if (!raw || typeof raw !== "object") {
    throw new Error("Extracted approval payload must be an object");
  }

  const city = cleanCityName(raw.city || meta.cityHint || "");
  const eventCategory = ["concert", "festival", "livehouse", "theater_classical", "bar_residency", "other"].includes(raw.eventCategory)
    ? raw.eventCategory
    : "concert";
  const rawStartTime = typeof raw.startTime === "string" && /^\d{2}:\d{2}$/.test(raw.startTime.trim())
    ? raw.startTime.trim()
    : "";
  const hasExactStartTime = raw.hasExactStartTime != null ? Boolean(raw.hasExactStartTime) : Boolean(rawStartTime);
  const startTime = rawStartTime || (eventCategory === "festival" ? "14:00" : "19:30");

  const date = String(raw.date ?? "").trim();
  const startDayUnix = shanghaiDateToUnixSeconds(date, "00:00");
  const startTimeUnix = shanghaiDateToUnixSeconds(date, startTime);

  const endDate = typeof raw.endDate === "string" && /^\d{4}-\d{2}-\d{2}$/.test(raw.endDate.trim()) && raw.endDate.trim() !== date
    ? raw.endDate.trim()
    : null;
  const endTime = typeof raw.endTime === "string" && /^\d{2}:\d{2}$/.test(raw.endTime.trim())
    ? raw.endTime.trim()
    : null;
  const endDayUnix = endDate ? shanghaiDateToUnixSeconds(endDate, "00:00") : null;
  const endTimeUnix = endTime ? shanghaiDateToUnixSeconds(endDate || date, endTime) : null;

  const approvalNo = String(raw.approvalNo || meta.approvalNoHint || "").trim();
  const id = typeof raw._id === "string" && /^[a-z0-9-]{3,64}$/.test(raw._id)
    ? raw._id
    : buildDeterministicApprovalId(city, approvalNo, raw.name);

  const artists = Array.isArray(raw.artists)
    ? raw.artists
        .map(item => (typeof item === "string" ? { name: item } : item))
        .filter(item => item && typeof item.name === "string" && item.name.trim())
        .map((item, idx) => ({
          name: item.name.trim(),
          tier: ["headliner", "main", "lineup", "guest"].includes(item.tier) ? item.tier : (idx === 0 ? "headliner" : "lineup"),
          isNewlyAdded: Boolean(item.isNewlyAdded),
        }))
    : [];

  const defaultArtist = artists[0]?.name || "";
  const setlist = Array.isArray(raw.setlist)
    ? raw.setlist
        .filter(song => song && (typeof song.title === "string" || typeof song.rawTitle === "string"))
        .map((song, idx) => {
          const rawTitle = String(song.rawTitle || song.title || "").trim();
          const title = cleanSongTitle(song.title || rawTitle);
          return {
            order: Number.isInteger(song.order) ? song.order : idx + 1,
            title,
            rawTitle: rawTitle || `《${title}》`,
            artistName: String(song.artistName || defaultArtist).trim(),
            isNewlyAdded: Boolean(song.isNewlyAdded),
          };
        })
        .filter(song => song.title.length > 0)
    : [];

  const isAmendment = raw.approvalType === "amendment"
    || Boolean(raw.parentApprovalNo || meta.parentApprovalNoHint)
    || /变更|增加.*曲目|增加.*演员/.test(String(raw.rawApprovalTitle || meta.rawTitle || ""));

  const normalized = {
    _id: id,
    approvalNo,
    parentApprovalNo: (raw.parentApprovalNo || meta.parentApprovalNoHint || null) || null,
    approvalType: isAmendment ? "amendment" : "new",
    amendmentSummary: raw.amendmentSummary ? String(raw.amendmentSummary).trim() : null,
    approvalDate: String(raw.approvalDate || meta.approvalDateHint || date).trim(),
    eventCategory,
    isWorthPublishing: eventCategory === "bar_residency" ? false : Boolean(raw.isWorthPublishing ?? true),
    changeStatus: ["scheduled", "postponed", "canceled"].includes(raw.changeStatus) ? raw.changeStatus : "scheduled",
    name: String(raw.name || raw.rawApprovalTitle || "").trim().slice(0, 200),
    rawApprovalTitle: String(raw.rawApprovalTitle || meta.rawTitle || raw.name || "").trim(),
    date,
    startTime,
    hasExactStartTime,
    endDate,
    endTime,
    timeZoneIdentifier: "Asia/Shanghai",
    timeZoneSecondsFromGMT: SHANGHAI_OFFSET_SECONDS,
    startDayUnix,
    startTimeUnix,
    endDayUnix,
    endTimeUnix,
    city,
    venueName: String(raw.venueName || "").trim(),
    venueAddress: raw.venueAddress ? String(raw.venueAddress).trim() : null,
    artists,
    setlist,
    coverImageURL: raw.coverImageURL || null,
    sourceURL: raw.sourceURL || null,
    approvalSourcePlatform: String(raw.approvalSourcePlatform || meta.sourcePlatform || "").trim(),
    approvalSourceURL: String(raw.approvalSourceURL || meta.sourceUrl || "").trim(),
    shareUrl: "",
    publishStatus: raw.publishStatus || "pending_review",
    createdAt: raw.createdAt || new Date().toISOString(),
    updatedAt: new Date().toISOString(),
  };

  normalized.shareUrl = encodeApprovedShowShareUrl(normalized);
  return normalized;
}

export async function callBailianApprovalExtractor({
  plainText,
  apiKey = process.env.DASHSCOPE_API_KEY,
  baseUrl = process.env.DASHSCOPE_BASE_URL || DEFAULT_BASE_URL,
  model = process.env.APPROVAL_MODEL || process.env.TIMETABLE_MODEL || DEFAULT_MODEL,
  fetchImpl = globalThis.fetch,
} = {}) {
  if (!apiKey || !apiKey.trim()) {
    const err = new Error("DASHSCOPE_API_KEY is not configured.");
    err.code = "MODEL_UNAVAILABLE";
    throw err;
  }
  const response = await fetchImpl(`${String(baseUrl).replace(/\/$/, "")}/chat/completions`, {
    method: "POST",
    headers: {
      Authorization: `Bearer ${apiKey.trim()}`,
      "Content-Type": "application/json",
    },
    body: JSON.stringify({
      model,
      temperature: 0.1,
      response_format: { type: "json_object" },
      messages: [
        { role: "system", content: EXTRACTION_SYSTEM_PROMPT },
        { role: "user", content: String(plainText) },
      ],
    }),
  });
  if (!response.ok) {
    throw new Error(`Bailian extraction failed with HTTP ${response.status}`);
  }
  const payload = await response.json();
  const content = payload?.choices?.[0]?.message?.content ?? "{}";
  const cleaned = String(content).replace(/^```(?:json)?\s*/i, "").replace(/\s*```$/, "");
  return JSON.parse(cleaned);
}

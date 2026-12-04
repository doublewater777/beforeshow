#!/usr/bin/env node
/**
 * Official *.gov.cn Commercial Performance Approval Crawler
 *
 * Sources (100% official *.gov.cn):
 *  1. Ministry of Culture & Tourism National Portal (zwfw.mct.gov.cn)
 *     - Covers all 31 provinces & major cities across China
 *     - Structured JSON via official /portal/getsm4key + /portal/swychd + /portal/swychdDetail
 *  2. Guangzhou Municipal Bureau of Culture, Radio, TV & Tourism (wglj.gz.gov.cn)
 *     - Weekly commercial performance permit tables (covers domestic + international shows)
 *
 * Strictly filters out:
 *  - Ended shows (endDate || date < today in Asia/Shanghai)
 *  - Non-music / residency / theater / classical-orchestra noise
 *
 * Outputs: apps/web/scripts/data/gov-crawled-shows.json
 */

import fs from "node:fs/promises";
import path from "node:path";
import vm from "node:vm";
import { fileURLToPath } from "node:url";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const OUT_FILE = path.join(__dirname, "data/gov-crawled-shows.json");
const UA =
  "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/128.0.0.0 Safari/537.36";

function todayShanghai() {
  const fmt = new Intl.DateTimeFormat("en-CA", {
    timeZone: "Asia/Shanghai",
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
  });
  return fmt.format(new Date());
}

const REGION_BY_PROVINCE = {
  北京: "华北",
  天津: "华北",
  河北: "华北",
  山西: "华北",
  内蒙古: "华北",
  辽宁: "东北",
  吉林: "东北",
  黑龙江: "东北",
  上海: "华东",
  江苏: "华东",
  浙江: "华东",
  安徽: "华东",
  福建: "华东",
  江西: "华东",
  山东: "华东",
  河南: "华中",
  湖北: "华中",
  湖南: "华中",
  广东: "华南",
  广西: "华南",
  海南: "华南",
  重庆: "西南",
  四川: "西南",
  贵州: "西南",
  云南: "西南",
  西藏: "西南",
  陕西: "西北",
  甘肃: "西北",
  青海: "西北",
  宁夏: "西北",
  新疆: "西北",
};

const MUNICIPALITIES = new Set(["北京", "上海", "天津", "重庆"]);

function normalizeProvince(raw) {
  return String(raw || "")
    .trim()
    .replace(/(?:壮族|回族|维吾尔)?自治区$/, "")
    .replace(/(?:省|市)$/, "")
    .trim();
}

function normalizeCity(place1, place2, title = "") {
  const p1 = normalizeProvince(place1);
  if (MUNICIPALITIES.has(p1)) return p1;

  let p2 = String(place2 || "")
    .trim()
    .replace(/市$/, "")
    .replace(/(?:土家族苗族|苗族侗族|藏族羌族|彝族|白族|傣族|朝鲜族|蒙古族|哈萨克)?自治州$/, "")
    .replace(/地区$/, "")
    .trim();

  if (p2 && !/^(?:市辖区|省直辖|县|区)$/.test(p2) && p2 !== p1) {
    return p2;
  }

  // Fallback: detect major city name from title
  const cityMatch = String(title).match(
    /(北京|上海|广州|深圳|杭州|南京|苏州|成都|重庆|武汉|长沙|西安|郑州|青岛|厦门|福州|泉州|济南|合肥|天津|宁波|无锡|佛山|珠海|东莞|沈阳|大连|哈尔滨|长春|昆明|贵阳|南宁|三亚|海口|太原|石家庄|南昌|兰州|乌鲁木齐|常州|温州|绍兴|嘉兴|徐州|烟台|威海|惠州|中山|江门|汕头|呼和浩特|银川|西宁)/
  );
  if (cityMatch) return cityMatch[1];
  return p2 || p1 || "全国";
}

function deriveRegion(place1, city) {
  const p1 = normalizeProvince(place1);
  if (REGION_BY_PROVINCE[p1]) return REGION_BY_PROVINCE[p1];
  if (REGION_BY_PROVINCE[city]) return REGION_BY_PROVINCE[city];
  return "华东";
}

// Strict music-concert / festival / livehouse filter
const EXCLUDE_TITLE_RE =
  /驻场|酒吧|餐饮|酒店|演艺吧|娱乐场所|俱乐部驻|音乐剧|话剧|舞剧|舞台剧|芭蕾|歌剧|戏曲|京剧|越剧|粤剧|昆曲|评剧|黄梅戏|秦腔|相声|脱口秀|单口喜剧|喜剧专场|魔术|杂技|马戏|亲子|儿童|木偶|皮影|交响|爱乐|管弦乐|室内乐|弦乐四重奏|钢琴独奏|大提琴|小提琴|长笛|单簧管|萨克斯独奏|竖琴|合唱团|烛光音乐会|新年音乐会|宫崎骏|久石让|动漫视听|影视金曲音乐会|名曲音乐会|朗诵|诗歌|演讲|发布会|电竞|动漫展|漫展|冰舞|花样滑冰|冰上|灯光秀|主题公园|乐园演出|到.*有限公司演出|一行\s*\d+\s*人到/i;

const INCLUDE_MUSIC_RE =
  /演唱会|音乐节|巡演|巡回|专场|Live\s*House|Livehouse|\bLIVE\b|\bTOUR\b|\bCONCERT\b|歌友会|见面会|粉丝见面会|音乐现场|乐队|说唱|嘻哈|摇滚/i;

function isTargetMusicShow(title, venue = "") {
  const t = String(title || "").trim();
  const v = String(venue || "").trim();
  if (!t || t.length < 4) return false;
  if (EXCLUDE_TITLE_RE.test(t)) return false;
  if (/餐饮|酒店|酒吧|KTV|夜总会|乐园|景区|游乐场/.test(v)) return false;
  return INCLUDE_MUSIC_RE.test(t);
}

// Known artists for accurate extraction from messy official titles
const KNOWN_ARTISTS = [
  "周杰伦", "林俊杰", "陈奕迅", "刘德华", "张学友", "郭富城", "黎明", "张惠妹", "蔡依林",
  "孙燕姿", "王力宏", "陶喆", "邓紫棋", "薛之谦", "李荣浩", "汪苏泷", "许嵩", "毛不易",
  "周深", "张杰", "华晨宇", "张艺兴", "王嘉尔", "鹿晗", "蔡徐坤", "易烊千玺", "王源",
  "王俊凯", "任贤齐", "梁咏琪", "莫文蔚", "梁静茹", "田馥甄", "林宥嘉", "萧敬腾", "杨丞琳",
  "王心凌", "张韶涵", "伍佰", "五月天", "告五人", "草东没有派对", "落日飞车", "万能青年旅店",
  "新裤子", "痛仰", "二手玫瑰", "五条人", "回春丹", "康姆士", "傻子与白痴", "橘子海",
  "马思唯", "谢帝", "法老", "艾热", "早安", "盛宇", "杨和苏", "TizzyT", "GAI", "VaVa",
  "张靓颖", "李宇春", "谭维维", "单依纯", "黄霄雲", "郁可唯", "胡彦斌", "潘玮柏", "吴克群",
  "光良", "品冠", "张信哲", "齐秦", "赵传", "周华健", "李宗盛", "罗大佑", "崔健", "许巍",
  "朴树", "郑钧", "汪峰", "老狼", "李健", "陈楚生", "苏醒", "王铮亮", "陆虎", "张远",
  "王栎鑫", "十个勤天", "时代少年团", "凤凰传奇", "房东的猫", "好妹妹", "陈粒", "焦迈奇",
  "郭顶", "方大同", "袁娅维", "窦靖童", "王若琳", "魏如萱", "徐佳莹", "戴佩妮", "艾怡良",
  "A-Lin", "黄丽玲", "杨千嬅", "容祖儿", "谢霆锋", "古巨基", "李克勤", "陈慧琳", "郑秀文",
  "林忆莲", "叶倩文", "林子祥", "陈百强", "谭咏麟", "草蜢", "侧田", "林峯", "陈小春",
  "郑伊健", "卫兰", "泳儿", "周柏豪", "张敬轩", "Dear Jane", "RubberBand", "Beyond",
  "黄贯中", "叶世荣", "MC张天赋", "林家谦", "姜涛", "卢瀚霆", "陈蕾", "洪嘉豪",
  "刀郎", "刘若英", "苏打绿", "鱼丁糸", "动力火车", "张震岳", "热狗", "MC HotDog", "顽童MJ116",
  "瘦子E.SO", "周兴哲", "韦礼安", "卢广仲", "李荣浩", "周笔畅", "尚雯婕", "吉克隽逸",
  "刘宇宁", "黄子韬", "白敬亭", "檀健次", "肖战", "王一博", "任嘉伦", "成毅", "罗云熙",
  "The Script", "Beabadoobee", "OneRepublic", "Imagine Dragons", "Coldplay", "Ed Sheeran",
  "Bruno Mars", "Charlie Puth", "Alan Walker", "Maroon 5", "Westlife", "Backstreet Boys",
  "Mariah Carey", "Katy Perry", "Dua Lipa", "Billie Eilish", "RADWIMPS", "YOASOBI", "Ado",
  "ONE OK ROCK", "米津玄师", "藤井风", "宇多田光", "滨崎步", "中岛美嘉", "仓木麻衣",
  "西川贵教", "LiSA", "Aimer", "milet", "Vaundy", "King Gnu", "Official髭男dism",
  "IU", "G-DRAGON", "权志龙", "BLACKPINK", "SEVENTEEN", "aespa", "NewJeans", "IVE",
  "TAEYEON", "金泰妍", "EXO", "边伯贤", "BAEKHYUN", "SUPER JUNIOR", "SHINee", "NCT",
  "STRAY KIDS", "ENHYPEN", "TXT", "LE SSERAFIM", "TWICE", "(G)I-DLE", "TREASURE",
  "BABYMONSTER", "2NE1", "BIGBANG", "太阳", "TAEYANG", "大声", "DAESUNG", "CL",
  "Laufey", "Keshi", "Fujii Kaze", "Jolin", "JJ林俊杰", "G.E.M.邓紫棋",
];

function extractArtists(title) {
  const clean = String(title || "").trim();
  const matched = [];
  for (const artist of KNOWN_ARTISTS) {
    const escaped = artist.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
    const re = /^[A-Za-z0-9.\s-]+$/.test(artist)
      ? new RegExp(`(?:^|[^A-Za-z])${escaped}(?:$|[^A-Za-z])`, "i")
      : new RegExp(escaped, "i");
    if (re.test(clean)) {
      const normalized =
        artist === "Jolin"
          ? "蔡依林"
          : artist === "JJ林俊杰"
          ? "林俊杰"
          : artist === "G.E.M.邓紫棋"
          ? "邓紫棋"
          : artist === "权志龙"
          ? "G-DRAGON"
          : artist === "金泰妍"
          ? "TAEYEON"
          : artist === "边伯贤"
          ? "BAEKHYUN"
          : artist;
      if (!matched.includes(normalized)) matched.push(normalized);
    }
  }
  if (matched.length > 0) {
    return matched.slice(0, 4).map((name, index) => ({
      name,
      tier: index === 0 ? "headliner" : "main",
      isNewlyAdded: false,
    }));
  }

  // Festivals without known headliner names in the approval title should not
  // fabricate an artist entry from the festival brand or location prefix.
  if (/音乐节/.test(clean)) {
    return [];
  }

  // Heuristic extraction from title prefix before 「 / 《 / 202x / 巡回 / 演唱会 / 专场
  let candidate = clean
    .replace(/^(?:202[5-9]|2030)\s*年?\s*/, "")
    .replace(/^[“"《「【].*?[”"》」】]\s*/, "")
    .split(/[「《“"【（(]|202[5-9]|2030|巡回|巡演|演唱会|音乐节|专场|世界巡回|LIVE|TOUR|CONCERT/i)[0]
    .replace(/[-—·•\s]+$/g, "")
    .replace(/^[-—·•\s]+/g, "")
    .trim();

  if (candidate.length >= 2 && candidate.length <= 24 && !/^(?:全国|中国|亚洲|国际|城市|夏日|春季|秋季|冬季|新年)/.test(candidate)) {
    return [{ name: candidate, tier: "headliner", isNewlyAdded: false }];
  }
  return [];
}

function normalizeDateStr(raw) {
  const s = String(raw || "").trim();
  let m = s.match(/(20\d{2})[-/.年](\d{1,2})[-/.月](\d{1,2})/);
  if (!m) return null;
  return `${m[1]}-${m[2].padStart(2, "0")}-${m[3].padStart(2, "0")}`;
}

function cleanVenue(raw, city) {
  const v = String(raw || "")
    .replace(/\s+/g, " ")
    .replace(/^[省市区县]+/, "")
    .trim();
  if (!v || v === "null" || v === "undefined") return `${city}核准演艺空间`;
  return v.slice(0, 80);
}

// ============================================================================
// Source 1: Ministry of Culture & Tourism National Portal (zwfw.mct.gov.cn)
// ============================================================================
async function loadMctClient() {
  const sm4Js = await (await fetch("https://zwfw.mct.gov.cn/images/sm4.js", { headers: { "User-Agent": UA } })).text();
  const ctx = { btoa, atob, TextDecoder, TextEncoder, console };
  vm.runInNewContext(`${sm4Js}\ng_enc = encrypt_ecb; g_dec = decrypt_ecb;`, ctx);

  const keyResp = await fetch("https://zwfw.mct.gov.cn/portal/getsm4key", {
    method: "POST",
    headers: { "User-Agent": UA },
  });
  const cookie = (keyResp.headers.get("set-cookie") || "").split(";")[0];
  const keyJson = await keyResp.json();
  const smKey = keyJson?.data?.[0]?.smKey;
  if (!smKey) throw new Error("Failed to obtain MCT smKey");

  async function postApi(endpoint, payloadObj) {
    const data = ctx.g_enc(JSON.stringify(payloadObj), smKey);
    const res = await fetch(`https://zwfw.mct.gov.cn/portal${endpoint}`, {
      method: "POST",
      headers: {
        "User-Agent": UA,
        "Content-Type": "application/x-www-form-urlencoded; charset=UTF-8",
        Origin: "https://zwfw.mct.gov.cn",
        Referer: "https://zwfw.mct.gov.cn/wycx/qgswyyxychd/qgswyyxychdjg/",
        ...(cookie ? { Cookie: cookie } : {}),
      },
      body: new URLSearchParams({ data }),
    });
    const json = await res.json();
    if (!json?.data) return null;
    return JSON.parse(ctx.g_dec(json.data, smKey));
  }

  return { postApi };
}

async function crawlMctNational(today) {
  console.log(`[MCT] Connecting to zwfw.mct.gov.cn (cutoff >= ${today})...`);
  const { postApi } = await loadMctClient();
  const keywords = ["演唱会", "音乐节", "巡演", "专场", "Live", "TOUR", "CONCERT"];
  const candidateMap = new Map();

  for (const kw of keywords) {
    let pageNum = 1;
    let totalPage = 1;
    while (pageNum <= totalPage && pageNum <= 10) {
      const data = await postApi("/swychd", {
        pageSize: "50",
        pageNum: String(pageNum),
        performanceName: kw,
        performancePlace1: null,
        performingBeginTime: today,
        performingEndTime: "2027-12-31",
      });
      if (!data?.list?.length) break;
      totalPage = Number(data.pagination?.totalPage || 1);
      for (const item of data.list) {
        if (!item?.id || candidateMap.has(item.id)) continue;
        if (!isTargetMusicShow(item.performanceName)) continue;
        candidateMap.set(item.id, item);
      }
      pageNum++;
    }
    console.log(`[MCT] keyword="${kw}" -> unique music candidates so far: ${candidateMap.size}`);
  }

  const ids = [...candidateMap.keys()];
  const results = [];
  const CONCURRENCY = 6;
  let cursor = 0;

  async function worker() {
    while (cursor < ids.length) {
      const id = ids[cursor++];
      try {
        const detail = await postApi("/swychdDetail", { id });
        if (!detail || !detail.performanceName) continue;
        const startDate = normalizeDateStr(detail.performingBeginTime);
        const endDate = normalizeDateStr(detail.performingEndTime);
        const effectiveEnd = endDate || startDate;
        if (!startDate || !effectiveEnd || effectiveEnd < today) continue;
        if (!isTargetMusicShow(detail.performanceName, detail.performingVenues)) continue;

        const city = normalizeCity(detail.performancePlace1, detail.performancePlace2, detail.performanceName);
        const region = deriveRegion(detail.performancePlace1, city);
        const venueName = cleanVenue(detail.performingVenues, city);
        const eventCategory = /音乐节/.test(detail.performanceName) ? "festival" : "concert";

        results.push({
          _id: `mct-${id.slice(0, 12)}`,
          region,
          city,
          name: detail.performanceName.trim(),
          artists: extractArtists(detail.performanceName),
          date: startDate,
          endDate: endDate && endDate !== startDate ? endDate : null,
          startTime: eventCategory === "festival" ? "14:00" : "19:30",
          hasExactStartTime: false,
          timeZoneIdentifier: "Asia/Shanghai",
          timeZoneSecondsFromGMT: 28800,
          venueName,
          venueAddress: null,
          eventCategory,
          isWorthPublishing: true,
          changeStatus: "scheduled",
          approvalNo: String(detail.symbol || "文旅审批已通过").trim(),
          parentApprovalNo: null,
          approvalType: "new",
          amendmentSummary: null,
          approvalDate: normalizeDateStr(detail.approvalTime) || "近期公示",
          approvalSourcePlatform: String(detail.acceptGroup || "文化和旅游部政务服务门户").trim(),
          approvalSourceURL: `https://zwfw.mct.gov.cn/wycx/qgswyyxychd/qgswyyxychdjg/xq/?id=${id}`,
          setlist: [],
        });
      } catch (err) {
        console.warn(`[MCT] detail ${id} failed:`, err.message);
      }
    }
  }

  await Promise.all(Array.from({ length: CONCURRENCY }, () => worker()));
  console.log(`[MCT] Fetched ${results.length} upcoming music shows across China.`);
  return results;
}

// ============================================================================
// Source 2: Guangzhou Weekly Commercial Performance Tables (wglj.gz.gov.cn)
// ============================================================================
function stripHtml(html) {
  return String(html || "")
    .replace(/<script[\s\S]*?<\/script>/gi, " ")
    .replace(/<style[\s\S]*?<\/style>/gi, " ")
    .replace(/<[^>]+>/g, " ")
    .replace(/&nbsp;/gi, " ")
    .replace(/&amp;/gi, "&")
    .replace(/&lt;/gi, "<")
    .replace(/&gt;/gi, ">")
    .replace(/&quot;/gi, '"')
    .replace(/\s+/g, " ")
    .trim();
}

async function crawlGuangzhouWeekly(today) {
  const indexUrl = "http://wglj.gz.gov.cn/xxgk/bmwj/ywxx/wgl/";
  console.log(`[GZ] Fetching index ${indexUrl}...`);
  const results = [];
  try {
    const html = await (await fetch(indexUrl, { headers: { "User-Agent": UA } })).text();
    const postLinks = [];
    const seen = new Set();
    for (const m of html.matchAll(/<a[^>]+href=["']([^"']+)["'][^>]*>([\s\S]*?)<\/a>/gi)) {
      const href = m[1].trim();
      const text = stripHtml(m[2]);
      if (!/行政许可事项.*营业性演出/.test(text)) continue;
      const fullUrl = new URL(href, indexUrl).toString();
      if (!seen.has(fullUrl)) {
        seen.add(fullUrl);
        postLinks.push({ url: fullUrl, title: text });
      }
    }

    for (const post of postLinks.slice(0, 6)) {
      const postHtml = await (await fetch(post.url, { headers: { "User-Agent": UA } })).text();
      for (const tr of postHtml.matchAll(/<tr[^>]*>([\s\S]*?)<\/tr>/gi)) {
        const cells = [...tr[1].matchAll(/<t[dh][^>]*>([\s\S]*?)<\/t[dh]>/gi)].map(c => stripHtml(c[1]));
        if (cells.length < 7) continue;
        if (/许可编号|许可事项/.test(cells.join(" "))) continue;
        // Columns: 序号, 许可日期, 许可编号, 许可对象, 业务类型, 许可事项, 演出地址, 演出时间
        const approvalDate = normalizeDateStr(cells[1]);
        const approvalNo = cells[2];
        const bizType = cells[4] || "";
        const title = cells[5];
        const venue = cells[6];
        const dateRangeText = cells[7] || "";

        if (!isTargetMusicShow(title, venue)) continue;
        const dates = [...dateRangeText.matchAll(/20\d{2}[-/.年]\d{1,2}[-/.月]\d{1,2}/g)]
          .map(m => normalizeDateStr(m[0]))
          .filter(Boolean);
        const startDate = dates[0];
        const endDate = dates[1] && dates[1] !== startDate ? dates[1] : null;
        const effectiveEnd = endDate || startDate;
        if (!startDate || !effectiveEnd || effectiveEnd < today) continue;

        const cleanNo = approvalNo.replace(/[^0-9A-Za-z]/g, "");
        const eventCategory = /音乐节/.test(title) ? "festival" : "concert";
        results.push({
          _id: `gz-${cleanNo.slice(-10) || startDate.replace(/-/g, "")}`,
          region: "华南",
          city: "广州",
          name: title,
          artists: extractArtists(title),
          date: startDate,
          endDate,
          startTime: eventCategory === "festival" ? "14:00" : "19:30",
          hasExactStartTime: false,
          timeZoneIdentifier: "Asia/Shanghai",
          timeZoneSecondsFromGMT: 28800,
          venueName: cleanVenue(venue, "广州"),
          venueAddress: null,
          eventCategory,
          isWorthPublishing: true,
          changeStatus: "scheduled",
          approvalNo: approvalNo || "文旅审批已通过",
          parentApprovalNo: null,
          approvalType: /变更/.test(bizType) ? "amendment" : "new",
          amendmentSummary: /变更/.test(bizType) ? "官方批文变更公示" : null,
          approvalDate: approvalDate || "近期公示",
          approvalSourcePlatform: "广州市文化广电旅游局",
          approvalSourceURL: post.url,
          setlist: [],
        });
      }
    }
    console.log(`[GZ] Fetched ${results.length} upcoming music shows from ${Math.min(postLinks.length, 6)} weekly tables.`);
  } catch (err) {
    console.warn("[GZ] Crawl failed:", err.message);
  }
  return results;
}

// ============================================================================
// Deduplication & Write
// ============================================================================
function dedupeShows(items) {
  const byKey = new Map();
  for (const item of items) {
    const normTitle = item.name
      .toLowerCase()
      .replace(/[\s\-—·•「」《》【】()（）]/g, "")
      .slice(0, 24);
    const key = `${item.city}|${item.date}|${normTitle}`;
    const existing = byKey.get(key);
    if (!existing) {
      byKey.set(key, item);
      continue;
    }
    // Prefer richer record (more artists, non-generic approvalNo, non-amendment or specific venue)
    const score = r =>
      (r.setlist?.length || 0) * 10 +
      (r.artists?.length || 0) * 2 +
      (r.approvalNo && r.approvalNo !== "文旅审批已通过" ? 2 : 0) +
      (r.venueName && !r.venueName.includes("核准演艺空间") ? 1 : 0);
    if (score(item) > score(existing)) {
      byKey.set(key, item);
    }
  }
  return [...byKey.values()];
}

async function main() {
  const today = todayShanghai();
  const [mctShows, gzShows] = await Promise.all([
    crawlMctNational(today),
    crawlGuangzhouWeekly(today),
  ]);

  const merged = dedupeShows([...mctShows, ...gzShows]).sort((a, b) => {
    if (a.date !== b.date) return a.date.localeCompare(b.date);
    return a._id.localeCompare(b._id);
  });

  if (merged.length < 10) {
    throw new Error(
      `[SAFETY GUARD] Crawled only ${merged.length} shows (mct=${mctShows.length}, gz=${gzShows.length}); refusing to overwrite ${OUT_FILE}`
    );
  }

  const cityCounts = {};
  for (const s of merged) {
    cityCounts[s.city] = (cityCounts[s.city] || 0) + 1;
  }

  const payload = {
    crawledAt: new Date().toISOString(),
    cutoffDate: today,
    count: merged.length,
    cityCount: Object.keys(cityCounts).length,
    shows: merged,
  };

  await fs.writeFile(OUT_FILE, JSON.stringify(payload, null, 2) + "\n", "utf8");
  console.log(`\n✅ Wrote ${merged.length} upcoming official shows across ${Object.keys(cityCounts).length} cities -> ${OUT_FILE}`);
  console.log(
    "Top cities:",
    Object.entries(cityCounts)
      .sort((a, b) => b[1] - a[1])
      .slice(0, 20)
      .map(([c, n]) => `${c}(${n})`)
      .join(", ")
  );
}

main().catch(err => {
  console.error(err);
  process.exit(1);
});

import fs from "node:fs/promises";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { GOV_APPROVED_SHOWS } from "../data/gov-approved-shows.mjs";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const CACHE_PATH = path.resolve(__dirname, "../data/artist-artwork-cache.json");
const CRAWLED_PATH = path.resolve(__dirname, "../data/gov-crawled-shows.json");

// Traditional -> Simplified pairs frequently encountered in Apple Music Chinese artist credits.
const TRAD_TO_SIMP = new Map([
  ["倫", "伦"], ["詠", "咏"], ["傑", "杰"], ["陳", "陈"], ["孫", "孙"], ["張", "张"],
  ["劉", "刘"], ["楊", "杨"], ["鄧", "邓"], ["華", "华"], ["東", "东"], ["樂", "乐"],
  ["團", "团"], ["藝", "艺"], ["飛", "飞"], ["車", "车"], ["萬", "万"], ["褲", "裤"],
  ["條", "条"], ["齊", "齐"], ["賢", "贤"], ["靜", "静"], ["鈞", "钧"], ["偉", "伟"],
  ["瑋", "玮"], ["鋒", "锋"], ["榮", "荣"], ["勳", "勋"], ["輝", "辉"], ["凱", "凯"],
  ["澤", "泽"], ["龍", "龙"], ["鳳", "凤"], ["傳", "传"], ["麗", "丽"], ["綺", "绮"],
  ["貞", "贞"], ["藍", "蓝"], ["蘇", "苏"], ["瀧", "泷"], ["暢", "畅"], ["廣", "广"],
  ["韋", "韦"], ["禮", "礼"], ["寧", "宁"], ["遠", "远"], ["陸", "陆"], ["夢", "梦"],
  ["靈", "灵"], ["韻", "韵"], ["聲", "声"], ["響", "响"], ["亞", "亚"], ["國", "国"],
  ["際", "际"], ["風", "风"], ["雲", "云"], ["邊", "边"], ["濤", "涛"], ["陽", "阳"],
  ["陰", "阴"], ["葉", "叶"], ["譚", "谭"], ["許", "许"], ["謝", "谢"], ["蕭", "萧"],
  ["盧", "卢"], ["莊", "庄"], ["關", "关"], ["喬", "乔"], ["竇", "窦"], ["單", "单"],
  ["雙", "双"], ["權", "权"], ["兒", "儿"], ["魚", "鱼"], ["鳥", "鸟"], ["馬", "马"],
  ["黃", "黄"], ["峯", "峰"], ["愛", "爱"], ["戀", "恋"], ["搖", "摇"], ["滾", "滚"],
  ["電", "电"], ["獨", "独"], ["無", "无"], ["極", "极"], ["經", "经"], ["懷", "怀"],
  ["舊", "旧"], ["溫", "温"], ["熱", "热"], ["歡", "欢"], ["對", "对"], ["節", "节"],
  ["專", "专"], ["場", "场"], ["歐", "欧"], ["點", "点"], ["館", "馆"], ["劇", "剧"],
  ["廳", "厅"], ["園", "园"], ["達", "达"], ["邁", "迈"], ["駿", "骏"], ["軒", "轩"],
  ["儀", "仪"], ["潔", "洁"], ["瑩", "莹"], ["蓮", "莲"], ["穎", "颖"], ["銘", "铭"],
  ["碩", "硕"], ["堯", "尧"], ["瀟", "潇"], ["鴻", "鸿"], ["鵬", "鹏"], ["鳴", "鸣"],
  ["鴉", "鸦"], ["鴞", "鸮"], ["龜", "龟"], ["麥", "麦"], ["鐘", "钟"], ["鍾", "钟"],
  ["範", "范"], ["蔣", "蒋"], ["鄒", "邹"], ["嚴", "严"], ["錢", "钱"], ["湯", "汤"],
  ["馮", "冯"], ["閻", "阎"], ["顧", "顾"], ["賴", "赖"], ["蘭", "兰"], ["鄔", "邬"],
  ["儲", "储"], ["烏", "乌"], ["厲", "厉"], ["薊", "蓟"], ["從", "从"], ["藺", "蔺"],
  ["蒼", "苍"], ["聞", "闻"], ["黨", "党"], ["貢", "贡"], ["勞", "劳"], ["酈", "丽"],
  ["卻", "却"], ["壽", "寿"], ["農", "农"], ["別", "别"], ["連", "连"], ["習", "习"],
  ["終", "终"], ["滿", "满"], ["祿", "禄"], ["闕", "阙"], ["師", "师"], ["鞏", "巩"],
  ["聶", "聂"], ["簡", "简"], ["饒", "饶"], ["養", "养"], ["須", "须"], ["豐", "丰"],
  ["後", "后"], ["荊", "荆"], ["紅", "红"], ["蓋", "盖"], ["爾", "尔"], ["興", "兴"],
  ["璽", "玺"], ["謙", "谦"], ["聰", "聪"], ["詩", "诗"], ["曉", "晓"], ["豔", "艳"],
  ["嬌", "娇"], ["嬋", "婵"], ["藍", "蓝"], ["綠", "绿"], ["瓔", "璎"], ["瓊", "琼"],
  ["優", "优"], ["嫻", "娴"], ["姍", "姗"], ["嫵", "妩"], ["燦", "灿"], ["爍", "烁"],
  ["燁", "烨"], ["暉", "晖"], ["朧", "胧"], ["潤", "润"], ["淺", "浅"], ["濱", "滨"],
  ["灘", "滩"], ["霽", "霁"], ["箏", "筝"], ["簫", "箫"], ["鈴", "铃"], ["銳", "锐"],
  ["錦", "锦"], ["錫", "锡"], ["鍵", "键"], ["鎮", "镇"], ["鏡", "镜"], ["鑑", "鉴"],
  ["鑽", "钻"], ["鐵", "铁"], ["鋼", "钢"], ["銀", "银"], ["銅", "铜"], ["鏈", "链"],
  ["鎖", "锁"], ["錯", "错"], ["鈺", "钰"], ["銷", "销"], ["來", "来"], ["過", "过"],
  ["時", "时"], ["間", "间"], ["會", "会"], ["組", "组"], ["聯", "联"], ["隊", "队"],
  ["幫", "帮"], ["紀", "纪"], ["歷", "历"], ["統", "统"], ["現", "现"], ["當", "当"],
  ["畫", "画"], ["書", "书"], ["寫", "写"], ["讀", "读"], ["說", "说"], ["話", "话"],
  ["語", "语"], ["問", "问"], ["聽", "听"], ["見", "见"], ["觀", "观"], ["賞", "赏"],
  ["動", "动"], ["謠", "谣"], ["調", "调"], ["輕", "轻"], ["歲", "岁"], ["憶", "忆"],
  ["顛", "颠"], ["巔", "巅"], ["癒", "愈"], ["燒", "烧"], ["慶", "庆"], ["宮", "宫"],
  ["進", "进"], ["門", "门"], ["衛", "卫"], ["鄭", "郑"], ["張", "张"], ["蔡", "蔡"],
  ["韓", "韩"], ["羅", "罗"], ["趙", "赵"], ["吳", "吴"], ["周", "周"], ["林", "林"],
  ["呂", "吕"], ["賈", "贾"], ["魏", "魏"], ["蘇", "苏"], ["盧", "卢"], ["蔣", "蒋"],
  ["顏", "颜"], ["龐", "庞"], ["龔", "龚"], ["薩", "萨"], ["費", "费"], ["鬱", "郁"],
  ["漢", "汉"], ["滬", "沪"], ["魯", "鲁"], ["粵", "粤"], ["閩", "闽"], ["邊", "边"],
  ["峯", "峰"], ["衛", "卫"], ["賢", "贤"], ["誠", "诚"], ["恆", "恒"], ["啟", "启"],
  ["銘", "铭"], ["灝", "灏"], ["軒", "轩"], ["瑋", "玮"], ["駿", "骏"], ["鴻", "鸿"],
]);

function foldChinese(text) {
  let out = "";
  for (const ch of text) {
    out += TRAD_TO_SIMP.get(ch) || ch;
  }
  return out;
}

function normalizeKey(raw) {
  return foldChinese(String(raw || "").normalize("NFKC"))
    .toLowerCase()
    .replace(/[\s·•・\-—–_'"`()（）《》「」【】\[\],.!！?？:：/\\&+]+/g, "");
}

function hasCJK(text) {
  return /[\u3400-\u9fff]/.test(String(text || ""));
}

function hasLatin(text) {
  return /[A-Za-z]/.test(String(text || ""));
}

function pushUnique(list, raw) {
  const cleaned = String(raw || "")
    .replace(/^[-—·•\s]+|[-—·•\s]+$/g, "")
    .replace(/\s+/g, " ")
    .trim();
  if (cleaned.length < 2) return;
  if (!list.some(existing => normalizeKey(existing) === normalizeKey(cleaned))) {
    list.push(cleaned);
  }
}

const ARTIST_ALIASES = new Map([
  ["shqt", ["Shanghai Qiutian"]],
  ["上海秋天", ["Shanghai Qiutian"]],
  ["落日飞车", ["Sunset Rollercoaster"]],
  ["万能青年旅店", ["Omnipotent Youth Society"]],
  ["草东没有派对", ["No Party For Cao Dong"]],
  ["橘子海", ["Orange Ocean"]],
  ["傻子与白痴", ["Fool and Idiot"]],
  ["回春丹", ["Young Dan"]],
  ["五条人", ["Wutiaoren"]],
  ["新裤子", ["New Pants"]],
  ["痛仰", ["Miserable Faith"]],
  ["二手玫瑰", ["Second Hand Rose"]],
  ["法老", ["Pharaoh"]],
  ["黄丽玲", ["A-Lin"]],
  ["王嘉尔", ["Jackson Wang"]],
  ["米津玄师", ["Kenshi Yonezu"]],
  ["藤井风", ["Fujii Kaze"]],
  ["宇多田光", ["Hikaru Utada"]],
  ["滨崎步", ["Ayumi Hamasaki"]],
  ["中岛美嘉", ["Mika Nakashima"]],
  ["仓木麻衣", ["Mai Kuraki"]],
  ["西川贵教", ["Takanori Nishikawa", "T.M.Revolution"]],
  ["权志龙", ["G-DRAGON"]],
  ["金泰妍", ["TAEYEON"]],
  ["边伯贤", ["BAEKHYUN"]],
  ["初音未来", ["Hatsune Miku"]],
  ["维塔斯", ["Vitas"]],
  ["理查德克莱德曼", ["Richard Clayderman"]],
  ["狼爱丽丝", ["Wolf Alice"]],
  ["kino电影乐队", ["Кино"]],
  ["吕建忠", ["Tank Lu"]],
  ["tank吕建忠", ["Tank Lu"]],
  ["jonsteingard", ["Jonathan Steingard"]],
  ["乔恩斯坦格德", ["Jonathan Steingard"]],
]);

export function cleanQueryVariants(raw) {
  let trimmed = String(raw || "").trim();
  if (!trimmed) return [];

  // Strip promoter / tour / city noise prefixes and suffixes
  const stripped = trimmed
    .replace(/^New\s*Noise\s*呈现\s*/i, "")
    .replace(/^[^—\-]{2,8}[—\-]\s*(?=[A-Za-z0-9])/, "")
    .replace(/^(?:泰国|希腊|日本|韩国|美国|英国|德国|法国|俄罗斯|澳洲)?(?:后摇|重金属|金属|独立|爵士|民谣|摇滚)?乐队\s*/g, "")
    .replace(/^(?:美国|英国|日本|韩国|法国|德国|澳洲)(?=[A-Za-z0-9])/, "")
    .replace(/^｜+/, "")
    .replace(/｜+$/, "")
    .replace(/\s*\[[^\]]*\]\s*/g, " ")
    .replace(/\s*【[^】]*】\s*/g, " ")
    .replace(/\s*『[^』]*』\s*/g, " ")
    .replace(/\s+(?:china|shanghai|beijing|guangzhou|shenzhen|chengdu|hangzhou|xian|xi'an)$/i, "")
    .replace(/(?:上海|北京|广州|深圳|成都|杭州|南京|武汉|重庆|西安|长沙|青岛|苏州|厦门|天津|宁波)站?$/g, "")
    .replace(/\s+/g, " ")
    .trim();

  const variants = [];
  const aliasHits = ARTIST_ALIASES.get(normalizeKey(stripped)) || ARTIST_ALIASES.get(normalizeKey(trimmed)) || [];
  for (const alias of aliasHits) pushUnique(variants, alias);

  const withoutParens = stripped.replace(/\s*[（(][^()（）]*[)）]\s*/g, " ").replace(/\s+/g, " ").trim();
  const parenMatches = [...stripped.matchAll(/[（(]([^()（）]+)[)）]/g)].map(m => m[1].trim());

  // Prefer the cleaner Chinese or full English variant first
  if (withoutParens) pushUnique(variants, withoutParens);
  for (const inner of parenMatches) pushUnique(variants, inner);

  // Split mixed Latin + CJK strings such as "Jeff Bernat 杰夫•伯纳特", "HENRY刘宪华", "Huun Huur Tu恒哈图乐队"
  for (const base of [...variants, stripped]) {
    if (hasLatin(base) && hasCJK(base)) {
      const latinPart = base
        .replace(/[\u3400-\u9fff·•・，,。！？!?\s]+/g, " ")
        .trim();
      const cjkPart = base
        .replace(/[A-Za-z0-9.&'\-\s]+/g, " ")
        .trim();
      // Prefer CJK first when the credit starts with CJK (e.g. "虞书欣U&S 心迹" -> "虞书欣"),
      // and require at least 3 alphanumeric chars for Latin fragments so "U&S" never becomes "us".
      const latinOk = normalizeKey(latinPart).length >= 3;
      const cjkOk = normalizeKey(cjkPart).length >= 2;
      if (/^[\u3400-\u9fff]/.test(base)) {
        if (cjkOk) pushUnique(variants, cjkPart);
        if (latinOk) pushUnique(variants, latinPart);
      } else {
        if (latinOk) pushUnique(variants, latinPart);
        if (cjkOk) pushUnique(variants, cjkPart);
      }
    }
  }

  // Strip trailing "乐队" / "乐团" / "组合" as fallback variants
  for (const base of [...variants]) {
    const noBand = base.replace(/(?:乐队|樂隊|乐团|樂團|组合|組合)$/, "").trim();
    if (noBand && noBand !== base) pushUnique(variants, noBand);
    const baseAliases = ARTIST_ALIASES.get(normalizeKey(base)) || [];
    for (const alias of baseAliases) pushUnique(variants, alias);
  }

  pushUnique(variants, stripped);
  return variants;
}

function isNonMusicGroupName(name) {
  return /群星|多位|知名|乐团联合|交响|管弦乐|合唱团|民族乐团|爱乐|室内乐|重奏|儿童|话剧|歌剧|戏曲|脱口秀|音乐节|演唱会|专场|跨年|周年|惊极双|FANMEETING|生日场|经典金曲|动漫音乐|嘉年华|动感地带|声名大造|超级$|荔枝超级|魔力sir|美国艺人|爵士天后|潮流音雄|华语天后|港乐经典|致青春|精品舞蹈/i.test(
    String(name || "")
  );
}

function isUsableArtistPhoto(url) {
  if (typeof url !== "string" || !/^https:\/\/is\d+-ssl\.mzstatic\.com\/image\/thumb\//i.test(url)) {
    return false;
  }
  if (/apple-music|music-og|default/i.test(url)) return false;
  return true;
}

function upgradeArtworkUrl(url) {
  return url.replace(/\/\d+x\d+[^/.]*\.(jpg|jpeg|png|webp)(\?.*)?$/i, "/800x800cc.jpg");
}

function stripBandSuffix(norm) {
  return norm.replace(/(?:乐队|乐团|组合)$/, "");
}

function cjkOnlyKey(raw) {
  return normalizeKey(String(raw || "").replace(/[^\u3400-\u9fff]+/g, ""));
}

function latinOnlyKey(raw) {
  return normalizeKey(String(raw || "").replace(/[^A-Za-z0-9]+/g, ""));
}

function namesMatch(queryName, candidateName) {
  const q = normalizeKey(queryName);
  const c = normalizeKey(candidateName);
  if (!q || !c) return false;
  if (q === c) return true;

  // Match ignoring trailing 乐队/乐团/组合 when stem is >= 2 chars (e.g. 新裤子 <-> 新裤子乐队)
  const qStem = stripBandSuffix(q);
  const cStem = stripBandSuffix(c);
  if (qStem.length >= 2 && qStem === cStem) return true;

  // Match bilingual Apple Music names such as "Nicholas 张栋梁" / "JOLIN蔡依林" / "邱锋泽 Feng Ze"
  if (hasCJK(queryName) && !hasLatin(queryName) && hasCJK(candidateName) && hasLatin(candidateName)) {
    const cCjk = cjkOnlyKey(candidateName);
    if (stripBandSuffix(cCjk).length >= 2 && (cCjk === q || stripBandSuffix(cCjk) === qStem)) return true;
  }
  if (hasCJK(queryName) && hasLatin(queryName)) {
    const qCjk = cjkOnlyKey(queryName);
    const qLat = latinOnlyKey(queryName);
    if (stripBandSuffix(qCjk).length >= 2 && (qCjk === c || stripBandSuffix(qCjk) === cStem)) return true;
    if (qLat.length >= 3 && qLat === c) return true;
  }
  return false;
}

async function fetchJsonWithTimeout(url, options = {}, timeoutMs = 6000) {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), timeoutMs);
  try {
    const res = await fetch(url, { ...options, signal: controller.signal });
    const status = res.status;
    if (!res.ok) return { status, data: null };
    const data = await res.json();
    return { status, data };
  } finally {
    clearTimeout(timer);
  }
}

async function fetchTextWithTimeout(url, options = {}, timeoutMs = 6000) {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), timeoutMs);
  try {
    const res = await fetch(url, { ...options, signal: controller.signal });
    if (!res.ok) return { ok: false, url: res.url || url, text: "" };
    const text = await res.text();
    return { ok: true, url: res.url || url, text };
  } finally {
    clearTimeout(timer);
  }
}

let lastItunesCallAt = 0;
async function fetchItunesJson(searchUrl) {
  for (let attempt = 0; attempt < 3; attempt++) {
    try {
      const waitMs = Math.max(0, lastItunesCallAt + 180 - Date.now());
      if (waitMs > 0) await new Promise(r => setTimeout(r, waitMs));
      lastItunesCallAt = Date.now();

      const { status, data } = await fetchJsonWithTimeout(
        searchUrl,
        { headers: { Accept: "application/json" } },
        6000
      );
      if (status === 429 || status === 403) {
        await new Promise(r => setTimeout(r, 2000 * (attempt + 1)));
        continue;
      }
      return data;
    } catch {
      if (attempt === 2) return null;
      await new Promise(r => setTimeout(r, 500));
    }
  }
  return null;
}

function extractPortraitFromHtml(html, artistId) {
  // Prefer JSON-LD MusicGroup image (canonical square artist portrait)
  const ldMatches = html.matchAll(/<script\b[^>]*type=["']application\/ld\+json["'][^>]*>([\s\S]*?)<\/script>/gi);
  for (const m of ldMatches) {
    try {
      const parsed = JSON.parse(m[1]);
      if (
        parsed?.["@type"] === "MusicGroup" &&
        (!artistId || String(parsed?.url || "").includes(`/${artistId}`)) &&
        isUsableArtistPhoto(parsed?.image)
      ) {
        return upgradeArtworkUrl(parsed.image);
      }
    } catch {}
  }

  const ogMatch =
    html.match(/<meta\s+property=["']og:image["']\s+content=["']([^"']+)["']/i) ||
    html.match(/<meta\s+content=["']([^"']+)["']\s+property=["']og:image["']/i);
  if (ogMatch && isUsableArtistPhoto(ogMatch[1])) {
    return upgradeArtworkUrl(ogMatch[1]);
  }
  return null;
}

async function fetchArtistPortraitPage(artistId, artistLinkUrl) {
  const headers = {
    "User-Agent":
      "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15",
    "Accept-Language": "zh-CN,zh;q=0.9,en;q=0.8",
  };
  const cnUrl = `https://music.apple.com/cn/artist/${artistId}`;
  const urlsToTry = [cnUrl];
  if (artistLinkUrl && !artistLinkUrl.includes("/cn/artist/")) {
    urlsToTry.push(artistLinkUrl);
  }

  const tried = new Set();
  for (const url of urlsToTry) {
    if (tried.has(url)) continue;
    tried.add(url);
    try {
      const res = await fetchTextWithTimeout(url, { headers }, 6000);
      if (!res.ok) continue;
      const finalUrl = res.url || url;
      if (!finalUrl.includes(`/${artistId}`)) {
        const storeMatch = finalUrl.match(/^https:\/\/music\.apple\.com\/([a-z]{2})\//i);
        if (storeMatch) {
          const localized = `https://music.apple.com/${storeMatch[1].toLowerCase()}/artist/${artistId}`;
          if (!tried.has(localized)) {
            tried.add(localized);
            const retryRes = await fetchTextWithTimeout(localized, { headers }, 6000);
            if (retryRes.ok && (retryRes.url || "").includes(`/${artistId}`)) {
              const photo = extractPortraitFromHtml(retryRes.text, artistId);
              if (photo) return photo;
            }
          }
        }
        continue;
      }
      const photo = extractPortraitFromHtml(res.text, artistId);
      if (photo) return photo;
    } catch {}
  }
  return null;
}

function isOfficialPortraitPath(url) {
  return /\/(?:AMCArtistImages|Features)\d*\//i.test(String(url || ""));
}

function selectCandidates(variant, results) {
  const exactMatches = results.filter(r => namesMatch(variant, r.artistName));
  exactMatches.sort((a, b) => Number(isOfficialPortraitPath(b.photoURL)) - Number(isOfficialPortraitPath(a.photoURL)));
  return exactMatches.slice(0, 3);
}

function materializeArtworkTemplate(tpl) {
  if (typeof tpl !== "string") return null;
  const filled = tpl
    .replace(/\{w\}/g, "800")
    .replace(/\{h\}/g, "800")
    .replace(/\{f\}/g, "jpg")
    .replace(/\/800x800[a-z]*\.jpg$/i, "/800x800cc.jpg");
  return isUsableArtistPhoto(filled) ? filled : null;
}

function extractArtistsFromSearchHtml(html) {
  const m = html.match(/<script[^>]*id=["']serialized-server-data["'][^>]*>([\s\S]*?)<\/script>/i);
  if (!m) return [];
  let data;
  try {
    data = JSON.parse(m[1]);
  } catch {
    return [];
  }
  const seen = new Set();
  const artists = [];
  function walk(node) {
    if (!node || typeof node !== "object") return;
    if (Array.isArray(node)) {
      for (const item of node) walk(item);
      return;
    }
    const cd = node.contentDescriptor;
    if (cd?.kind === "artist") {
      const id =
        String(cd.identifiers?.storeAdamID || "").trim() ||
        String(cd.url || "").match(/\/artist\/[^/]+\/(\d+)/)?.[1] ||
        "";
      const title =
        (typeof node.title === "string" && node.title.trim()) ||
        (typeof node.titleLinks?.[0]?.title === "string" && node.titleLinks[0].title.trim()) ||
        "";
      const tpl = node.artwork?.dictionary?.url || node.heroArtwork?.dictionary?.url || "";
      const photoURL = materializeArtworkTemplate(tpl);
      if (id && title && photoURL && !seen.has(id)) {
        seen.add(id);
        artists.push({ artistId: id, artistName: title, photoURL });
      }
    }
    for (const value of Object.values(node)) walk(value);
  }
  walk(data);
  return artists;
}

async function searchAppleMusicWeb(variant, storefront = "cn") {
  const url = `https://music.apple.com/${storefront}/search?term=${encodeURIComponent(variant)}`;
  const headers = {
    "User-Agent":
      "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15",
    "Accept-Language": "zh-CN,zh;q=0.9,en;q=0.8",
  };
  try {
    const res = await fetchTextWithTimeout(url, { headers }, 8000);
    if (!res.ok || !res.text) return [];
    return extractArtistsFromSearchHtml(res.text);
  } catch {
    return [];
  }
}

export async function lookupAppleMusicArtist(rawName) {
  if (isNonMusicGroupName(rawName)) return null;
  const variants = cleanQueryVariants(rawName).slice(0, 3);
  if (variants.length === 0) return null;

  for (const variant of variants) {
    if (isNonMusicGroupName(variant)) continue;
    const webResults = await searchAppleMusicWeb(variant, "cn");
    if (webResults.length > 0) {
      const candidates = selectCandidates(variant, webResults);
      for (const matched of candidates) {
        if (matched?.photoURL) {
          if (!namesMatch(variant, matched.artistName)) {
            console.log(`  [non-exact] ${rawName} (${variant}) -> ${matched.artistName} (${matched.artistId})`);
          }
          return {
            artistId: String(matched.artistId),
            artistName: matched.artistName,
            photoURL: matched.photoURL,
            source: "apple-music-cn",
          };
        }
      }
    }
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

async function loadAllOfficialShows() {
  let crawled = [];
  try {
    const raw = JSON.parse(await fs.readFile(CRAWLED_PATH, "utf8"));
    if (Array.isArray(raw?.shows)) crawled = raw.shows;
  } catch {}
  return [...GOV_APPROVED_SHOWS, ...crawled];
}

export async function syncArtistArtworkCache({ force = false, retryNull = false, concurrency = 6 } = {}) {
  const cache = force ? {} : await loadArtistArtworkCache();
  const allShows = await loadAllOfficialShows();
  const names = [];
  const seen = new Set();

  for (const show of allShows) {
    const isFestival = show.eventCategory === "festival" || /音乐节/.test(String(show.name || ""));
    const limit = isFestival ? 0 : 2;
    for (const artist of (show.artists || []).slice(0, limit)) {
      const name = artist?.name?.trim();
      if (name && !seen.has(name)) {
        seen.add(name);
        names.push(name);
      }
    }
  }

  const todo = names.filter(name => !(name in cache) || (retryNull && !cache[name]));
  console.log(`Checking ${todo.length} catalog artists (${names.length} total unique)...`);
  let idx = 0;
  let done = 0;
  let hits = 0;

  let saveChain = Promise.resolve();
  async function saveCache() {
    const sorted = Object.fromEntries(Object.keys(cache).sort().map(k => [k, cache[k]]));
    const snapshot = JSON.stringify(sorted, null, 2) + "\n";
    saveChain = saveChain.then(() => fs.writeFile(CACHE_PATH, snapshot, "utf8"));
    await saveChain;
    return sorted;
  }

  async function worker() {
    while (idx < todo.length) {
      const current = todo[idx++];
      const found = await lookupAppleMusicArtist(current);
      cache[current] = found;
      if (found) hits++;
      done++;
      if (done % 25 === 0 || done === todo.length) {
        console.log(`  progress: ${done}/${todo.length} (hits: ${hits})`);
        await saveCache();
      }
    }
  }

  await Promise.all(Array.from({ length: Math.min(concurrency, Math.max(1, todo.length)) }, worker));

  const sorted = await saveCache();
  const covered = names.filter(n => sorted[n]?.photoURL).length;
  console.log(
    `Artist artwork cache updated: ${covered}/${names.length} catalog artists have Apple Music portraits (newly fetched: ${hits}/${todo.length}).`
  );
  return sorted;
}

const isMain = process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url);
if (isMain) {
  await syncArtistArtworkCache({
    force: process.argv.includes("--force"),
    retryNull: process.argv.includes("--retry-null"),
  });
}

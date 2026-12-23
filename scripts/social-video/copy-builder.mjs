// Generates link-free Xiaohongshu video copy (<= 20 weighted units title + authentic live-fan body
// + pinned first comment) and Weibo video copy for a ShowStart concert showcased in BeforeShow.

export function xhsTitleUnits(text) {
  let units = 0;
  for (const ch of String(text || "")) {
    units += ch.charCodeAt(0) <= 0x7f ? 0.5 : 1;
  }
  return units;
}

export function truncateXhsTitle(text, maxUnits = 20) {
  let out = "";
  let units = 0;
  for (const ch of String(text || "").trim()) {
    const w = ch.charCodeAt(0) <= 0x7f ? 0.5 : 1;
    if (units + w > maxUnits) break;
    out += ch;
    units += w;
  }
  return out.trim();
}

function formatCnDate(dateStr) {
  const m = String(dateStr || "").match(/^(\d{4})-(\d{2})-(\d{2})$/);
  if (!m) return dateStr || "";
  return `${Number(m[2])}月${Number(m[3])}日`;
}

function cleanArtistHeadline(show) {
  const first = show.artists?.[0]?.name?.trim();
  if (first) return first;
  return String(show.title || "")
    .replace(/【[^】]*】/g, "")
    .replace(/202\d.*$/, "")
    .trim()
    .slice(0, 10);
}

function cleanVenueShort(venueName) {
  return String(venueName || "")
    .replace(/\s*\([^)]*\)\s*/g, "")
    .replace(/\s*（[^）]*）\s*/g, "")
    .trim();
}

function formatCnWeekday(dateStr) {
  const m = String(dateStr || "").match(/^(\d{4})-(\d{2})-(\d{2})$/);
  if (!m) return "";
  const dt = new Date(Date.UTC(Number(m[1]), Number(m[2]) - 1, Number(m[3])));
  const names = ["周日", "周一", "周二", "周三", "周四", "周五", "周六"];
  return names[dt.getUTCDay()] || "";
}

function daysUntilShow(dateStr, now = new Date()) {
  const m = String(dateStr || "").match(/^(\d{4})-(\d{2})-(\d{2})$/);
  if (!m) return null;
  const cnNow = new Date(now.getTime() + 8 * 3600 * 1000);
  const todayUtc = Date.UTC(cnNow.getUTCFullYear(), cnNow.getUTCMonth(), cnNow.getUTCDate());
  const targetUtc = Date.UTC(Number(m[1]), Number(m[2]) - 1, Number(m[3]));
  return Math.round((targetUtc - todayUtc) / 86400000);
}

export const SLIDE_VARIANTS = ["year-end-archive", "widget-home", "memory-film"];

export function normalizeSlideVariant(variant) {
  return SLIDE_VARIANTS.includes(variant) ? variant : "year-end-archive";
}

function buildXhsSlidesTitle(show, variant = "year-end-archive") {
  const artist = cleanArtistHeadline(show);
  const city = show.city || "";
  const weekday = formatCnWeekday(show.date);
  const year = String(show.date || "").slice(0, 4) || "2026";
  const candidates =
    variant === "year-end-archive"
      ? [
          `${city}看${artist}行前攻略｜顺手攒${year}年票`,
          `去${city}看${artist}必存｜场馆+歌单+年终归档`,
          `${artist}${city}站行前手册｜听歌+年度海报`,
          `${city}看${artist}行前攻略｜场馆+必听预习`,
          `${weekday}${city}看${artist}｜行前攻略+歌单预习`,
        ]
      : variant === "widget-home"
        ? [
            `${city}看${artist}行前攻略｜场馆+桌面倒计时`,
            `去${city}看${artist}必存｜路线+必听预习`,
            `${artist}${city}站行前手册｜听歌+入场清单`,
            `${weekday}${city}看${artist}｜行前攻略+歌单预习`,
            `${city}看${artist}前必看｜专辑预习+入场清单`,
          ]
        : [
            `${city}看${artist}行前攻略｜场馆+记忆胶卷`,
            `去${city}看${artist}必存｜6页行前全攻略`,
            `${artist}${city}站行前手册｜听歌+散场留档`,
            `${weekday}${city}看${artist}｜行前攻略+歌单预习`,
            `${city}看${artist}前必看｜专辑预习+入场清单`,
          ];
  const seed = Number(String(show.activityId || "0").replace(/\D/g, "")) || 0;
  for (let i = 0; i < candidates.length; i++) {
    const pick = candidates[(seed + i) % candidates.length];
    if (xhsTitleUnits(pick) <= 20) return pick;
  }
  return truncateXhsTitle(`${city}看${artist}行前攻略｜听歌+入场`, 20);
}

export function generateShowStartSlidesCopy({
  show,
  albums,
  transitSummary = null,
  variant = "year-end-archive",
  now = new Date(),
}) {
  const resolvedVariant = normalizeSlideVariant(variant);
  const artist = cleanArtistHeadline(show);
  const city = show.city || "同城";
  const cnDate = formatCnDate(show.date);
  const weekday = formatCnWeekday(show.date);
  const venue = cleanVenueShort(show.venueName);
  const title = buildXhsSlidesTitle(show, resolvedVariant);
  const days = daysUntilShow(show.date, now);
  const countdownText =
    days === null ? "即将开演" : days <= 0 ? "就在今天开演" : days === 1 ? "明天就要开演" : `距离开演只剩 ${days} 天`;
  const recapYear = String(show.date || "").slice(0, 4) === "2027" ? "2026" : String(show.date || "").slice(0, 4) || "2026";

  const cleanAlbums = (albums || [])
    .map(a => String(a.title || "").replace(/\s*-\s*(Single|EP)$/i, "").trim())
    .filter(Boolean);
  const uniqueAlbums = [...new Set(cleanAlbums)];
  const albumSample = uniqueAlbums
    .slice(0, 3)
    .map(name => `《${name}》`)
    .join("、");

  const sampleTracks = (albums || [])
    .flatMap(a => (Array.isArray(a.trackTitles) ? a.trackTitles : []))
    .filter(Boolean);
  const uniqueTracks = [...new Set(sampleTracks)].slice(0, 3);
  const trackQuestion =
    uniqueTracks.length >= 2
      ? `${uniqueTracks.map(t => `《${t}》`).join("、")}里你最想在现场听到哪一首？`
      : `你最想在现场听到${artist}唱哪一首？`;

  const dateLine = `${cnDate}${weekday ? `（${weekday}）` : ""}${show.startTime ? ` ${show.startTime}` : ""}｜${show.title}`;
  const venueLine = venue
    ? `📍 ${venue}${show.venueAddress ? `（${show.venueAddress}）` : ""}`
    : null;
  const transitBullet = transitSummary
    ? `🚇 P2 场馆与交通：${transitSummary}`
    : `🚇 P2 场馆与到场：${venue || `${city}现场`}准确地址、提前入场建议与散场错峰提示一图理好，赶场直接照着走`;

  const variantP4P6 =
    resolvedVariant === "year-end-archive"
      ? [
          `✨ P4 散场归档：平时看现场习惯在「开场前」里随手归档，艺人会连成星空、常去的场馆会亮起霓虹招牌，年底翻「回忆册」特别上头`,
          `✅ P5 入场清单：提前 45–60 分钟到场核验、备好证件与电子票、轻装出行与散场错峰都整理好了`,
          `🎞️ P6 ${recapYear}年终总结：年底看完这场顺手就能把这一年看过的现场出一张「${recapYear} 胶片海报」或「${recapYear} 现场年票」留档`,
        ]
      : resolvedVariant === "widget-home"
        ? [
            `📱 P4 开场前小组件：买完票最喜欢把这场放进「开场前」的桌面/锁屏倒计时小组件里每天升温，当天点开首页直接看场馆路线、演出时段天气和一键提亮票码`,
            `✅ P5 入场清单：提前 45–60 分钟到场核验、备好证件与电子票、轻装出行与散场错峰都整理好了`,
            `🎲 P6 挑歌进入状态：首页点开「帮我挑一张」把 ${albums.length} 张封面抛起来随机抓一张开听，比干刷歌单更有等开演的仪式感`,
          ]
        : [
            `🎞️ P4 记忆碎片胶卷：不想让这晚的照片视频散在几千张相册里，习惯用「开场前」按「开场前 / 现场 / 散场后」自动落成一整晚的齿孔胶卷，散场熄灯再写一句心情`,
            `✅ P5 入场清单：提前 45–60 分钟到场核验、备好证件与电子票、轻装出行与散场错峰都整理好了`,
            `🗓️ P6 足迹海报墙：散场后自动归档进「足迹 · 全部现场」，每看一场解锁一张编号数字唱片，攒成自己的年度海报墙`,
          ];

  const closingQuestion =
    resolvedVariant === "year-end-archive"
      ? `准备去${city}看${artist}的朋友，${trackQuestion}顺便问问大家今年一共看了几场现场？评论区蹲同场搭子👇`
      : `准备去${city}看${artist}的朋友，${trackQuestion}评论区蹲同场搭子👇`;

  const extraTag =
    resolvedVariant === "year-end-archive"
      ? "#演出年终总结"
      : resolvedVariant === "widget-home"
        ? "#桌面小组件"
        : "#演唱会记录";

  const xhsBody = [
    dateLine,
    venueLine,
    "",
    `准备去${city}站的朋友，${countdownText}！把场馆定位、开演前必听专辑和入场防踩坑整理成了 6 页行前手册，建议直接存图备用👇`,
    "",
    transitBullet,
    `💿 P3 核心专辑预习：把${artist}的 ${albumSample || "代表专辑"} 等 ${albums.length} 张发行理了一遍，开演前每天通勤重温一张，前奏一响就能跟上合唱`,
    ...variantP4P6,
    "",
    closingQuestion,
    "",
    `#${artist.replace(/\s+/g, "")} #${city}演出 #${city}Livehouse #看演出攻略 ${extraTag} #音乐现场 #开场前`,
  ]
    .filter(line => line !== null)
    .join("\n");

  const pinnedComment =
    resolvedVariant === "year-end-archive"
      ? `问图里 2026 年度胶片、现场年票和存档房间工具的朋友：iOS 在 App Store 搜「开场前」（BeforeShow），支持直接解析秀动链接把这场现场加进去，散场后自动归档生成～`
      : resolvedVariant === "widget-home"
        ? `问图里桌面倒计时小组件、首页路线和听歌工具的朋友：iOS 在 App Store 搜「开场前」（BeforeShow），支持直接解析秀动链接把这场现场加进去～`
        : `问图里三段齿孔胶卷记忆碎片、散场卡和海报墙工具的朋友：iOS 在 App Store 搜「开场前」（BeforeShow），支持直接解析秀动链接把这场现场加进去～`;

  const weiboHighlight =
    resolvedVariant === "year-end-archive"
      ? `🎞️ 散场后自动归档进《开场前》足迹房间（艺人星空 / 霓虹场馆 / 回忆册），顺手生成「${recapYear} 年度胶片」与「${recapYear} 现场年票」`
      : resolvedVariant === "widget-home"
        ? `📱 在《开场前》把倒计时放上桌面/锁屏小组件，演出当天首页一站看场馆路线、逐小时天气与亮票码`
        : `🎞️ 用《开场前》把整晚照片和心情自动落进「开场前 / 现场 / 散场后」齿孔胶卷，散场熄灯生成专属散场卡并归档进足迹海报墙`;

  const weiboText = [
    `#${artist.replace(/\s+/g, "")}# #${city}演出# #开场前BeforeShow#`,
    `${cnDate}${weekday ? `（${weekday}）` : ""}${show.startTime ? ` ${show.startTime}` : ""} ${city} · ${show.title}${venue ? `（${venue}）` : ""}`,
    "",
    `整理了一套 6 页《${city}站行前手册》给准备去看现场的朋友存图备用：`,
    transitSummary ? `🚇 ${transitSummary}` : `📍 ${venue || `${city}现场`}${show.venueAddress ? ` · ${show.venueAddress}` : ""} 场馆定位与到场时间线`,
    `💿 ${albumSample || `${artist}代表专辑`} 等 ${albums.length} 张专辑/单曲开演前预习清单`,
    `✅ 入场核验、穿搭轻装与散场错峰 Checklist`,
    weiboHighlight,
    "",
    `iOS App Store 搜「开场前」或了解详情：https://beforeshow.doublewaterapps.com`,
  ]
    .filter(line => line !== null)
    .join("\n");

  return {
    variant: resolvedVariant,
    title,
    titleUnits: xhsTitleUnits(title),
    xhsBody,
    pinnedComment,
    weiboText,
  };
}

function buildXhsTitle(show) {
  const artist = cleanArtistHeadline(show);
  const city = show.city || "";
  const candidates = [
    `去听${artist}${city}场前，先把专辑抛一遍`,
    `${artist}${city}站开演前，这样预习太爽了`,
    `看${artist}${city}现场前，听歌顺便攒足迹`,
    `${city}看${artist}前，先把歌单和足迹安排上`,
    `${artist}${city}现场倒计时，冲天抛洒挑一张`,
  ];
  // Rotate title templates deterministically by activityId so consecutive notes stay fresh.
  const seed = Number(String(show.activityId || "0").replace(/\D/g, "")) || 0;
  for (let i = 0; i < candidates.length; i++) {
    const pick = candidates[(seed + i) % candidates.length];
    if (xhsTitleUnits(pick) <= 20) return pick;
  }
  return truncateXhsTitle(`${artist}${city}现场前，挑一张预习`, 20);
}

export function generateShowStartVideoCopy({ show, albums, previewSong }) {
  const artist = cleanArtistHeadline(show);
  const city = show.city || "同城";
  const cnDate = formatCnDate(show.date);
  const venue = cleanVenueShort(show.venueName);
  const title = buildXhsTitle(show);

  const albumSample = albums
    .slice(0, 3)
    .map(a => `《${a.title.replace(/\s*-\s*(Single|EP)$/i, "")}》`)
    .join("、");

  const xhsBody = [
    `${cnDate} ${city}｜${show.title}`,
    venue ? `📍 ${venue}${show.startTime ? ` · ${show.startTime} 开演` : ""}` : null,
    "",
    `每次买完票到进场前这段时间，最上头的就是提前把乐队的专辑重新刷一遍。`,
    `把这场加进「开场前」之后：`,
    `🎧 听歌「挑一张」选了「冲天抛洒」样式，${artist}的 ${albums.length} 张专辑封面（${albumSample}…）直接满屏抛起来，按住停一秒就能抓一张开听，比干刷歌单有仪式感太多`,
    `⏳ 首页直接看到这场倒计时和场馆信息，开演前每天看一眼都在升温`,
    `🗓️ 散场后收进「足迹 · 全部现场」，一年看过的每一场海报墙全留在这里，回头翻的时候真的很有成就感`,
    "",
    `准备去${city}看${artist}的朋友，你最想在现场听到哪一首？评论区蹲同场搭子👇`,
    "",
    `#${artist.replace(/\s+/g, "")} #${city}演出 #${city}Livehouse #看演出日常 #演唱会记录 #音乐现场 #开场前`,
  ]
    .filter(line => line !== null)
    .join("\n");

  const pinnedComment = `视频里用的 iOS 小工具在 App Store 搜「开场前」（BeforeShow），秀动链接粘贴就能直接导入这场演出的倒计时和听歌预习～`;

  const weiboText = [
    `#${artist.replace(/\s+/g, "")}# #${city}演出# #开场前BeforeShow#`,
    `${cnDate} ${city} · ${show.title}${venue ? `（${venue}）` : ""}`,
    `开演前用《开场前》把 ${artist} 的专辑铺满屏幕「冲天抛洒」挑一张预习，首页看倒计时，散场再把每一场收进「足迹 · 全部现场」海报墙留档。`,
    previewSong?.title ? `🎵 视频 BGM：${artist}《${previewSong.title}》` : null,
    `iOS App Store 搜「开场前」或了解详情：https://beforeshow.doublewaterapps.com`,
  ]
    .filter(Boolean)
    .join("\n");

  return {
    title,
    titleUnits: xhsTitleUnits(title),
    xhsBody,
    pinnedComment,
    weiboText,
  };
}

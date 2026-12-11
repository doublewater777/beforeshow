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

function buildXhsSlidesTitle(show) {
  const artist = cleanArtistHeadline(show);
  const city = show.city || "";
  const weekday = formatCnWeekday(show.date);
  const candidates = [
    `${city}看${artist}行前攻略｜场馆+必听预习`,
    `${weekday}${city}看${artist}｜行前攻略+歌单预习`,
    `${artist}${city}站行前手册｜听歌+入场清单`,
    `去${city}看${artist}必存｜6页行前全攻略`,
    `${city}看${artist}前必看｜专辑预习+入场清单`,
  ];
  const seed = Number(String(show.activityId || "0").replace(/\D/g, "")) || 0;
  for (let i = 0; i < candidates.length; i++) {
    const pick = candidates[(seed + i) % candidates.length];
    if (xhsTitleUnits(pick) <= 20) return pick;
  }
  return truncateXhsTitle(`${city}看${artist}行前攻略｜听歌+入场`, 20);
}

export function generateShowStartSlidesCopy({ show, albums, transitSummary = null, now = new Date() }) {
  const artist = cleanArtistHeadline(show);
  const city = show.city || "同城";
  const cnDate = formatCnDate(show.date);
  const weekday = formatCnWeekday(show.date);
  const venue = cleanVenueShort(show.venueName);
  const title = buildXhsSlidesTitle(show);
  const days = daysUntilShow(show.date, now);
  const countdownText =
    days === null ? "即将开演" : days <= 0 ? "就在今天开演" : days === 1 ? "明天就要开演" : `距离开演只剩 ${days} 天`;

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
    ? `🚇 P2 交通与定位：${transitSummary}`
    : `🚇 P2 场馆与时间：${venue || `${city}现场`}具体地址、开演时长与入场动线一图整理好，下班/赶场直接照着走`;

  const xhsBody = [
    dateLine,
    venueLine,
    "",
    `准备去${city}站的朋友，${countdownText}！把场馆定位、开演前必刷专辑和入场防踩坑清单整理成了 6 页行前手册，建议直接存图备用👇`,
    "",
    transitBullet,
    `💿 P3-P4 听歌预习：把${artist}的 ${albumSample || "代表专辑"} 等 ${albums.length} 张发行封面和代表曲目理了一遍；开演前每天在「开场前」用「冲天抛洒」随机抓一张专辑开听，比干刷歌单更有等开演的仪式感`,
    `✅ P5 入场清单：提前 45–60 分钟到场核验安检、进场前先备好证件和电子票、轻装出行与散场错峰提示都列好了`,
    `🗓️ P6 倒计时&足迹：开演前每天看倒计时升温，散场后收进「足迹 · 全部现场」攒成自己的年度海报墙`,
    "",
    `准备去${city}看${artist}的朋友，${trackQuestion}评论区蹲同场搭子👇`,
    "",
    `#${artist.replace(/\s+/g, "")} #${city}演出 #${city}Livehouse #看演出攻略 #演出行前准备 #音乐现场 #开场前`,
  ]
    .filter(line => line !== null)
    .join("\n");

  const pinnedComment = `图里用来看倒计时、冲天抛洒挑歌和攒足迹海报墙的 iOS 小工具在 App Store 搜「开场前」（BeforeShow），粘贴秀动链接就能自动导入这场演出的全部信息～`;

  const weiboText = [
    `#${artist.replace(/\s+/g, "")}# #${city}演出# #开场前BeforeShow#`,
    `${cnDate}${weekday ? `（${weekday}）` : ""}${show.startTime ? ` ${show.startTime}` : ""} ${city} · ${show.title}${venue ? `（${venue}）` : ""}`,
    "",
    `整理了一套 6 页《${city}站行前手册》给准备去看现场的朋友存图备用：`,
    transitSummary ? `🚇 ${transitSummary}` : `📍 ${venue || `${city}现场`}${show.venueAddress ? ` · ${show.venueAddress}` : ""} 场馆定位与到场时间线`,
    `💿 ${albumSample || `${artist}代表专辑`} 等 ${albums.length} 张专辑/单曲开演前预习清单`,
    `✅ 入场核验、穿搭轻装与散场错峰 Checklist`,
    `🗓️ 用《开场前》提前倒计时、「冲天抛洒」抓一张专辑开听，散场再把每一场收进「足迹 · 全部现场」海报墙留档`,
    "",
    `iOS App Store 搜「开场前」或了解详情：https://beforeshow.doublewaterapps.com`,
  ]
    .filter(line => line !== null)
    .join("\n");

  return {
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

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

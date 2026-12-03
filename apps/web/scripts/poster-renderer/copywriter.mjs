import { encodeApprovedShowShareUrl } from "./shareLink.mjs";
import { formatDateRange, formatDisplaySongTitle, formatVenueDisplay, selectFeaturedSongs } from "./template.mjs";

const XHS_TITLE_MAX_UNITS = 20;

export function xhsTitleUnits(str) {
  let units = 0;
  for (const ch of String(str || "")) {
    units += /^[\x20-\x7E]$/.test(ch) ? 0.5 : 1;
  }
  return Math.ceil(units);
}

function clipTitle(raw, maxUnits = XHS_TITLE_MAX_UNITS) {
  const clean = String(raw || "").replace(/\s+/g, " ").trim();
  if (xhsTitleUnits(clean) <= maxUnits) return clean;
  let out = "";
  let units = 0;
  for (const ch of clean) {
    const w = /^[\x20-\x7E]$/.test(ch) ? 0.5 : 1;
    if (units + w > maxUnits) break;
    out += ch;
    units += w;
  }
  return out.trim();
}

export function generateSocialCopyPack(show) {
  const shareUrl = show.shareUrl && show.shareUrl.startsWith("https://")
    ? show.shareUrl
    : encodeApprovedShowShareUrl(show);

  const city = String(show.city || "").trim();
  const isAmendment = show.approvalType === "amendment";
  const isFestival = show.eventCategory === "festival" || (show.artists?.length ?? 0) >= 3;
  const primaryArtist = show.artists?.[0]?.name?.trim() || show.name;
  const totalSongs = Array.isArray(show.setlist) ? show.setlist.length : 0;
  const addedSongs = (show.setlist || []).filter(s => s.isNewlyAdded);
  const dateText = formatDateRange(show);
  const venueText = formatVenueDisplay(show);

  // 1. Three Xiaohongshu Title Candidates (<= 20 XHS weighted units, ASCII = 0.5)
  let titles = [];
  if (isAmendment && addedSongs.length > 0) {
    titles = [
      clipTitle(`${primaryArtist}${city}站批文变更！加歌${addedSongs.length}首🔥`),
      clipTitle(`${city}过审实锤！${primaryArtist}${totalSongs}首全歌单`),
      clipTitle(`去${primaryArtist}${city}站的先存！新增${addedSongs.length}首歌`),
    ];
  } else if (isFestival) {
    const shortFest = String(show.name || "").replace(/^\d{4}\s*/, "").replace(/音乐节$/, "").trim();
    const headliner = show.artists?.[0]?.name || "";
    titles = [
      clipTitle(`${shortFest}音乐节过审！首批${show.artists?.length || ""}组阵容`),
      clipTitle(`${city}五一有救了！${headliner}等过审🔥`),
      clipTitle(`${shortFest}批文出炉！阵容歌单速存`),
    ];
  } else {
    titles = [
      clipTitle(`${primaryArtist}${city}站过审！${totalSongs}首全歌单`),
      clipTitle(`${city}批文实锤！${primaryArtist}报批歌单公开`),
      clipTitle(`抢票前先存！${primaryArtist}${city}站预习歌单`),
    ];
  }

  // 2. Xiaohongshu Body (zero external URLs / zero hard-sell words to avoid throttling)
  const featured = selectFeaturedSongs(show.setlist || [], 8);
  const highlightLines = isFestival
    ? (show.artists || []).map(a => `・${a.name}${a.tier === "headliner" ? "（压轴阵容）" : ""}`).join("\n")
    : featured.map(s => `・《${formatDisplaySongTitle(s)}》${s.isNewlyAdded ? "（本次新增！）" : ""}`).join("\n");

  const xhsIntro = isAmendment
    ? `蹲${primaryArtist}${city}站的朋友注意！最新文旅变更批文刚刚公示：${show.amendmentSummary || `新增 ${addedSongs.length} 首报批曲目`}，全场报批曲目扩充到 ${totalSongs} 首！`
    : isFestival
      ? `${show.name} 正式拿到文旅审批批文啦！首批共 ${show.artists?.length || 0} 组参演乐队/艺人及代表报批曲目已公示：`
      : `${primaryArtist}${city}站正式拿到文旅准予许可批文！整场 ${totalSongs} 首官方报批曲目单全部公开：`;

  const xhsTags = [
    "#演唱会批文",
    city ? `#${city}演唱会` : "#近期演出",
    isFestival ? `#${String(show.name).replace(/\s+/g, "")}` : `#${primaryArtist.replace(/\s+/g, "")}`,
    isFestival ? "#音乐节阵容" : "#演唱会歌单",
    "#看演出前先预习",
    "#开场前",
  ];

  const xhsBody = [
    xhsIntro,
    "",
    `📅 演出时间：${dateText}`,
    `📍 审批场馆：${venueText}${show.venueAddress ? `（${show.venueAddress}）` : ""}`,
    `📄 审批文号：${show.approvalSourcePlatform || "文旅部门"} · ${show.approvalNo || "近期公示"}`,
    "",
    isFestival ? "🎸 本批过审阵容划重点：" : "🎵 本场划重点曲目：",
    highlightLines,
    "",
    totalSongs > 0
      ? `完整 ${totalSongs} 首报批歌单已经按每页 15 首整理在图 2-${1 + Math.ceil(totalSongs / 15)} 啦，左滑可以直接存图当手账打勾预习！（注：报批歌单为审批曲目库，现场实际演唱顺序与安可以当晚为准）`
      : "后续有新批次加歌或排期变动会第一时间更新！",
    "",
    `你们最想在现场听到哪一首？评论区蹲同场搭子！`,
    "",
    xhsTags.join(" "),
  ].join("\n");

  // 3. Xiaohongshu Pinned Self-Comment (safe organic conversion hook)
  const xhsPinnedComment = isFestival
    ? `想把这场音乐节放进手机锁屏倒计时、或者提前试听各乐队报批代表曲目的朋友，去 App Store 搜「开场前」就能一键领同款日程和歌单啦～`
    : `想免绑会员提前试听这 ${totalSongs} 首报批歌单、顺便设个演出锁屏倒计时的朋友，去 App Store 搜「开场前」就能直接领本场同款预习歌单啦 ✨`;

  // 4. Weibo Copy (supports direct shareUrl card)
  const weiboTopic = isFestival
    ? `#${String(show.name).replace(/\s+/g, "")}#`
    : `#${primaryArtist.replace(/\s+/g, "")}${city}演唱会#`;
  const weiboCopy = [
    `${weiboTopic} #演出批文快报# 【官方过审实锤】${show.name}${isAmendment && show.amendmentSummary ? `（${show.amendmentSummary}）` : ""} 已获 ${show.approvalSourcePlatform || "文旅部门"} 准予许可（${show.approvalNo}）！`,
    `⏰ 时间：${dateText} | 📍 场馆：${venueText}`,
    totalSongs > 0 ? `🎶 全场共 ${totalSongs} 首报批歌单整理见配图，戳链接一键加入《开场前》锁屏倒计时并同步预习歌单 👉 ${shareUrl}` : `👉 演出详情与倒计时直达：${shareUrl}`,
  ].join("\n");

  // 5. WeChat Fan Group Copy (paired with QR cover poster)
  const wechatGroupCopy = [
    `【过审快报】${show.name}`,
    `${isAmendment && show.amendmentSummary ? `🔥 最新动态：${show.amendmentSummary}\n` : ""}📅 ${dateText} · ${venueText}`,
    `长按识别海报右下角二维码（或点链接 ${shareUrl} ），一键导入「开场前」锁屏倒计时 + 整场 ${totalSongs} 首报批预习歌单！`,
  ].join("\n");

  return {
    id: show._id,
    shareUrl,
    xiaohongshu: {
      titles,
      body: xhsBody,
      pinnedComment: xhsPinnedComment,
      tags: xhsTags,
    },
    weibo: {
      text: weiboCopy,
    },
    wechatGroup: {
      text: wechatGroupCopy,
    },
  };
}

export function formatCopyPackMarkdown(show, pack) {
  return [
    `# ${show.name} — 多平台首发图文包`,
    "",
    `- 场次 ID：\`${pack.id}\``,
    `- 批文文号：${show.approvalSourcePlatform || ""} · \`${show.approvalNo || ""}\``,
    `- 分享深链：${pack.shareUrl}`,
    "",
    "## 一、小红书（配 `xhs/` 目录下无二维码套图，防限流）",
    "",
    "### 备选标题（均已控制在 20 字内）",
    ...pack.xiaohongshu.titles.map((t, idx) => `${idx + 1}. \`${t}\`（${[...t].length} 字）`),
    "",
    "### 正文文案",
    "```text",
    pack.xiaohongshu.body,
    "```",
    "",
    "### 发布后作者自己发「置顶首评」（安全承接搜索转化）",
    "```text",
    pack.xiaohongshu.pinnedComment,
    "```",
    "",
    "## 二、微博快讯（配 `xhs/` 套图 + 直达网页卡片）",
    "```text",
    pack.weibo.text,
    "```",
    "",
    "## 三、微信歌迷群 / 朋友圈（配 `wechat/` 带二维码封面图）",
    "```text",
    pack.wechatGroup.text,
    "```",
    "",
  ].join("\n");
}

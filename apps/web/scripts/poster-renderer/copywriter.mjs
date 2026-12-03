import { encodeApprovedShowShareUrl } from "./shareLink.mjs";
import { formatDateRange, formatDisplaySongTitle, formatVenueDisplay, selectFeaturedSongs } from "./template.mjs";

const XHS_TITLE_MAX_UNITS = 20;

export const XHS_AUDIENCE_PERSONAS = [
  { id: "lineup", label: "冲阵容/歌单党", focus: "谁登台、演几首、有没有新增曲目或嘉宾" },
  { id: "guide", label: "冲攻略实操党", focus: "怎么去、怎么进、强实名核验与饮水充电宝清单" },
  { id: "ticket", label: "冲票务蹲票党", focus: "批文落槌信号、开票与回流蹲点、强实名退改提醒" },
  { id: "stage", label: "冲现场体验党", focus: "场馆体量、室内外声场特点、看台与内场视野差异" },
  { id: "photo", label: "冲拍照出片党", focus: "场馆外打卡机位、观演穿搭色系、散场纪念票根" },
];

export function xhsTitleUnits(str) {
  let units = 0;
  for (const ch of String(str || "")) {
    units += /^[\x20-\x7E]$/.test(ch) ? 0.5 : 1;
  }
  return Math.ceil(units);
}

export function clipTitle(raw, maxUnits = XHS_TITLE_MAX_UNITS) {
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

function inferVenueType(venueName = "") {
  if (/体育场|奥体.*场|鸟巢|大运中心体育场|贺龙/.test(venueName)) {
    return { kind: "大型户外体育场", acoustic: "户外万人大合唱氛围拉满，建议关注看台前排或内场中前区", outfit: "轻便透气+防风外套，夜场温差大注意保暖" };
  }
  if (/体育馆|梅赛德斯|东方体育|润百颜|演艺中心|奥体.*馆/.test(venueName)) {
    return { kind: "室内万人综合体育馆", acoustic: "室内聚音效果稳、灯光舞美包裹感强，山顶看台也能看清全景灯光", outfit: "室内恒温舒适，穿深色或亮色反差系在场馆外灯牌很出片" };
  }
  if (/音乐厅|歌剧院|大剧院|艺术中心|中山纪念堂|展览馆/.test(venueName)) {
    return { kind: "专业剧院/音乐厅", acoustic: "声学混响细腻、人声乐器层次极清，沉浸感拉满", outfit: "简约松弛感或复古通勤风，剧场长廊与台阶非常好拍" };
  }
  return { kind: "城市演艺空间 / Livehouse", acoustic: "近距离前排互动感极强，鼓点低频震撼，建议早到占好视野位", outfit: "轻便好蹦的街头风，尽量少背大包方便寄存" };
}

/**
 * Generates 5 distinct single-persona Xiaohongshu notes for the exact same show
 * (plus an optional `postshow` post-concert recap note when a show just ended).
 */
export function generatePersonaCopyPacks(show) {
  const city = String(show.city || "").trim();
  const isAmendment = show.approvalType === "amendment";
  const isFestival = show.eventCategory === "festival" || (show.artists?.length ?? 0) >= 3;
  const primaryArtist = show.artists?.[0]?.name?.trim() || show.name;
  const totalSongs = Array.isArray(show.setlist) ? show.setlist.length : 0;
  const addedSongs = (show.setlist || []).filter(s => s.isNewlyAdded);
  const dateText = formatDateRange(show);
  const venueText = formatVenueDisplay(show);
  const venueMeta = inferVenueType(show.venueName || "");
  const featured = selectFeaturedSongs(show.setlist || [], 8);
  const baseTagArtist = isFestival
    ? `#${String(show.name).replace(/\s+/g, "")}`
    : `#${primaryArtist.replace(/\s+/g, "")}`;

  // 1. 冲阵容/歌单党
  const lineupTitle = isAmendment && addedSongs.length > 0
    ? clipTitle(`歌单党速存！${primaryArtist}${city}加歌${addedSongs.length}首`)
    : totalSongs > 0
      ? clipTitle(`歌单党必看！${primaryArtist}${city}${totalSongs}首过审`)
      : isFestival
        ? clipTitle(`阵容党集合！${city}音乐节官方过审`)
        : clipTitle(`阵容党速看！${primaryArtist}${city}站正式过审`);

  const lineupLines = isFestival && (show.artists?.length ?? 0) > 0
    ? (show.artists || []).map(a => `・${a.name}${a.tier === "headliner" ? "（压轴）" : ""}`).join("\n")
    : totalSongs > 0
      ? featured.map(s => `・《${formatDisplaySongTitle(s)}》${s.isNewlyAdded ? "（本次新增！）" : ""}`).join("\n")
      : `・获批参演：${(show.artists || []).map(a => a.name).join(" / ") || primaryArtist}\n・核准批文：${show.approvalNo || "文旅审批已通过"}`;

  const lineupPack = {
    persona: "lineup",
    personaLabel: "冲阵容/歌单党",
    title: lineupTitle,
    body: [
      `这篇专门写给准备冲【${primaryArtist}${city}站】看阵容和歌单的朋友！`,
      "",
      `📅 核准排期：${dateText}`,
      `📍 核准场馆：${venueText}`,
      `📄 政务文号：${show.approvalSourcePlatform || "文旅部门"} · ${show.approvalNo || "已公示"}`,
      "",
      totalSongs > 0 ? `🎵 官方报批曲目划重点（全场共 ${totalSongs} 首）：` : "🎸 官方过审演出阵容与备案信息：",
      lineupLines,
      "",
      totalSongs > 0
        ? `完整 ${totalSongs} 首报批曲目已按每页 15 首排好在后图，存图就能直接打勾预习！（注：报批单为过审曲目池，现场顺序与安可以当晚为准）`
        : "本批次政务双公示已锁死排期与参演主体，后续若有变更增补曲目会第一时间追更！",
      "",
      `你最想在${city}现场听到哪一首？评论区点歌蹲同场！`,
      "",
      [baseTagArtist, `#${city}演唱会`, "#演唱会报批歌单", "#看演出前先预习", "#开场前"].join(" "),
    ].join("\n"),
    pinnedComment: totalSongs > 0
      ? `想免绑音乐会员直接试听这 ${totalSongs} 首报批曲目、顺便设个锁屏倒计时的歌单党，去 App Store 搜「开场前」就能一键导入本场歌单啦 ✨`
      : `想提前刷${primaryArtist}巡演常驻歌单、设手机锁屏倒计时的朋友，去 App Store 搜「开场前」，在「全国过审演出库」点一下就能导入本场啦 ✨`,
  };

  // 2. 冲攻略实操党
  const guidePack = {
    persona: "guide",
    personaLabel: "冲攻略实操党",
    title: clipTitle(`去${primaryArtist}${city}攻略党！进散场必查`),
    body: [
      `这篇专门给第一次去【${venueText}】看${primaryArtist}的攻略党，出发前照着核对不踩坑：`,
      "",
      `📅 演出时间：${dateText}（建议提前 90 分钟到场过安检）`,
      `📍 场馆定位：${venueText}${show.venueAddress ? `（${show.venueAddress}）` : ""}`,
      "",
      "🧳 进场与散场实操清单：",
      "・强实名核验：务必带好【实体身份证原件】，人证脸三合一入场",
      "・安检与饮水：瓶装水通常需去盖或场馆内购买，自带空折叠杯最稳妥",
      "・续航必带：满电充电宝 + 数据线 + 纸巾 + 润喉糖",
      "・散场交通：提前查好场馆最近地铁口末班车时间，网约车建议走出管控区再叫车",
      "",
      `同去${city}站的朋友有熟悉的散场抄近道攻略欢迎评论区补充！`,
      "",
      [baseTagArtist, `#${city}演唱会攻略`, "#看演出必带清单", `#${city}演出`, "#开场前"].join(" "),
    ].join("\n"),
    pinnedComment: `怕忘带证件或错过开演时间的朋友，去 App Store 搜「开场前」把这场加进桌面/灵动岛锁屏倒计时，开演前会自动提醒 ✨`,
  };

  // 3. 冲票务蹲票党
  const ticketPack = {
    persona: "ticket",
    personaLabel: "冲票务蹲票党",
    title: clipTitle(`蹲${primaryArtist}${city}抢票党！批文已落槌`),
    body: [
      `这篇专门给还在蹲【${primaryArtist}${city}站】开票和回流票的朋友报个信：政府文旅批文已经正式公示过审！`,
      "",
      `📄 审批机关：${show.approvalSourcePlatform || "文化和旅游局"}`,
      `🔢 许可文号：${show.approvalNo || "政务双公示已通过"}`,
      `📅 核准档期：${dateText}`,
      `📍 核准场馆：${venueText}`,
      "",
      "🎫 蹲票党关键时间节点提醒：",
      "・批文已下代表场馆与档期已获行政许可，可重点盯紧官宣开票时间",
      "・提前在购票平台填好实名观演人信息，核对证件有效期",
      "・若首轮没抢到，重点留意开票后 24-48 小时免手续费退票回流窗口与二开通知",
      "",
      `蹲${city}站抢票搭子的朋友评论区互踢提醒！`,
      "",
      [baseTagArtist, `#${city}演唱会抢票`, "#演唱会批文", "#演出过审快报", "#开场前"].join(" "),
    ].join("\n"),
    pinnedComment: `已经抢到票或准备蹲这场的朋友，可以先去 App Store 搜「开场前」，在「全国过审演出库」一键把本场排期加进锁屏倒计时蹲点 ✨`,
  };

  // 4. 冲现场体验党
  const stagePack = {
    persona: "stage",
    personaLabel: "冲现场体验党",
    title: clipTitle(`冲现场必看！${primaryArtist}${city}场馆体验`),
    body: [
      `这篇专门写给看重现场声场与舞台视野的朋友，提前了解【${primaryArtist}${city}站】这次的核准场馆：`,
      "",
      `🏟 场馆类型：${venueMeta.kind}（${venueText}）`,
      `📅 演出排期：${dateText}`,
      "",
      "🔊 现场体验与选区参考：",
      `・声场与氛围：${venueMeta.acoustic}`,
      "・看台 vs 内场：想沉浸看完整灯光舞美选正面看台中前排；想近距离看清表情互动冲内场前区",
      totalSongs > 0
        ? `・合唱高潮预警：本场已过审 ${totalSongs} 首曲目，后图附完整手账歌单可提前练熟大合唱段落`
        : "・现场氛围预警：建议提前把主打代表作练熟，万人合唱体验翻倍",
      "",
      `去过这个场馆看演出的朋友，评论区聊聊哪块区域体验最顶？`,
      "",
      [baseTagArtist, `#${city}演唱会`, "#演唱会选座视野", "#演出现场体验", "#开场前"].join(" "),
    ].join("\n"),
    pinnedComment: `喜欢记录每场演出真实体验的朋友，去 App Store 搜「开场前」，演完当晚可以打勾记录现场真唱曲目并留存专属票根 ✨`,
  };

  // 5. 冲拍照出片党
  const photoPack = {
    persona: "photo",
    personaLabel: "冲拍照出片党",
    title: clipTitle(`去${primaryArtist}${city}拍照党！穿搭机位参考`),
    body: [
      `这篇专门给准备去【${primaryArtist}${city}站】拍美照记录仪式感的朋友！`,
      "",
      `📍 打卡场馆：${venueText}${show.venueAddress ? `（${show.venueAddress}）` : ""}`,
      `📅 观演日期：${dateText}`,
      "",
      "📸 观演出片与穿搭小贴士：",
      `・穿搭建议：${venueMeta.outfit}`,
      "・黄金时间：开场前 1 小时日落蓝调时刻，在场馆外巨幅海报墙与导视灯箱旁顺光拍最出片",
      "・道具加分：手幅、应援物或手机锁屏演出倒计时同框举拍，氛围感直接拉满",
      "",
      `准备去${city}站拍照打卡的姐妹评论区约互拍呀！`,
      "",
      [baseTagArtist, "#演唱会穿搭", "#看演出拍照姿势", `#${city}看演出`, "#开场前"].join(" "),
    ].join("\n"),
    pinnedComment: `想要高颜值手机锁屏倒计时同框拍照、散场生成纪念票根手账的姐妹，去 App Store 搜「开场前」就能免费用啦 ✨`,
  };

  // 6. 散场复盘延续帖（上一场散场带下一场）
  const postshowPack = {
    persona: "postshow",
    personaLabel: "散场复盘/戒断党",
    title: clipTitle(`${primaryArtist}${city}散场戒断！实唱打勾复盘`),
    body: [
      `刚从【${primaryArtist}${city}站】（${venueText}）散场出来的朋友集合！后劲实在太大了！`,
      "",
      `📅 本站场次：${dateText}`,
      totalSongs > 0
        ? `🎵 对照官方 ${totalSongs} 首过审歌单（见后图手账页），今晚哪首歌的前奏一响直接让你破防？`
        : "🎵 今晚现场哪一首大合唱和舞美最让你惊艳？",
      "",
      "欢迎今晚在现场的朋友在评论区交作业：",
      "・今晚最惊喜的曲目 / 安可瞬间",
      "・给下一站准备去现场的朋友留一句选座或进散场真香建议！",
      "",
      [baseTagArtist, "#演唱会戒断反应", `#${city}演唱会`, "#演唱会现场歌单", "#开场前"].join(" "),
    ].join("\n"),
    pinnedComment: `刚散场想把今晚听到的歌逐首打勾存成纪念票根、或者蹲下一站巡演过审排期的朋友，去 App Store 搜「开场前」就能直接记录啦 ✨`,
  };

  return {
    lineup: lineupPack,
    guide: guidePack,
    ticket: ticketPack,
    stage: stagePack,
    photo: photoPack,
    postshow: postshowPack,
  };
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

  let titles = [];
  if (isAmendment && addedSongs.length > 0) {
    titles = [
      clipTitle(`歌单党速存！${primaryArtist}${city}加歌${addedSongs.length}首`),
      clipTitle(`${city}过审实锤！${primaryArtist}${totalSongs}首全歌单`),
      clipTitle(`去${primaryArtist}${city}站的先存！新增${addedSongs.length}首歌`),
    ];
  } else if (isFestival) {
    const shortFest = String(show.name || "").replace(/^\d{4}\s*/, "").replace(/音乐节$/, "").trim();
    const headliner = show.artists?.[0]?.name || "";
    titles = [
      clipTitle(`${shortFest}音乐节过审！${city}官方批文出炉`),
      clipTitle(`${city}乐迷集合！${headliner || shortFest}获批🔥`),
      clipTitle(`${shortFest}政务批文公示！排期场馆速存`),
    ];
  } else if (totalSongs > 0) {
    titles = [
      clipTitle(`歌单党必看！${primaryArtist}${city}${totalSongs}首过审`),
      clipTitle(`${city}批文实锤！${primaryArtist}报批歌单公开`),
      clipTitle(`抢票前先存！${primaryArtist}${city}站预习歌单`),
    ];
  } else {
    titles = [
      clipTitle(`蹲${primaryArtist}${city}抢票党！批文已落槌`),
      clipTitle(`${city}演唱会获批！${primaryArtist}排期场馆公示`),
      clipTitle(`去${primaryArtist}${city}攻略党！官方排期出炉`),
    ];
  }

  const personas = generatePersonaCopyPacks(show);
  const defaultPersona = totalSongs > 0 || isFestival ? personas.lineup : personas.ticket;

  const xhsTags = [
    "#演唱会批文",
    city ? `#${city}演唱会` : "#近期演出",
    isFestival ? `#${String(show.name).replace(/\s+/g, "")}` : `#${primaryArtist.replace(/\s+/g, "")}`,
    totalSongs > 0 ? "#演唱会歌单" : "#演出审批公示",
    "#看演出前先预习",
    "#开场前",
  ];

  const weiboTopic = isFestival
    ? `#${String(show.name).replace(/\s+/g, "")}#`
    : `#${primaryArtist.replace(/\s+/g, "")}${city}演唱会#`;
  const weiboCopy = [
    `${weiboTopic} #演出批文快报# 【官方过审实锤】${show.name}${isAmendment && show.amendmentSummary ? `（${show.amendmentSummary}）` : ""} 已获 ${show.approvalSourcePlatform || "文旅部门"} 准予许可（${show.approvalNo}）！`,
    `⏰ 时间：${dateText} | 📍 场馆：${venueText}`,
    totalSongs > 0
      ? `🎶 全场共 ${totalSongs} 首报批歌单整理见配图，戳链接一键加入《开场前》锁屏倒计时并同步预习歌单 👉 ${shareUrl}`
      : `👉 戳链接一键加入《开场前》锁屏倒计时并开启试听室预习：${shareUrl}`,
  ].join("\n");

  const wechatGroupCopy = [
    `【过审快报】${show.name}`,
    `${isAmendment && show.amendmentSummary ? `🔥 最新动态：${show.amendmentSummary}\n` : ""}📅 ${dateText} · ${venueText}`,
    totalSongs > 0
      ? `长按识别海报右下角二维码（或点链接 ${shareUrl} ），一键导入「开场前」锁屏倒计时 + 整场 ${totalSongs} 首报批预习歌单！`
      : `长按识别海报右下角二维码（或点链接 ${shareUrl} ），一键把本场官方排期导入「开场前」锁屏倒计时！`,
  ].join("\n");

  return {
    id: show._id,
    shareUrl,
    xiaohongshu: {
      titles,
      body: defaultPersona.body,
      pinnedComment: defaultPersona.pinnedComment,
      tags: xhsTags,
      personas,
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
  const personaBlocks = pack.xiaohongshu.personas
    ? Object.values(pack.xiaohongshu.personas)
        .map(
          p => [
            `### 切面：${p.personaLabel}（\`${p.persona}\`）`,
            `- **标题**：\`${p.title}\``,
            "```text",
            p.body,
            "```",
            `- **置顶首评**：\`${p.pinnedComment}\``,
            "",
          ].join("\n")
        )
        .join("\n")
    : "";

  return [
    `# ${show.name} — 多平台 5 切面首发图文包`,
    "",
    `- 场次 ID：\`${pack.id}\``,
    `- 批文文号：${show.approvalSourcePlatform || ""} · \`${show.approvalNo || ""}\``,
    `- 分享深链：${pack.shareUrl}`,
    "",
    "## 一、小红书默认推荐标题（均 ≤ 20 字）",
    ...pack.xiaohongshu.titles.map((t, idx) => `${idx + 1}. \`${t}\``),
    "",
    "## 二、同一场拆 5 类受众分身 + 散场复盘模板",
    "",
    personaBlocks,
    "## 三、微博快讯",
    "```text",
    pack.weibo.text,
    "```",
    "",
    "## 四、微信歌迷群（配 `wechat/` 带码图）",
    "```text",
    pack.wechatGroup.text,
    "```",
    "",
  ].join("\n");
}

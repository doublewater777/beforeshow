#!/usr/bin/env node
// Verified mega-concert catalog & CLI runner for complete large-print lyrics books.
// Usage:
//   node scripts/social-video/concerts-catalog.mjs --concert zhou-shen-nanning-2026
//   node scripts/social-video/concerts-catalog.mjs --concert xue-zhiqian-sanya-2027
//   node scripts/social-video/concerts-catalog.mjs --concert all

import os from "node:os";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { buildLyricsBook } from "./lyrics-book-builder.mjs";

export const CONCERTS = {
  "zhou-shen-nanning-2026": {
    slug: "zhou-shen-nanning-2026",
    webToken: "zs-nn-2026-8k4m",
    kicker: "2026 跨年演唱会 · 收藏级大字歌词本",
    artistDisplay: "周深 CHARLIE ZHOU",
    artistAliases: ["周深", "zhoushen", "charliezhou", "卡布"],
    tourTitle: "2026「深深的」巡回演唱会",
    posterHeadline: "「深深的」跨年歌单",
    cityStation: "南宁站（跨年场）",
    dateDisplay: "2026.12.31（21:00 跨年场）– 2027.01.01",
    dateShort: "2026.12.31 – 2027.01.01",
    venue: "广西体育中心主体育场",
    coverNote:
      "按「深深的」巡演 5 大篇章常驻歌单整理，收录全部 34 首高频大合唱完整大字歌词，页码与参考歌单海报逐一对应。手机横竖屏直读不费眼，也可 A4/A5 双面打印带去跨年现场。",
    sampleTitles: ["光亮", "大鱼"],
    theme: {
      bgTop: "#15102C",
      bgBottom: "#090813",
      glowTop: "rgba(130, 102, 230, 0.34)",
      glowBottom: "rgba(232, 201, 138, 0.16)",
      accent: "#E8C98A",
      cardTint: "rgba(232, 201, 138, 0.11)",
      cardBorder: "rgba(232, 201, 138, 0.30)",
      badgeBg: "rgba(232, 201, 138, 0.14)",
    },
    parts: [
      {
        id: "Part 01",
        title: "光影启程",
        songs: [
          { title: "修星星的人" },
          { title: "Try Everything" },
          { title: "光亮", tag: "大合唱" },
          { title: "若梦" },
          { title: "浮光" },
          { title: "借过一下" },
        ],
      },
      {
        id: "Part 02",
        title: "声境迷宫",
        songs: [
          { title: "请我不改" },
          { title: "警报" },
          { title: "来啊" },
          { title: "达拉崩吧", tag: "高能" },
          { title: "天堂岛之歌" },
          { title: "梦见你" },
          { title: "荒城渡" },
          { title: "人是_", searchTitle: "人是_" },
          { title: "记忆商店" },
        ],
      },
      {
        id: "Part 03",
        title: "温暖治愈",
        songs: [
          { title: "化身孤岛的鲸", tag: "必唱" },
          { title: "花开忘忧" },
          { title: "城市限定曲（南宁站）", specialOnly: true, note: "以现场彩排为准" },
          { title: "小美满", tag: "大合唱" },
          { title: "总有美好在路上" },
          { title: "灯火里的中国" },
        ],
      },
      {
        id: "Part 04",
        title: "狂欢与炙热",
        songs: [
          { title: "大梦归", searchTitle: "大梦归" },
          { title: "云裳羽衣曲" },
          { title: "怜悯" },
          { title: "望" },
          { title: "璀璨冒险人" },
          { title: "奇迹时刻" },
          { title: "好运来" },
          { title: "吉量" },
          { title: "想见到气血满满的你" },
          { title: "Wala li longla" },
          { title: "少管我" },
          { title: "现场点歌环节", specialOnly: true, note: "随机惊喜" },
          { title: "我以渺小爱你" },
        ],
      },
      {
        id: "Part 05",
        title: "安可 & 跨年",
        songs: [
          { title: "起风了", tag: "大合唱" },
          { title: "大鱼", tag: "压轴" },
          { title: "跨年零点倒数 & 随机安可", specialOnly: true, note: "跨年限定" },
        ],
      },
    ],
  },

  "xue-zhiqian-sanya-2027": {
    slug: "xue-zhiqian-sanya-2027",
    webToken: "xzq-sy-2027-9p3r",
    kicker: "2027 巡回演唱会 · 收藏级大字歌词本",
    artistDisplay: "薛之谦 JOKER XUE",
    artistAliases: ["薛之谦", "jokerxue"],
    tourTitle: "「万兽之王」巡回演唱会",
    posterHeadline: "「万兽之王」三亚站歌单",
    cityStation: "三亚站",
    dateDisplay: "2027.01.09（周六）– 01.10（周日）",
    dateShort: "2027.01.09 – 01.10",
    venue: "三亚市体育中心白鹭体育场",
    coverNote:
      "按「万兽之王」巡演 4 大篇章常驻歌单整理，收录全部 30 首概念叙事与全场大合唱完整大字歌词，页码与参考歌单海报一一对应。手机横竖屏直读不费眼，也支持打印带去三亚暖冬现场。",
    sampleTitles: ["天外来物", "演员"],
    theme: {
      bgTop: "#201014",
      bgBottom: "#0A090B",
      glowTop: "rgba(196, 68, 86, 0.30)",
      glowBottom: "rgba(230, 190, 122, 0.16)",
      accent: "#E6BE7A",
      cardTint: "rgba(230, 190, 122, 0.11)",
      cardBorder: "rgba(230, 190, 122, 0.30)",
      badgeBg: "rgba(230, 190, 122, 0.14)",
    },
    parts: [
      {
        id: "Part 01",
        title: "概念故事篇",
        songs: [
          { title: "怪咖" },
          { title: "天外来物", tag: "大合唱" },
          { title: "金斧子银斧子" },
          { title: "渡" },
          { title: "意外", tag: "必唱" },
          { title: "狐狸" },
          { title: "野心" },
          { title: "动物世界" },
        ],
      },
      {
        id: "Part 02",
        title: "情绪深潜篇",
        songs: [
          { title: "无数" },
          { title: "守村人" },
          { title: "骆驼" },
          { title: "哑巴" },
          { title: "湖泊" },
          { title: "肆无忌惮" },
          { title: "迟迟" },
          { title: "顽疾" },
        ],
      },
      {
        id: "Part 03",
        title: "全场大合唱金曲",
        songs: [
          { title: "认真的雪", tag: "大合唱" },
          { title: "其实" },
          { title: "刚刚好", tag: "大合唱" },
          { title: "丑八怪", tag: "必唱" },
          { title: "像风一样" },
          { title: "方圆几里" },
          { title: "最好" },
          { title: "演员", tag: "大合唱" },
        ],
      },
      {
        id: "Part 04",
        title: "热单与暖冬点歌",
        songs: [
          { title: "绅士" },
          { title: "你还要我怎样", tag: "大合唱" },
          { title: "那是你离开了北京的生活" },
          { title: "违背的青春" },
          { title: "人字拖" },
          { title: "暧昧" },
          { title: "三亚站现场点歌 / 巡演限定", specialOnly: true, note: "以现场为准" },
        ],
      },
    ],
  },
};

const REPO_ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "../..");

function parseArgs(argv) {
  const out = {
    concert: "all",
    outRoot: path.join(os.homedir(), ".local/share/beforeshow-social/lyrics-books"),
    publishWeb: false,
  };
  for (let i = 2; i < argv.length; i += 1) {
    if (argv[i] === "--concert" && argv[i + 1]) {
      out.concert = argv[++i];
    } else if (argv[i] === "--out-root" && argv[i + 1]) {
      out.outRoot = argv[++i];
    } else if (argv[i] === "--publish-web") {
      out.publishWeb = true;
    }
  }
  return out;
}

async function main() {
  const args = parseArgs(process.argv);
  const slugs = args.concert === "all" ? Object.keys(CONCERTS) : [args.concert];
  const results = [];

  for (const slug of slugs) {
    const concert = CONCERTS[slug];
    if (!concert) {
      throw new Error(`Unknown concert slug: ${slug}`);
    }
    const outDir = path.join(args.outRoot, slug);
    const webOutDir =
      args.publishWeb && concert.webToken
        ? path.join(REPO_ROOT, "apps/web/public/lyrics", concert.webToken)
        : null;
    const report = await buildLyricsBook({ concert, outDir, webOutDir });
    results.push({
      slug: report.slug,
      ok: report.ok,
      totalPages: report.totalPages,
      totalLyricSongs: report.totalLyricSongs,
      missingCount: report.missingCount,
      overflowCount: report.overflowCount,
      webUrl: concert.webToken
        ? `https://beforeshow.doublewaterapps.com/lyrics/${concert.webToken}/`
        : null,
      pdfPath: report.pdfPath,
      webReaderPath: report.webReaderPath,
      setlistPosterPath: report.setlistPosterPath,
      coverPngPath: report.coverPngPath,
      sampleLyricPngPath: report.sampleLyricPngPath,
      sampleLyric2PngPath: report.sampleLyric2PngPath,
    });
  }

  console.log(JSON.stringify(results, null, 2));
}

const isMain = process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url);
if (isMain) {
  main().catch(err => {
    console.error(err);
    process.exit(1);
  });
}

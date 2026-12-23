import assert from "node:assert/strict";
import test from "node:test";
import {
  generateShowStartSlidesCopy,
  generateShowStartVideoCopy,
  truncateXhsTitle,
  xhsTitleUnits,
} from "./copy-builder.mjs";
import {
  bucketAlbumsForSlides,
  buildSlidesData,
  computeCountdownDays,
  escapeHtml,
} from "./slides-renderer.mjs";
import {
  HOT_CITIES,
  isMatchingITunesArtist,
  isNonMusicNoise,
  parseShowStartDateTime,
} from "./showstart-client.mjs";
import {
  buildCityScanOrder,
  computeLeadDays,
  rankCandidatesByHeat,
  rankCandidatesForGrowth,
  selectSlideVariant,
} from "./select-next-showstart-video.mjs";
import {
  cleanLrcToLyrics,
  estimateVisualLineCount,
  formatPageSpan,
  paginateSongLines,
} from "./lyrics-book-builder.mjs";
import {
  evaluateSystemHealth,
  parseMemoryFreePercent,
  parseTopCpuSample,
  parseTopProcesses,
} from "./system-health.mjs";

test("isNonMusicNoise filters theater, standup, magic, exhibitions, and tribute parties", () => {
  assert.equal(isNonMusicNoise("舞台剧《长恨歌》（上海话版）"), true);
  assert.equal(isNonMusicNoise("近景魔术秀《心秀》"), true);
  assert.equal(isNonMusicNoise("《爱乐之城》唯美浪漫电影金曲烛光音乐会-上海站"), true);
  assert.equal(isNonMusicNoise("森兰霉霉Taylor Swift粉丝音乐派对"), true);
  assert.equal(isNonMusicNoise("绮丽偶像日mini Vol.215"), true);
  assert.equal(isNonMusicNoise("花墙FancyWall「This,That」十周年巡演 上海站"), false);
  assert.equal(isNonMusicNoise("Kawa乐队 x SIX60 上海联合专场"), false);
});

test("parseShowStartDateTime parses ShowStart list date format in Asia/Shanghai", () => {
  const parsed = parseShowStartDateTime("2026/12/11 20:00");
  assert.ok(parsed);
  assert.equal(parsed.date, "2026-12-11");
  assert.equal(parsed.time, "20:00");
  assert.equal(parsed.iso, "2026-12-11T20:00:00+08:00");
});

test("isMatchingITunesArtist matches Chinese aliases via artistLinkUrl slug and rejects unrelated artists", () => {
  assert.equal(
    isMatchingITunesArtist("落日飞车", {
      artistName: "Sunset Rollercoaster",
      artistLinkUrl: "https://music.apple.com/cn/artist/%E8%90%BD%E6%97%A5%E9%A3%9E%E8%BD%A6/1230293264?uo=4",
    }),
    true
  );
  assert.equal(
    isMatchingITunesArtist("花墙FancyWall", {
      artistName: "花墙FancyWall",
      artistLinkUrl: "https://music.apple.com/cn/artist/fancywall/123456",
    }),
    true
  );
  assert.equal(
    isMatchingITunesArtist("Kawa乐队", {
      artistName: "KAWA",
      artistLinkUrl: "https://music.apple.com/cn/artist/kawa/987654",
    }),
    true
  );
  assert.equal(
    isMatchingITunesArtist("方适", {
      artistName: "Taylor Swift",
      artistLinkUrl: "https://music.apple.com/cn/artist/taylor-swift/159260351",
    }),
    false
  );
});

test("buildCityScanOrder rotates across 10 hot Chinese cities from cityCursor", () => {
  assert.equal(HOT_CITIES.length, 10);
  const rotated = buildCityScanOrder({ cityCursor: 2 });
  assert.equal(rotated[0].name, "广州");
  assert.equal(rotated[rotated.length - 1].name, "北京");

  const forced = buildCityScanOrder({ cityCursor: 2 }, "成都");
  assert.equal(forced.length, 1);
  assert.equal(forced[0].code, "28");
});

test("generateShowStartVideoCopy respects XHS <= 20 weighted units, zero links in body, and includes Weibo link", () => {
  const show = {
    activityId: "314087",
    title: "花墙FancyWall「This,That」十周年巡演 上海站",
    city: "上海",
    date: "2026-12-11",
    startTime: "20:00",
    venueName: "MAO Livehouse上海",
    artists: [{ name: "花墙FancyWall" }],
  };
  const albums = [
    { title: "This, That" },
    { title: "无聊的下午" },
    { title: "夜游" },
    { title: "白日梦" },
  ];
  const copy = generateShowStartVideoCopy({
    show,
    albums,
    previewSong: { title: "夜游" },
  });

  assert.ok(copy.titleUnits <= 20, `XHS title exceeded 20 units: ${copy.title} (${copy.titleUnits})`);
  assert.equal(xhsTitleUnits(copy.title), copy.titleUnits);
  assert.doesNotMatch(copy.xhsBody, /https?:\/\//i);
  assert.doesNotMatch(copy.xhsBody, /App Store/i);
  assert.match(copy.xhsBody, /冲天抛洒/);
  assert.match(copy.xhsBody, /全部现场/);
  assert.match(copy.pinnedComment, /App Store.*开场前/);
  assert.match(copy.weiboText, /https:\/\/beforeshow\.doublewaterapps\.com/);
  assert.equal(truncateXhsTitle("一二三四五六七八九十一二三四五六七八九十超长", 20).length, 20);
});

test("system-health parses macOS memory_pressure, top CPU delta, ps processes, and enforces overload guard", () => {
  assert.equal(parseMemoryFreePercent("System-wide memory free percentage: 42%\n"), 42);

  const topOut = [
    "CPU usage: 30.0% user, 25.0% sys, 45.0% idle",
    "CPU usage: 10.2% user, 7.18% sys, 82.62% idle",
  ].join("\n");
  assert.deepEqual(parseTopCpuSample(topOut), { userPct: 10.2, sysPct: 7.18, idlePct: 82.62 });

  const procs = parseTopProcesses("  PID  %CPU %MEM COMM\n 1234  45.2  3.1 xcodebuild\n  567   2.0  0.5 node\n");
  assert.equal(procs.length, 2);
  assert.equal(procs[0].comm, "xcodebuild");

  const healthy = evaluateSystemHealth({
    cpuCount: 8,
    load1m: 2.4,
    loadPerCore: 0.3,
    cpu: { userPct: 12, sysPct: 8, idlePct: 80 },
    memFreePct: 40,
    heavyProcesses: [],
  });
  assert.equal(healthy.ok, true);

  const overloaded = evaluateSystemHealth({
    cpuCount: 8,
    load1m: 7.2,
    loadPerCore: 0.9,
    cpu: { userPct: 55, sysPct: 25, idlePct: 20 },
    memFreePct: 10,
    heavyProcesses: [{ comm: "xcodebuild", cpuPct: 90 }],
  });
  assert.equal(overloaded.ok, false);
  assert.equal(overloaded.reasons.length, 4);
});

test("rankCandidatesByHeat prioritizes higher ShowStart hotScore, then soldOut, then earlier startMs", () => {
  const ranked = rankCandidatesByHeat([
    { activityId: "1", hotScore: 939, soldOut: false, startMs: 1000 },
    { activityId: "2", hotScore: 8278, soldOut: false, startMs: 3000 },
    { activityId: "3", hotScore: 3664, soldOut: true, startMs: 2000 },
    { activityId: "4", hotScore: 3664, soldOut: false, startMs: 1500 },
  ]);
  assert.deepEqual(ranked.map(item => item.activityId), ["2", "3", "4", "1"]);
});

test("rankCandidatesForGrowth filters imminent <3d shows and boosts 4-30d golden XHS search window", () => {
  const now = new Date("2026-12-11T04:00:00Z"); // 2026-12-11 12:00 CST
  assert.equal(computeLeadDays("2026-12-12", now), 1);
  assert.equal(computeLeadDays("2026-12-21", now), 10);

  const ranked = rankCandidatesForGrowth(
    [
      { activityId: "too-soon", date: "2026-12-12", hotScore: 9500, soldOut: true, startMs: Date.parse("2026-12-12T12:00:00Z") },
      { activityId: "cold-gig", date: "2026-12-20", hotScore: 400, soldOut: false, startMs: Date.parse("2026-12-20T12:00:00Z") },
      { activityId: "far-future", date: "2027-02-20", hotScore: 5200, soldOut: false, startMs: Date.parse("2027-02-20T12:00:00Z") },
      { activityId: "golden-hot", date: "2026-12-22", hotScore: 4800, soldOut: true, startMs: Date.parse("2026-12-22T12:00:00Z") },
      { activityId: "golden-warm", date: "2026-12-25", hotScore: 3200, soldOut: false, startMs: Date.parse("2026-12-25T12:00:00Z") },
    ],
    { now, minLeadDays: 3, minHotScore: 1500 }
  );

  // Imminent <3d show is excluded; golden window + soldOut ranks #1; warm golden #2; far-future #3; cold gig last
  assert.deepEqual(
    ranked.map(item => item.activityId),
    ["golden-hot", "golden-warm", "far-future", "cold-gig"]
  );
});

test("generateShowStartSlidesCopy produces <= 20 unit audience title, link-free XHS body, and Weibo link", () => {
  const show = {
    activityId: "314165",
    title: "贰佰2026「贰话不说」巡演-深圳站",
    city: "深圳",
    date: "2026-12-11",
    startTime: "20:00",
    venueName: "ON AIR音乐现场",
    venueAddress: "深圳市南山区科苑南路2666号",
    artists: [{ name: "贰佰" }],
  };
  const albums = [
    { title: "不要在黄昏的时候做决定", trackCount: 10, trackTitles: ["汹涌", "向日葵"] },
    { title: "天真的人请忘了你自己", trackCount: 10, trackTitles: ["我不能说"] },
    { title: "嘿,抬头!", trackCount: 10, trackTitles: ["玫瑰", "阿拉善"] },
    { title: "向东 - Single", trackCount: 1, trackTitles: ["向东"] },
  ];
  const copy = generateShowStartSlidesCopy({
    show,
    albums,
    now: new Date("2026-12-08T02:00:00Z"),
  });

  assert.ok(copy.titleUnits <= 20, `Slides title exceeded 20 units: ${copy.title} (${copy.titleUnits})`);
  assert.equal(xhsTitleUnits(copy.title), copy.titleUnits);
  assert.doesNotMatch(copy.xhsBody, /https?:\/\//i);
  assert.doesNotMatch(copy.xhsBody, /App Store/i);
  assert.equal(copy.xhsBody.includes("3 天") || copy.xhsBody.includes("只剩 3 天"), true);
  assert.match(copy.xhsBody, /开场前/);
  assert.match(copy.pinnedComment, /App Store.*开场前/);
  assert.match(copy.weiboText, /https:\/\/beforeshow\.doublewaterapps\.com/);
});

test("slides-renderer buckets studio albums vs singles, computes CN countdown, and escapes HTML", () => {
  const bucketed = bucketAlbumsForSlides([
    { title: "不要在黄昏的时候做决定", releaseDateISO: "2022-05-26T07:00:00Z", trackCount: 10, trackTitles: ["汹涌"] },
    { title: "嘿,抬头!", releaseDateISO: "2017-03-01T08:00:00Z", trackCount: 10, trackTitles: ["玫瑰", "玫瑰"] },
    { title: "天真的人请忘了你自己", releaseDateISO: "2020-08-21T07:00:00Z", trackCount: 10, trackTitles: ["我不能说"] },
    { title: "向东 - Single", releaseDateISO: "2023-02-14T08:00:00Z", trackCount: 1, trackTitles: ["向东"] },
    { title: "嘿,抬头! - Single", releaseDateISO: "2016-12-22T08:00:00Z", trackCount: 1, trackTitles: ["嘿,抬头!"] },
  ]);

  assert.deepEqual(
    bucketed.coreAlbums.map(a => a.cleanTitle),
    ["嘿,抬头!", "天真的人请忘了你自己", "不要在黄昏的时候做决定"]
  );
  assert.deepEqual(bucketed.coreAlbums[0].tracks, ["玫瑰"]);
  assert.equal(bucketed.extraReleases[0].cleanTitle, "向东");

  assert.equal(computeCountdownDays("2026-12-11", new Date("2026-12-08T02:00:00Z")), 3);
  assert.equal(computeCountdownDays("2026-12-08", new Date("2026-12-08T14:00:00Z")), 0);
  assert.equal(escapeHtml('<script>"x&y"</script>'), "&lt;script&gt;&quot;x&amp;y&quot;&lt;/script&gt;");

  const data = buildSlidesData({
    show: {
      activityId: "314165",
      title: "贰佰深圳站",
      city: "深圳",
      date: "2026-12-11",
      startTime: "20:00",
      venueName: "ON AIR音乐现场",
      venueAddress: "科苑南路2666号",
      soldOut: true,
      artists: [{ name: "贰佰" }],
    },
    albums: [],
    now: new Date("2026-12-08T02:00:00Z"),
  });
  assert.equal(data.countdownNum, "03");
  assert.equal(data.weekday, "周五");
  assert.equal(data.transit.steps.length, 3);
  assert.equal(data.variant, "year-end-archive");
});

test("A/B/C variants weight year-end-archive 50% in late Dec, balance off-season, and respect XHS & glossary constraints", () => {
  const lateDec = new Date("2026-12-21T10:00:00Z");
  assert.deepEqual(
    [0, 1, 2, 3].map(historyCount => selectSlideVariant({ requestedVariant: "auto", historyCount, now: lateDec })),
    ["year-end-archive", "widget-home", "year-end-archive", "memory-film"]
  );

  const spring = new Date("2026-04-10T10:00:00Z");
  assert.deepEqual(
    [0, 1, 2].map(historyCount => selectSlideVariant({ requestedVariant: "auto", historyCount, now: spring })),
    ["widget-home", "memory-film", "year-end-archive"]
  );

  assert.equal(selectSlideVariant({ requestedVariant: "memory-film", historyCount: 0, now: lateDec }), "memory-film");
  assert.throws(() => selectSlideVariant({ requestedVariant: "unknown" }), /Unsupported --variant/);

  const show = {
    activityId: "315928",
    title: "XMASwu吴骜《Chapter.2: WU》2026巡演 深圳站",
    city: "深圳",
    date: "2026-12-26",
    startTime: "20:00",
    venueName: "ON AIR音乐现场",
    artists: [{ name: "XMASwu (吴骜)" }],
  };
  const albums = [
    { title: "剧本之外", trackCount: 6, trackTitles: ["Whiskey + Shisha"] },
    { title: "黑洞太阳", trackCount: 1, trackTitles: ["黑洞太阳"] },
  ];

  for (const variant of ["year-end-archive", "widget-home", "memory-film"]) {
    const copy = generateShowStartSlidesCopy({
      show,
      albums,
      variant,
      now: lateDec,
    });
    assert.equal(copy.variant, variant);
    assert.ok(copy.titleUnits <= 20, `${variant} title exceeded 20 units: ${copy.title} (${copy.titleUnits})`);
    assert.doesNotMatch(copy.xhsBody, /https?:\/\//i);
    assert.doesNotMatch(copy.xhsBody, /App Store/i);
    assert.doesNotMatch(copy.xhsBody, /粘贴识别|免费下载|3秒导入/);
    assert.match(copy.xhsBody, /开场前/);
    assert.match(copy.pinnedComment, /App Store.*开场前/);
    assert.match(copy.weiboText, /https:\/\/beforeshow\.doublewaterapps\.com/);
  }
});

test("lyrics-book-builder strips Chinese/English studio credits while preserving lyricist, composer, dialogue, and pagination", () => {
  const sampleLrc = [
    "[ti:光亮]",
    "[ar:周深]",
    "[00:00.00]光亮 - 周深",
    "[00:00.10]词：苏轼（北宋）/苟璘",
    "[00:00.20]曲：钱雷",
    "[00:00.30]弦乐编写：胡静成",
    "[00:00.40]器乐录音工程师/ Instruments Recording Engineer：刘芒",
    "[00:00.50]主题歌音乐专辑工作团队：",
    "[00:00.60]（歌曲旋律均为原创，盗版必究）",
    "[00:12.00]海上 一阵风吹起",
    "[00:16.00]白云涌向陆地",
    "[00:20.00]戏曲念白：",
    "[00:24.00]莫听穿林打叶声",
    "[03:50.00]特别鸣谢：周深工作室",
    "[03:55.00]OP：腾讯音乐",
  ].join("\n");

  const parsed = cleanLrcToLyrics(sampleLrc, "光亮", "周深");
  assert.equal(parsed.lyricist, "苏轼（北宋）/苟璘");
  assert.equal(parsed.composer, "钱雷");
  assert.deepEqual(parsed.lines, [
    "海上 一阵风吹起",
    "白云涌向陆地",
    "戏曲念白：",
    "莫听穿林打叶声",
  ]);

  assert.equal(formatPageSpan(81, 81), "/P81");
  assert.equal(formatPageSpan(3, 5), "/P3-5");
  assert.equal(estimateVisualLineCount("海浪无声将夜幕深深淹没"), 1);
  assert.equal(estimateVisualLineCount("一二三四五六七八九十一二三四五六七八九十一二三四五六七八九十"), 2);

  const short24 = Array.from({ length: 24 }, (_, i) => `第${i + 1}句歌词`);
  assert.equal(paginateSongLines(short24, 24).length, 1);

  const long40 = Array.from({ length: 40 }, (_, i) => `第${i + 1}句歌词`);
  const chunks = paginateSongLines(long40, 24);
  assert.equal(chunks.length, 2);
  assert.equal(chunks[0].length + chunks[1].length, 40);
});

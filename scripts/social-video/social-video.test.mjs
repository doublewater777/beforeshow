import assert from "node:assert/strict";
import test from "node:test";
import { generateShowStartVideoCopy, truncateXhsTitle, xhsTitleUnits } from "./copy-builder.mjs";
import {
  HOT_CITIES,
  isMatchingITunesArtist,
  isNonMusicNoise,
  parseShowStartDateTime,
} from "./showstart-client.mjs";
import { buildCityScanOrder } from "./select-next-showstart-video.mjs";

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

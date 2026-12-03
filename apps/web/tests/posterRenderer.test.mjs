import assert from "node:assert/strict";
import fs from "node:fs/promises";
import path from "node:path";
import test from "node:test";
import { fileURLToPath } from "node:url";
import { showFromToken } from "../functions/s/[token].js";
import { generateSocialCopyPack, xhsTitleUnits } from "../scripts/poster-renderer/copywriter.mjs";
import { encodeQrMatrix, renderQrSvg } from "../scripts/poster-renderer/qrcodeSvg.mjs";
import { decodeShareUrlPayload, encodeApprovedShowShareUrl } from "../scripts/poster-renderer/shareLink.mjs";
import { buildApprovedShowPosterPages } from "../scripts/poster-renderer/template.mjs";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const FIXTURES_DIR = path.resolve(__dirname, "../../../docs/specs/approved-shows/fixtures");

async function loadFixture(name) {
  return JSON.parse(await fs.readFile(path.join(FIXTURES_DIR, name), "utf8"));
}

test("shareLink encodes fixtures into tokens accepted by s/[token].js", async () => {
  const sh = await loadFixture("sh-2026-6635.json");
  const url = encodeApprovedShowShareUrl(sh);
  assert.match(url, /^https:\/\/beforeshow\.doublewaterapps\.com\/s\/[A-Za-z0-9_-]+$/);

  const token = url.split("/s/")[1];
  const parsed = showFromToken(token);
  assert.ok(parsed);
  assert.equal(parsed.v, 1);
  assert.equal(parsed.n, sh.name);
  assert.equal(parsed.c, "上海");
  assert.equal(parsed.l, "梅赛德斯-奔驰文化中心");
  assert.equal(parsed.va, "浦东新区世博大道1200号");
  assert.deepEqual(parsed.a, ["任贤齐"]);
  assert.equal(parsed.aid, "sh-2026-6635");
});

test("festival shareLink caps inline artists at 5 to keep QR codes scannable", async () => {
  const bj = await loadFixture("bj-2027-0501.json");
  const url = encodeApprovedShowShareUrl(bj);
  const raw = decodeShareUrlPayload(url);
  assert.equal(raw.a.length, 5);
  assert.equal(raw.aid, "bj-2027-0501");
  assert.equal(raw.e, bj.endDayUnix);
});

test("qrcodeSvg generates valid finder patterns and crisp vector paths", async () => {
  const sh = await loadFixture("sh-2026-6635.json");
  const url = encodeApprovedShowShareUrl(sh);
  const { size, modules } = encodeQrMatrix(url);
  assert.ok(size >= 21 && size <= 77);
  for (const [r, c] of [[0, 0], [0, 6], [6, 0], [6, 6], [3, 3], [0, size - 7], [3, size - 4], [size - 7, 0], [size - 4, 3]]) {
    assert.equal(modules[r][c], 1, `expected dark finder module at (${r}, ${c})`);
  }
  const svg = renderQrSvg(url);
  assert.match(svg, /^<svg xmlns="http:\/\/www\.w3\.org\/2000\/svg"/);
  assert.match(svg, /<path d="M/);
});

test("template defaults to Xiaohongshu anti-QR editorial style and supports optional wechat QR mode", async () => {
  const sh = await loadFixture("sh-2026-6635.json");
  const shPages = buildApprovedShowPosterPages(sh);
  assert.equal(shPages.length, 3);
  assert.equal(shPages[0].kind, "cover");
  assert.equal(shPages[0].mode, "xhs");
  assert.match(shPages[0].html, /任贤齐 · 上海站/);
  assert.match(shPages[0].html, /狂加 6 首新歌/);
  assert.match(shPages[0].html, /准予许可/);
  assert.match(shPages[0].html, /App Store 搜「开场前」/);
  assert.doesNotMatch(shPages[0].html, /<div class="qr-box">/);
  assert.match(shPages[1].html, /SETLIST 01 \/ 02/);
  assert.match(shPages[2].html, /SETLIST 02 \/ 02/);
  assert.match(shPages[2].html, /本次新增/);
  assert.match(shPages[2].html, /观演前必查清单/);

  const wechatPages = buildApprovedShowPosterPages(sh, { mode: "wechat" });
  assert.equal(wechatPages[0].mode, "wechat");
  assert.match(wechatPages[0].html, /<div class="qr-box"><svg/);

  const zj = await loadFixture("zj-2025-0693.json");
  const zjPages = buildApprovedShowPosterPages(zj);
  assert.equal(zjPages.length, 3);
  assert.match(zjPages[1].html, /CALIFORNIA GURLS · 加州女孩/);

  const bj = await loadFixture("bj-2027-0501.json");
  const bjPages = buildApprovedShowPosterPages(bj);
  assert.equal(bjPages.length, 2);
  assert.match(bjPages[0].html, /万能青年旅店 · 草东没有派对/);

  const permitOnly = {
    _id: "wh-2027-0370",
    city: "武汉",
    name: "兰亭序·武汉·嘉年华 2027 周杰伦世界巡回演唱会",
    date: "2027-04-09",
    endDate: "2027-04-11",
    startTime: "19:30",
    hasExactStartTime: false,
    startDayUnix: 1807200000,
    startTimeUnix: 1807270200,
    endDayUnix: 1807372800,
    venueName: "武汉体育中心主体育场",
    approvalNo: "420100522026000370",
    approvalSourcePlatform: "武汉市文化和旅游局",
    approvalType: "new",
    eventCategory: "concert",
    artists: [{ name: "周杰伦", tier: "headliner", isNewlyAdded: false }],
    setlist: [],
  };
  const permitPages = buildApprovedShowPosterPages(permitOnly);
  assert.equal(permitPages.length, 1);
  assert.match(permitPages[0].html, /政务许可摘要/);
  assert.match(permitPages[0].html, /420100522026000370/);
  assert.doesNotMatch(permitPages[0].html, /0 首/);

  const permitCopy = generateSocialCopyPack(permitOnly);
  for (const title of permitCopy.xiaohongshu.titles) {
    assert.ok(xhsTitleUnits(title) <= 20, `permit-only title exceeded 20 units: ${title}`);
    assert.doesNotMatch(title, /0首/);
  }
});

test("copywriter produces <=20 char Xiaohongshu titles, link-free body, pinned comment and Weibo/WeChat copy", async () => {
  for (const file of ["sh-2026-6635.json", "zj-2025-0693.json", "bj-2027-0501.json"]) {
    const show = await loadFixture(file);
    const pack = generateSocialCopyPack(show);
    assert.equal(pack.xiaohongshu.titles.length, 3);
    for (const title of pack.xiaohongshu.titles) {
      assert.ok(xhsTitleUnits(title) <= 20, `title exceeded 20 XHS units: ${title}`);
    }
    assert.doesNotMatch(pack.xiaohongshu.body, /https?:\/\//);
    assert.match(pack.xiaohongshu.pinnedComment, /App Store 搜「开场前」/);
    assert.match(pack.weibo.text, /https:\/\/beforeshow\.doublewaterapps\.com\/s\//);
    assert.match(pack.wechatGroup.text, /https:\/\/beforeshow\.doublewaterapps\.com\/s\//);
  }
});

import assert from "node:assert/strict";
import test from "node:test";
import { onRequestGet, showFromToken } from "../functions/s/[token].js";

function tokenFor(overrides = {}) {
  const payload = {
    v: 1,
    n: "任贤齐「齐迹2026」巡回演唱会 - 上海站",
    d: 1796486400,
    t: 1796554800,
    z: "Asia/Shanghai",
    s: 28800,
    c: "上海",
    l: "梅赛德斯-奔驰文化中心",
    va: "浦东新区世博大道1200号",
    a: ["任贤齐"],
    aid: "sh-2026-6635",
    ...overrides,
  };
  return Buffer.from(JSON.stringify(payload)).toString("base64url");
}

function mockRequest(headers = {}) {
  return { headers: new Headers({ "Accept-Language": "zh-CN", ...headers }) };
}

test("showFromToken parses artists, street address and approval ID", () => {
  const decoded = showFromToken(tokenFor());
  assert.deepEqual(decoded.a, ["任贤齐"]);
  assert.equal(decoded.va, "浦东新区世博大道1200号");
  assert.equal(decoded.aid, "sh-2026-6635");
});

test("approval page renders amendment summary, address and setlist preview", async () => {
  const token = tokenFor();
  const response = await onRequestGet({
    request: mockRequest(),
    params: { token },
    loadApproval: async id => {
      assert.equal(id, "sh-2026-6635");
      return {
        _id: "sh-2026-6635",
        amendmentSummary: "新增1名参演人员及6首报批曲目",
        artists: [{ name: "任贤齐" }],
        setlist: Array.from({ length: 8 }, (_, idx) => ({
          order: idx + 1,
          title: idx === 0 ? "心太软" : `曲目${idx + 1}`,
          isNewlyAdded: idx === 5,
        })),
      };
    },
  });

  const html = await response.text();
  assert.equal(response.status, 200);
  assert.match(html, /approvals\/covers\/sh-2026-6635\.jpg/);
  assert.match(html, /浦东新区世博大道1200号/);
  assert.match(html, /class="artist-chip">任贤齐</);
  assert.match(html, /批文变更 · 新增1名参演人员及6首报批曲目/);
  assert.match(html, /报批歌单预览/);
  assert.match(html, /心太软/);
  assert.match(html, /共 8 首报批曲目/);
  assert.doesNotMatch(html, /曲目7/);
});

test("approval lookup failure degrades gracefully", async () => {
  const token = tokenFor({
    va: "延庆区百康路1号",
    a: ["万能青年旅店 & Friends", "  ", "草东没有派对"],
    aid: "bj-2027-0501",
  });
  const response = await onRequestGet({
    request: mockRequest(),
    params: { token },
    loadApproval: async () => {
      throw new Error("unavailable");
    },
  });
  const html = await response.text();
  assert.equal(response.status, 200);
  assert.match(html, /万能青年旅店 &amp; Friends/);
  assert.match(html, /延庆区百康路1号/);
  assert.doesNotMatch(html, /报批歌单预览/);
});

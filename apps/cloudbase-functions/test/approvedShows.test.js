import assert from "node:assert/strict";
import fs from "node:fs/promises";
import path from "node:path";
import test from "node:test";
import { fileURLToPath } from "node:url";
import { handleGetApprovedShow, main as getApprovedMain } from "../src/functions/getApprovedShow/entry.js";
import { main as syncMain } from "../src/functions/syncApprovedShows/entry.js";
import { cleanSongTitle, normalizeApprovedShow } from "../src/functions/syncApprovedShows/extractor.js";
import { isLikelyShowApprovalTitle } from "../src/functions/syncApprovedShows/noiseFilter.js";
import {
  DEFAULT_GOV_WATCHLIST,
  isOfficialGovCnUrl,
  parseBeijingListHtml,
  parseProvincialTableHtml,
  parseShanghaiApprovalHtml,
} from "../src/functions/syncApprovedShows/scrapers.js";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const FIXTURES_DIR = path.resolve(__dirname, "../../../docs/specs/approved-shows/fixtures");

test("noiseFilter blocks administrative and bar residency entries", () => {
  assert.equal(isLikelyShowApprovalTitle("批准某网络技术有限公司申请设立经营性互联网文化单位(延续)"), false);
  assert.equal(isLikelyShowApprovalTitle("批准某展览公司申请从海外进口4件艺术品(申请)"), false);
  assert.equal(isLikelyShowApprovalTitle("批准某传媒有限公司申请举办外籍歌手驻场演出(申请)"), false);
  assert.equal(isLikelyShowApprovalTitle("批准某传媒有限公司申请举办金弦2026北京专场"), true);
});

test("Beijing, Shanghai and nationwide provincial table parsers extract clean show items", () => {
  const bjHtml = `
    <ul>
      <li><a href="/cms/content?id=1">批准某公司申请设立经营性互联网文化单位(延续)</a></li>
      <li><a href="/cms/content?id=2">批准温州市意格文化发展有限公司申请举办午夜乒乓专场北京站(申请)</a></li>
    </ul>
  `;
  const list = parseBeijingListHtml(bjHtml);
  assert.equal(list.length, 1);
  assert.match(list[0].title, /午夜乒乓专场北京站/);

  const shHtml = `
    <div>受理编号：00202605861715 批文号：沪文旅许[2026]6635号</div>
    <div>许可事项：举办涉港澳营业性演出审批 变更</div>
    <div>演出名称：任贤齐《齐迹2026》巡回演唱会-上海站增加1名演员和6首曲目 原批文号：沪文旅许[2026]5370号</div>
    <div>2026-11-18</div>
  `;
  const parsed = parseShanghaiApprovalHtml(shHtml, "/sh/doc/6635");
  assert.equal(parsed.approvalNoHint, "沪文旅许[2026]6635号");
  assert.equal(parsed.parentApprovalNoHint, "沪文旅许[2026]5370号");
  assert.equal(parsed.approvalDateHint, "2026-11-18");

  const cdTableHtml = `
    <table>
      <tr><th>许可决定编号</th><th>行政相对人</th><th>演出名称</th><th>场馆</th></tr>
      <tr><td>510100522026000861</td><td>某演出公司</td><td>《MAGICMAN 2》王嘉尔世界巡回演唱会成都站</td><td>五粮液文化体育中心</td></tr>
      <tr><td>510100522026000862</td><td>某酒吧</td><td>外籍歌手驻场演出</td><td>某酒吧</td></tr>
    </table>
  `;
  const tableItems = parseProvincialTableHtml(cdTableHtml, {
    cityHint: "成都",
    sourcePlatform: "成都市文化广电旅游局",
    sourceUrl: "/chengdu/batch-1126",
  });
  assert.equal(tableItems.length, 1);
  assert.equal(tableItems[0].cityHint, "成都");
  assert.equal(tableItems[0].approvalNoHint, "510100522026000861");
  assert.match(tableItems[0].rawTitle, /王嘉尔世界巡回演唱会成都站/);
});

test("cleanSongTitle removes brackets and Chinese glosses on foreign titles", () => {
  assert.equal(cleanSongTitle("《ROAR（咆哮）》"), "ROAR");
  assert.equal(cleanSongTitle("《I'M HIS, HE'S MINE（我属于他，他属于我）》"), "I'M HIS, HE'S MINE");
  assert.equal(cleanSongTitle("《心太软》"), "心太软");
});

test("normalizeApprovedShow computes timestamps and shareUrl accurately", async () => {
  const fixture = JSON.parse(await fs.readFile(path.join(FIXTURES_DIR, "sh-2026-6635.json"), "utf8"));
  const normalized = normalizeApprovedShow({
    ...fixture,
    city: "上海市",
    setlist: [{ title: "《ROAR（咆哮）》", isNewlyAdded: true }],
  });
  assert.equal(normalized.city, "上海");
  assert.equal(normalized._id, "sh-2026-6635");
  assert.equal(normalized.startDayUnix, 1796486400);
  assert.equal(normalized.startTimeUnix, 1796554800);
  assert.equal(normalized.setlist[0].title, "ROAR");
  assert.equal(normalized.setlist[0].artistName, "任贤齐");
  assert.match(normalized.shareUrl, /^https:\/\/beforeshow\.doublewaterapps\.com\/s\//);
});

test("syncApprovedShows and getApprovedShow handle store round-trip, auth, urls crawl and list mode", async () => {
  const db = new Map();
  const fixture = JSON.parse(await fs.readFile(path.join(FIXTURES_DIR, "bj-2027-0501.json"), "utf8"));
  const shFixture = JSON.parse(await fs.readFile(path.join(FIXTURES_DIR, "sh-2026-6635.json"), "utf8"));

  process.env.APPROVAL_SYNC_TOKEN = "secret-sync-123";
  try {
    const unauthorized = await syncMain({ items: [] });
    assert.equal(unauthorized.ok, false);
    assert.equal(unauthorized.statusCode, 401);

    const syncRes = await syncMain({
      headers: { "x-sync-token": "secret-sync-123" },
      items: [
        { title: "批准某公司申请设立经营性互联网文化单位", plainText: "..." },
        { rawTitle: fixture.rawApprovalTitle, extracted: fixture },
      ],
      urls: [
        { url: DEFAULT_GOV_WATCHLIST[1].url, sourceType: "shanghai" },
        { url: "invalid-third-party-source", sourceType: "shanghai" },
      ],
    }, {}, {
      httpGetText: async () => "<div>批文号：沪文旅许[2026]6635号</div><div>演出名称：任贤齐上海站演唱会 原批文号：沪文旅许[2026]5370号</div><div>2026-11-18</div>",
      callExtractor: async () => shFixture,
      upsertShow: async show => { db.set(show._id, show); },
    });

    assert.equal(syncRes.ok, true);
    assert.equal(syncRes.savedCount, 2);
    assert.equal(syncRes.skippedCount, 2);
    assert.ok(syncRes.skipped.some(s => s.reason === "non_gov_domain"));
    assert.ok(DEFAULT_GOV_WATCHLIST.every(item => isOfficialGovCnUrl(item.url)));

    let polledCount = 0;
    const timerRes = await syncMain({ Type: "Timer", TriggerName: "twiceDailyGovSync" }, {}, {
      httpGetText: async () => {
        polledCount += 1;
        return "<table><tr><th>许可决定编号</th><th>主体</th><th>演出名称</th><th>场地</th></tr></table>";
      },
      callExtractor: async () => shFixture,
      upsertShow: async show => { db.set(show._id, show); },
    });
    assert.equal(timerRes.ok, true);
    assert.equal(timerRes.trigger, "timer");
    assert.equal(polledCount, DEFAULT_GOV_WATCHLIST.length);
  } finally {
    delete process.env.APPROVAL_SYNC_TOKEN;
  }

  assert.equal((await handleGetApprovedShow("BAD ID!", { loadById: async id => db.get(id) })).status, 400);
  assert.equal((await handleGetApprovedShow("sh-9999-0000", { loadById: async id => db.get(id) })).status, 404);

  const hit = await handleGetApprovedShow("bj-2027-0501", { loadById: async id => db.get(id) });
  assert.equal(hit.status, 200);
  assert.equal(hit.body.show.name, "2027 北京超级草莓音乐节");

  const listRes = await getApprovedMain(
    { queryStringParameters: { list: "recent", status: "pending_review", limit: "10" } },
    {},
    { listRecent: async () => [...db.values()] }
  );
  assert.equal(listRes.statusCode, 200);
  const parsedBody = JSON.parse(listRes.body);
  assert.equal(parsedBody.ok, true);
  assert.equal(parsedBody.count, 2);
});

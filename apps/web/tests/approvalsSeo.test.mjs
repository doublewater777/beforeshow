import assert from "node:assert/strict";
import fs from "node:fs/promises";
import os from "node:os";
import path from "node:path";
import test from "node:test";
import {
  buildApprovalsSeoPages,
  citySlugOf,
  renderCitySeoPage,
  renderShowSeoPage,
  renderSitemapXml,
} from "../scripts/build-approvals-seo.mjs";

const SAMPLE_SHOW = {
  _id: "gz-2026-alin-01",
  name: 'A-Lin 2026 "歌迹" 巡回演唱会 <广州站>',
  city: "广州",
  region: "华南",
  date: "2026-12-26",
  endDate: "2026-12-27",
  startTime: "19:30",
  venueName: "广州宝能观致文化中心",
  venueAddress: "广州市黄埔区大沙地东路",
  approvalNo: "粤文旅演〔2026〕0988号",
  approvalSourcePlatform: "广东省文化和旅游厅",
  approvalSourceURL: "https://whly.gd.gov.cn/notice/0988",
  artists: [{ name: "A-Lin" }, { name: "黄丽玲" }],
  setlist: [
    { order: 1, title: "给我一个理由忘记", artistName: "A-Lin" },
    { order: 2, title: "失恋无罪", artistName: "A-Lin", isNewlyAdded: true },
  ],
  coverImageURL: "https://beforeshow.doublewaterapps.com/approvals/covers/gz-2026-alin-01.jpg",
  shareToken: "abc123token",
};

test("citySlugOf maps Chinese hot cities to clean ASCII slugs and handles unknown cities deterministically", () => {
  assert.equal(citySlugOf("上海"), "shanghai");
  assert.equal(citySlugOf("广州"), "guangzhou");
  assert.equal(citySlugOf("西安"), "xian");
  const unknown = citySlugOf("景德镇");
  assert.match(unknown, /^city-[0-9a-f]+$/);
  assert.equal(citySlugOf("景德镇"), unknown);
});

test("renderShowSeoPage renders escaped HTML, MusicEvent JSON-LD, setlist, and App Store CTA", () => {
  const html = renderShowSeoPage(SAMPLE_SHOW, {
    siteOrigin: "https://beforeshow.doublewaterapps.com",
    relatedShows: [],
  });

  assert.match(html, /<title>.*广州.*报批歌单.*开场前 BeforeShow<\/title>/);
  assert.match(html, /rel="canonical" href="https:\/\/beforeshow\.doublewaterapps\.com\/approvals\/show\/gz-2026-alin-01\/"/);
  assert.doesNotMatch(html, /<广州站>/);
  assert.match(html, /&lt;广州站&gt;/);
  assert.match(html, /"@type":"MusicEvent"/);
  assert.match(html, /给我一个理由忘记/);
  assert.match(html, /失恋无罪/);
  assert.match(html, /\/s\/abc123token/);
  assert.match(html, /https:\/\/apps\.apple\.com\/app\/id6780078298/);
  assert.match(html, /https:\/\/whly\.gd\.gov\.cn\/notice\/0988/);
});

test("renderCitySeoPage lists city shows with ItemList JSON-LD and cross-city links", () => {
  const html = renderCitySeoPage("广州", [SAMPLE_SHOW], {
    siteOrigin: "https://beforeshow.doublewaterapps.com",
    allCities: [
      { city: "广州", slug: "guangzhou", count: 1 },
      { city: "上海", slug: "shanghai", count: 12 },
    ],
  });

  assert.match(html, /<title>广州.*官方过审演唱会.*开场前 BeforeShow<\/title>/);
  assert.match(html, /"@type":"ItemList"/);
  assert.match(html, /\/approvals\/show\/gz-2026-alin-01\//);
  assert.match(html, /\/approvals\/city\/shanghai\//);
});

test("renderSitemapXml includes static routes, approvals hub, city hubs, and show detail URLs", () => {
  const xml = renderSitemapXml({
    siteOrigin: "https://beforeshow.doublewaterapps.com",
    lastmod: "2026-12-11",
    cities: [{ city: "广州", slug: "guangzhou", count: 1 }],
    shows: [SAMPLE_SHOW],
  });

  assert.match(xml, /<loc>https:\/\/beforeshow\.doublewaterapps\.com\/<\/loc>/);
  assert.match(xml, /<loc>https:\/\/beforeshow\.doublewaterapps\.com\/approvals\/<\/loc>/);
  assert.match(xml, /<loc>https:\/\/beforeshow\.doublewaterapps\.com\/approvals\/city\/guangzhou\/<\/loc>/);
  assert.match(xml, /<loc>https:\/\/beforeshow\.doublewaterapps\.com\/approvals\/show\/gz-2026-alin-01\/<\/loc>/);
});

test("buildApprovalsSeoPages writes show pages, city pages, and sitemap into target public dir", async () => {
  const tmpDir = await fs.mkdtemp(path.join(os.tmpdir(), "bs-seo-test-"));
  try {
    const summary = await buildApprovalsSeoPages([SAMPLE_SHOW], {
      publicDir: tmpDir,
      siteOrigin: "https://beforeshow.doublewaterapps.com",
      lastmod: "2026-12-11",
    });

    assert.equal(summary.showPageCount, 1);
    assert.equal(summary.cityPageCount, 1);

    const showHtml = await fs.readFile(path.join(tmpDir, "approvals/show/gz-2026-alin-01/index.html"), "utf8");
    const cityHtml = await fs.readFile(path.join(tmpDir, "approvals/city/guangzhou/index.html"), "utf8");
    const sitemap = await fs.readFile(path.join(tmpDir, "sitemap.xml"), "utf8");

    assert.match(showHtml, /广州宝能观致文化中心/);
    assert.match(cityHtml, /广州/);
    assert.match(sitemap, /gz-2026-alin-01/);
  } finally {
    await fs.rm(tmpDir, { recursive: true, force: true });
  }
});

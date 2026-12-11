import test from "node:test";
import assert from "node:assert/strict";
import { handleParseShowLinkRequest } from "../functions/api/parse-show-link.js";

function postRequest(body) {
  return new Request("https://beforeshow.doublewaterapps.com/api/parse-show-link", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify(body)
  });
}

test("parse-show-link rejects missing app authentication", async () => {
  const res = await handleParseShowLinkRequest(postRequest({ url: "https://dice.fm/event/abc" }), {});
  assert.equal(res.status, 401);
  const data = await res.json();
  assert.equal(data.ok, false);
  assert.equal(data.error.code, "APP_AUTH_REQUIRED");
});

test("parse-show-link parses Eventbrite structured JSON-LD from overseas edge", async () => {
  const html = `<html><head><script type="application/ld+json">${JSON.stringify({
    "@type": "MusicEvent",
    name: "Sunset Rollercoaster Live in London",
    startDate: "2026-09-18T20:00:00+01:00",
    location: {
      "@type": "Place",
      name: "O2 Forum Kentish Town",
      address: { addressLocality: "London", streetAddress: "9-17 Highgate Rd" }
    },
    performer: [{ name: "Sunset Rollercoaster" }],
    image: "https://img.evbuc.com/sunset.jpg"
  })}</script></head><body></body></html>`;

  const res = await handleParseShowLinkRequest(
    postRequest({
      appInstanceId: "inst-1",
      appSignature: "sig-1",
      url: "https://www.eventbrite.co.uk/e/sunset-rollercoaster-tickets-123456789012"
    }),
    {},
    {
      fetch: async () => ({
        ok: true,
        status: 200,
        text: async () => html
      })
    }
  );

  assert.equal(res.status, 200);
  const data = await res.json();
  assert.equal(data.ok, true);
  assert.equal(data.draft.source, "eventbrite");
  assert.equal(data.draft.name, "Sunset Rollercoaster Live in London");
  assert.equal(data.draft.city, "London");
  assert.equal(data.draft.date, "2026-09-18");
  assert.equal(data.draft.startTime, "20:00");
});

test("parse-show-link uses Ticketmaster Discovery API for Live Nation when key is set", async () => {
  let calledUrl = "";
  const res = await handleParseShowLinkRequest(
    postRequest({
      appInstanceId: "inst-1",
      appSignature: "sig-1",
      url: "https://www.livenation.com/event/vvG1zZ9123456/radiohead"
    }),
    { TICKETMASTER_API_KEY: "tm-secret-key" },
    {
      fetch: async (url) => {
        calledUrl = String(url);
        return {
          ok: true,
          status: 200,
          json: async () => ({
            id: "vvG1zZ9123456",
            name: "Radiohead Live",
            dates: {
              timezone: "America/Los_Angeles",
              start: { localDate: "2026-10-12", localTime: "19:30:00", dateTime: "2026-10-13T02:30:00Z" }
            },
            _embedded: {
              venues: [{ name: "Hollywood Bowl", city: { name: "Los Angeles" } }],
              attractions: [{ name: "Radiohead" }]
            }
          })
        };
      }
    }
  );

  assert.equal(res.status, 200);
  assert.match(calledUrl, /app\.ticketmaster\.com\/discovery\/v2\/events\/vvG1zZ9123456/);
  const data = await res.json();
  assert.equal(data.ok, true);
  assert.equal(data.draft.source, "livenation");
  assert.equal(data.draft.name, "Radiohead Live");
  assert.equal(data.draft.city, "Los Angeles");
});

test("parse-show-link parses KKTIX / Pia APAC pages from overseas edge", async () => {
  const kktixHtml = `<html><head><title>落日飛車 台北專場 - KKTIX</title></head><body>
    <h1>落日飛車 台北專場</h1>
    <p>2026/09/20 19:30</p>
    <p>台北 | Zepp New Taipei</p>
  </body></html>`;

  const res = await handleParseShowLinkRequest(
    postRequest({
      appInstanceId: "inst-1",
      appSignature: "sig-1",
      url: "https://justlive.kktix.cc/events/sunset-taipei-2026"
    }),
    {},
    {
      fetch: async () => ({
        ok: true,
        status: 200,
        text: async () => kktixHtml
      })
    }
  );

  assert.equal(res.status, 200);
  const data = await res.json();
  assert.equal(data.ok, true);
  assert.equal(data.draft.source, "kktix");
  assert.equal(data.draft.name, "落日飛車 台北專場");
  assert.equal(data.draft.city, "台北");
  assert.equal(data.draft.date, "2026-09-20");
  assert.equal(data.draft.startTime, "19:30");
});

test("parse-show-link rejects domestic links with UNSUPPORTED_PLATFORM", async () => {
  const res = await handleParseShowLinkRequest(
    postRequest({
      appInstanceId: "inst-1",
      appSignature: "sig-1",
      url: "https://detail.damai.cn/item.htm?id=12345678"
    }),
    {}
  );
  assert.equal(res.status, 200);
  const data = await res.json();
  assert.equal(data.ok, false);
  assert.equal(data.error.code, "UNSUPPORTED_PLATFORM");
});

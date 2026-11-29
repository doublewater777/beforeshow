import assert from "node:assert/strict";
import test from "node:test";
import { formatDuration, onRequestGet, searchArtistVideos } from "../functions/api/artist-videos.js";

function fakeFetch(requested = []) {
  return async (url) => {
    requested.push(url);
    if (url.includes("/search?")) {
      return Response.json({
        items: [
          { id: { videoId: "a1" }, snippet: { title: "Phoebe Bridgers - Motion Sickness (Live at Glastonbury)", channelTitle: "BBC Music", thumbnails: { high: { url: "https://i.ytimg.com/a1.jpg" } } } },
          { id: { videoId: "b2" }, snippet: { title: "Unrelated &amp; random", channelTitle: "Someone" } },
          { id: { videoId: "c3" }, snippet: { title: "Kyoto", channelTitle: "Phoebe Bridgers" } },
        ],
      });
    }
    return Response.json({
      items: [
        { id: "a1", contentDetails: { duration: "PT4M5S" }, statistics: { viewCount: "1200000" } },
        { id: "c3", contentDetails: { duration: "PT1H2M3S" }, statistics: { viewCount: "7" } },
      ],
    });
  };
}

test("keeps only videos that name the artist, with durations and plays", async () => {
  const requested = [];
  const videos = await searchArtistVideos("Phoebe Bridgers", { apiKey: "k", fetch: fakeFetch(requested) });

  assert.deepEqual(videos.map((video) => video.id), ["a1", "c3"]);
  assert.equal(videos[0].duration, "4:05");
  assert.equal(videos[0].playCount, 1200000);
  assert.equal(videos[0].coverURL, "https://i.ytimg.com/a1.jpg");
  assert.equal(new URL(requested[0]).searchParams.get("q"), "Phoebe Bridgers live");
  assert.equal(new URL(requested[1]).searchParams.get("id"), "a1,c3");
});

test("formats ISO durations", () => {
  assert.equal(formatDuration("PT1H2M3S"), "1:02:03");
  assert.equal(formatDuration("PT45S"), "0:45");
  assert.equal(formatDuration("P1D"), "");
});

test("rejects empty queries and reports a missing key", async () => {
  const request = (q) => ({ request: new Request(`https://beforeshow.doublewaterapps.com/api/artist-videos?q=${q}`), env: {} });
  assert.equal((await onRequestGet(request(""))).status, 400);
  assert.equal((await onRequestGet(request("Phoebe"))).status, 503);
});

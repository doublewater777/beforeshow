import test from "node:test";
import assert from "node:assert/strict";
import {
  aggregateSetlistFmShows,
  handleArtistSetlistRequest
} from "../functions/api/artist-setlist.js";

test("aggregateSetlistFmShows ranks recurring tour songs and ignores tape tracks", () => {
  const result = aggregateSetlistFmShows([
    {
      artist: { name: "Sunset Rollercoaster" },
      tour: { name: "Infinity Sunset Tour" },
      sets: {
        set: [
          { song: [{ name: "Intro", tape: true }, { name: "My Jinji" }, { name: "Burgundy Red" }] },
          { encore: 1, song: [{ name: "Greedy" }] }
        ]
      }
    },
    {
      artist: { name: "Sunset Rollercoaster" },
      tour: { name: "Infinity Sunset Tour" },
      sets: {
        set: [
          { song: [{ name: "My Jinji" }, { name: "Vanilla" }] }
        ]
      }
    }
  ], "Sunset Rollercoaster");

  assert.equal(result.tourName, "Infinity Sunset Tour");
  assert.equal(result.showCount, 2);
  assert.equal(result.songs[0].title, "My Jinji");
  assert.equal(result.songs[0].playCount, 2);
  assert.equal(result.songs.some((s) => s.title === "Intro"), false);
});

test("artist-setlist falls back to iTunes top tracks when Setlist.fm key is absent", async () => {
  const req = new Request("https://beforeshow.doublewaterapps.com/api/artist-setlist?artist=Oasis&country=US");
  const res = await handleArtistSetlistRequest(req, {}, {
    fetch: async () => ({
      ok: true,
      status: 200,
      json: async () => ({
        results: [
          { artistName: "Oasis", trackName: "Wonderwall", trackId: 1001 },
          { artistName: "Oasis", trackName: "Don't Look Back in Anger", trackId: 1002 },
          { artistName: "Oasis", trackName: "Wonderwall", trackId: 1003 }
        ]
      })
    })
  });

  assert.equal(res.status, 200);
  const body = await res.json();
  assert.equal(body.ok, true);
  assert.equal(body.source, "itunes_top");
  assert.deepEqual(body.songs.map((s) => s.title), ["Wonderwall", "Don't Look Back in Anger"]);
});

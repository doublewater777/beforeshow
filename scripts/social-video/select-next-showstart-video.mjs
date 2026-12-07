#!/usr/bin/env node
// Selects the next unpublished live music concert from ShowStart hot cities (rotating across
// 10 major Chinese cities, walking each city's list top-to-bottom without repeating), resolves
// real Apple Music/iTunes albums + 30s preview audio, records a 15s 60fps iPhone 18 Pro native
// BeforeShow video (冲天抛洒 -> 当前现场 -> 足迹·全部现场), extracts a 冲天抛洒 cover image,
// and emits ready-to-publish Xiaohongshu + Weibo payloads.
//
// Usage:
//   node scripts/social-video/select-next-showstart-video.mjs [--city 上海] [--activity-id 314087] [--dry-run] [--rebuild]
//   node scripts/social-video/select-next-showstart-video.mjs --mark-posted --activity-id <id> [--note-id <xhsId>] [--weibo-url <url>]

import { existsSync } from "node:fs";
import fs from "node:fs/promises";
import os from "node:os";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { generateShowStartVideoCopy } from "./copy-builder.mjs";
import {
  HOT_CITIES,
  downloadAssetToFile,
  fetchEnrichedShowStartEvent,
  fetchShowStartCityShows,
  loadOrBuildFootprintsPool,
  normalizeText,
  resolveShowITunesAssets,
} from "./showstart-client.mjs";
import { evaluateSystemHealth, sampleSystemHealth } from "./system-health.mjs";
import { recordShowcaseVideo } from "./video-recorder.mjs";

const SHARED_LOCAL_SHARE = "/Users/yangpan/.local/share";
const DEFAULT_STATE_ROOT = existsSync(SHARED_LOCAL_SHARE)
  ? path.join(SHARED_LOCAL_SHARE, "beforeshow-social")
  : path.join(os.homedir(), ".beforeshow-xhs");

export function resolveStatePaths(stateRoot = process.env.BEFORESHOW_XHS_HOME || DEFAULT_STATE_ROOT) {
  return {
    stateRoot,
    ledgerPath: path.join(stateRoot, "showstart-video-ledger.json"),
    stagingRoot: path.join(stateRoot, "staging-video"),
  };
}

export async function readLedger(ledgerPath) {
  try {
    const parsed = JSON.parse(await fs.readFile(ledgerPath, "utf8"));
    return {
      cityCursor: Number.isInteger(parsed.cityCursor) ? parsed.cityCursor : 0,
      history: Array.isArray(parsed.history) ? parsed.history : [],
      skipped: parsed.skipped && typeof parsed.skipped === "object" ? parsed.skipped : {},
    };
  } catch {
    return { cityCursor: 0, history: [], skipped: {} };
  }
}

export async function writeLedger(ledgerPath, ledger) {
  await fs.mkdir(path.dirname(ledgerPath), { recursive: true });
  await fs.writeFile(ledgerPath, JSON.stringify(ledger, null, 2) + "\n", "utf8");
}

function artistCityKey(show) {
  const mainArtist = normalizeText(show.artists?.[0]?.name || show.title);
  const city = normalizeText(show.city);
  return `${city}:${mainArtist}`;
}

export function buildCityScanOrder(ledger, forcedCity = null) {
  if (forcedCity) {
    const match = HOT_CITIES.find(c => c.name === forcedCity || c.code === forcedCity);
    if (!match) {
      throw new Error(`Unknown city "${forcedCity}". Supported: ${HOT_CITIES.map(c => c.name).join(", ")}`);
    }
    return [match];
  }
  const start = ((ledger.cityCursor % HOT_CITIES.length) + HOT_CITIES.length) % HOT_CITIES.length;
  return [...HOT_CITIES.slice(start), ...HOT_CITIES.slice(0, start)];
}

export async function selectNextShowStartCandidate({
  ledger,
  forcedCity = null,
  forcedActivityId = null,
  minAlbums = 4,
  maxPagesPerCity = 2,
}) {
  const postedIds = new Set(ledger.history.map(item => String(item.activityId)));
  const postedArtistCityKeys = new Set(ledger.history.map(item => item.artistCityKey).filter(Boolean));
  const newlySkipped = {};

  if (forcedActivityId) {
    const enriched = await fetchEnrichedShowStartEvent({ activityId: String(forcedActivityId) });
    const itunes = await resolveShowITunesAssets(enriched, { minAlbums });
    if (!itunes) {
      throw new Error(`Forced activityId ${forcedActivityId} (${enriched.title}) lacks sufficient Apple Music albums (>=${minAlbums}) or preview audio.`);
    }
    return {
      show: enriched,
      itunes,
      cityIndex: HOT_CITIES.findIndex(c => c.name === enriched.city),
      newlySkipped,
    };
  }

  const cities = buildCityScanOrder(ledger, forcedCity);

  for (const city of cities) {
    for (let pageNo = 1; pageNo <= maxPagesPerCity; pageNo += 1) {
      const candidates = await fetchShowStartCityShows({
        cityCode: city.code,
        cityName: city.name,
        pageNo,
      });

      for (const candidate of candidates) {
        const id = String(candidate.activityId);
        if (postedIds.has(id)) continue;
        if (ledger.skipped[id]) continue;

        let enriched;
        try {
          enriched = await fetchEnrichedShowStartEvent(candidate);
        } catch {
          continue;
        }

        if (!enriched.coverImageURL || enriched.artists.length === 0) {
          newlySkipped[id] = { reason: "missing_cover_or_artist", title: enriched.title, at: new Date().toISOString() };
          continue;
        }

        const dedupeArtistCity = artistCityKey(enriched);
        if (postedArtistCityKeys.has(dedupeArtistCity)) {
          continue;
        }

        const itunes = await resolveShowITunesAssets(enriched, { minAlbums });
        if (!itunes) {
          newlySkipped[id] = {
            reason: "insufficient_itunes_catalog",
            title: enriched.title,
            artists: enriched.artists.map(a => a.name),
            at: new Date().toISOString(),
          };
          continue;
        }

        return {
          show: enriched,
          itunes,
          cityIndex: HOT_CITIES.findIndex(c => c.code === city.code),
          newlySkipped,
        };
      }
    }
  }

  return { exhausted: true, newlySkipped };
}

async function downloadShowMediaAssets({ stagingDir, show, itunes }) {
  const mediaDir = path.join(stagingDir, "media");
  await fs.mkdir(mediaDir, { recursive: true });

  const coverExt = show.coverImageURL.toLowerCase().includes(".png") ? "png" : "jpg";
  const localShowCover = await downloadAssetToFile(
    show.coverImageURL,
    path.join(mediaDir, `show-cover.${coverExt}`),
    { maxImageDimension: 1000 }
  );

  const localArtists = [];
  for (let i = 0; i < itunes.artists.length; i += 1) {
    const artist = itunes.artists[i];
    const localAvatar = artist.avatarURL
      ? await downloadAssetToFile(artist.avatarURL, path.join(mediaDir, `artist-${i}.jpg`), { maxImageDimension: 240 })
      : null;
    localArtists.push({
      name: artist.name,
      appleMusicArtistID: artist.appleMusicArtistID,
      avatarURL: localAvatar ? `file://${localAvatar}` : null,
    });
  }

  const localAlbums = [];
  for (let i = 0; i < itunes.albums.length; i += 1) {
    const album = itunes.albums[i];
    const localArt = await downloadAssetToFile(album.artworkURL, path.join(mediaDir, `album-${i}.jpg`), { maxImageDimension: 512 });
    if (!localArt) continue;
    localAlbums.push({
      id: album.id,
      title: album.title,
      artistID: album.artistID,
      artistName: album.artistName,
      artworkURL: `file://${localArt}`,
      releaseDateISO: album.releaseDateISO,
      trackCount: album.trackCount,
      trackTitles: album.trackTitles,
    });
  }

  const audioPath = itunes.previewSong?.previewUrl
    ? await downloadAssetToFile(itunes.previewSong.previewUrl, path.join(mediaDir, "bgm-preview.m4a"))
    : null;

  return {
    localShowCoverURL: localShowCover ? `file://${localShowCover}` : show.coverImageURL,
    localArtists,
    localAlbums,
    audioPath,
  };
}

async function main() {
  const args = process.argv.slice(2);
  const getOpt = flag => {
    const idx = args.indexOf(flag);
    return idx !== -1 && args[idx + 1] ? args[idx + 1] : null;
  };

  const { stateRoot, ledgerPath, stagingRoot } = resolveStatePaths();
  const ledger = await readLedger(ledgerPath);

  if (args.includes("--mark-posted")) {
    const activityId = getOpt("--activity-id");
    if (!activityId) {
      throw new Error("--mark-posted requires --activity-id <id>");
    }
    const noteId = getOpt("--note-id") || null;
    const weiboUrl = getOpt("--weibo-url") || null;

    // Read staging manifest if available so ledger records full show metadata & advances cityCursor.
    let manifest = null;
    try {
      manifest = JSON.parse(await fs.readFile(path.join(stagingRoot, String(activityId), "manifest.json"), "utf8"));
    } catch {
      // optional
    }

    const exists = ledger.history.some(item => String(item.activityId) === String(activityId));
    if (!exists) {
      ledger.history.push({
        activityId: String(activityId),
        title: manifest?.show?.title || getOpt("--title") || "",
        city: manifest?.show?.city || getOpt("--city") || "",
        artist: manifest?.show?.artists?.[0]?.name || "",
        artistCityKey: manifest?.show ? artistCityKey(manifest.show) : null,
        date: manifest?.show?.date || "",
        noteId,
        weiboUrl,
        publishedAt: new Date().toISOString(),
      });
    }
    if (Number.isInteger(manifest?.cityIndex) && manifest.cityIndex >= 0) {
      ledger.cityCursor = (manifest.cityIndex + 1) % HOT_CITIES.length;
    } else {
      ledger.cityCursor = (ledger.cityCursor + 1) % HOT_CITIES.length;
    }

    await writeLedger(ledgerPath, ledger);
    console.log(
      JSON.stringify(
        {
          ok: true,
          marked: true,
          activityId: String(activityId),
          nextCity: HOT_CITIES[ledger.cityCursor].name,
          totalPosted: ledger.history.length,
        },
        null,
        2
      )
    );
    return;
  }

  if (args.includes("--check-health")) {
    const snapshot = await sampleSystemHealth();
    const verdict = evaluateSystemHealth(snapshot);
    console.log(JSON.stringify({ ok: verdict.ok, reasons: verdict.reasons, snapshot }, null, 2));
    process.exit(verdict.ok ? 0 : 1);
  }

  const forcedCity = getOpt("--city");
  const forcedActivityId = getOpt("--activity-id");
  const minAlbums = Number(getOpt("--min-albums") || "4");
  const dryRun = args.includes("--dry-run");
  const rebuild = args.includes("--rebuild");
  const forceRecord = args.includes("--force-record");
  const keepSimulatorBooted = args.includes("--keep-sim-booted");

  const selection = await selectNextShowStartCandidate({
    ledger,
    forcedCity,
    forcedActivityId,
    minAlbums,
  });

  // Persist skipped cache so subsequent runs skip cold shows without re-querying iTunes.
  if (Object.keys(selection.newlySkipped || {}).length > 0) {
    ledger.skipped = { ...ledger.skipped, ...selection.newlySkipped };
    await writeLedger(ledgerPath, ledger);
  }

  if (selection.exhausted) {
    console.log(JSON.stringify({ ok: false, status: "queue_exhausted", message: "All upcoming ShowStart hot-city music shows with iTunes catalogs have been posted." }, null, 2));
    return;
  }

  const { show, itunes, cityIndex } = selection;
  const stagingDir = path.join(stagingRoot, String(show.activityId));
  await fs.mkdir(stagingDir, { recursive: true });

  const copy = generateShowStartVideoCopy({
    show,
    albums: itunes.albums,
    previewSong: itunes.previewSong,
  });

  if (dryRun) {
    console.log(
      JSON.stringify(
        {
          ok: true,
          dryRun: true,
          activityId: show.activityId,
          city: show.city,
          title: show.title,
          date: show.date,
          startTime: show.startTime,
          venueName: show.venueName,
          artists: itunes.artists.map(a => a.name),
          albumCount: itunes.albums.length,
          previewSong: itunes.previewSong,
          xhsTitle: copy.title,
          xhsTitleUnits: copy.titleUnits,
          xhsBody: copy.xhsBody,
          pinnedComment: copy.pinnedComment,
          weiboText: copy.weiboText,
        },
        null,
        2
      )
    );
    return;
  }

  const [downloaded, footprints] = await Promise.all([
    downloadShowMediaAssets({ stagingDir, show, itunes }),
    loadOrBuildFootprintsPool({
      stateRoot,
      excludeActivityId: show.activityId,
      excludeArtistNames: show.artists.map(a => a.name),
      count: 15,
    }),
  ]);

  if (downloaded.localAlbums.length < minAlbums) {
    throw new Error(`Downloaded only ${downloaded.localAlbums.length} album covers for ${show.title}`);
  }

  const showcasePayload = {
    currentShow: {
      name: show.title,
      city: show.city,
      venueName: show.venueName,
      venueAddress: show.venueAddress,
      dateISO: show.startTimeISO,
      startTimeISO: show.startTimeISO,
      coverImageURL: downloaded.localShowCoverURL,
      sourceURL: show.sourceURL,
      artists: downloaded.localArtists,
    },
    albums: downloaded.localAlbums,
    footprints,
    timing: {
      tossDuration: 5.6,
      tossPressAt: 2.1,
      tossHoldDuration: 0.55,
      currentShowDuration: 4.0,
      footprintsTopHold: 0.9,
      footprintsScrollDuration: 3.8,
      footprintsBottomHold: 1.2,
      footprintsScrollTargetY: 860,
    },
  };

  const recording = await recordShowcaseVideo({
    stagingDir,
    payload: showcasePayload,
    audioPath: downloaded.audioPath,
    rebuild,
    forceRecord,
    keepSimulatorBooted,
  });

  const bodyFilePath = path.join(stagingDir, "body.txt");
  const commentFilePath = path.join(stagingDir, "pinned-comment.txt");
  const weiboFilePath = path.join(stagingDir, "weibo.txt");
  const manifestPath = path.join(stagingDir, "manifest.json");

  await Promise.all([
    fs.writeFile(bodyFilePath, copy.xhsBody + "\n", "utf8"),
    fs.writeFile(commentFilePath, copy.pinnedComment + "\n", "utf8"),
    fs.writeFile(weiboFilePath, copy.weiboText + "\n", "utf8"),
  ]);

  const result = {
    ok: true,
    mode: "showstart_app_video",
    activityId: show.activityId,
    cityIndex,
    show,
    albumCount: downloaded.localAlbums.length,
    previewSong: itunes.previewSong,
    title: copy.title,
    titleUnits: copy.titleUnits,
    bodyFilePath,
    commentFilePath,
    weiboFilePath,
    videoPath: recording.videoPath,
    coverPath: recording.coverPath,
    coverFullPath: recording.coverFullPath,
    durationSec: recording.durationSec,
    smoothness: recording.smoothness,
    systemHealth: recording.systemHealth,
    qaFrames: recording.qaFrames,
    stagingDir,
  };
  await fs.writeFile(manifestPath, JSON.stringify(result, null, 2) + "\n", "utf8");
  console.log(JSON.stringify(result, null, 2));
}

const isMain = process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url);
if (isMain) {
  main().catch(err => {
    console.error(err?.stack || err?.message || String(err));
    process.exit(1);
  });
}

import { execFile, spawn } from "node:child_process";
import { existsSync } from "node:fs";
import fs from "node:fs/promises";
import os from "node:os";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { promisify } from "node:util";
import { waitForHealthyRecordingEnvironment } from "./system-health.mjs";

const execFileAsync = promisify(execFile);
const __dirname = path.dirname(fileURLToPath(import.meta.url));
const REPO_ROOT = path.resolve(__dirname, "../..");
const IOS_DIR = path.join(REPO_ROOT, "apps/ios");
const BUNDLE_ID = "com.doublewaterapps.beforeshow";
const DEDICATED_SIMULATOR_NAME = process.env.BEFORESHOW_SOCIAL_SIMULATOR || "BeforeShow Social Video";
const PREFERRED_DEVICE_TYPE = "com.apple.CoreSimulator.SimDeviceType.iPhone-18-Pro";
const DEV_TEAM = process.env.BEFORESHOW_DEV_TEAM || "29C8MS76CZ";

function sleep(ms) {
  return new Promise(resolve => setTimeout(resolve, ms));
}

/**
 * Uses a dedicated clean iPhone 18 Pro simulator (signed out of iCloud) so system iCloud
 * re-auth alerts never pollute video recordings and the user's dev simulator stays untouched.
 */
export async function findOrBootSimulator(preferredName = DEDICATED_SIMULATOR_NAME) {
  const { stdout } = await execFileAsync("xcrun", ["simctl", "list", "devices", "available", "--json"]);
  const parsed = JSON.parse(stdout);
  const runtimeEntries = Object.entries(parsed.devices || {});
  const allDevices = runtimeEntries.flatMap(([runtime, list]) => list.map(d => ({ ...d, runtime })));

  let target = allDevices.find(d => d.name === preferredName);

  if (!target) {
    // Pick the same iOS runtime as existing iPhone 18 Pro devices, or latest available iOS runtime.
    const refSim = allDevices.find(d => d.deviceTypeIdentifier === PREFERRED_DEVICE_TYPE);
    const runtime =
      refSim?.runtime ||
      runtimeEntries
        .map(([rt]) => rt)
        .filter(rt => rt.includes("SimRuntime.iOS"))
        .sort()
        .at(-1);
    if (!runtime) {
      throw new Error("No available iOS simulator runtime found.");
    }
    const { stdout: createdUdid } = await execFileAsync("xcrun", [
      "simctl",
      "create",
      preferredName,
      PREFERRED_DEVICE_TYPE,
      runtime,
    ]);
    target = { name: preferredName, udid: createdUdid.trim(), state: "Shutdown", runtime };
  }

  if (target.state !== "Booted") {
    await execFileAsync("xcrun", ["simctl", "boot", target.udid]);
    await execFileAsync("xcrun", ["simctl", "bootstatus", target.udid, "-b"]);
  }
  return target;
}

async function findLatestBuiltApp() {
  const derivedRoot = path.join(os.homedir(), "Library/Developer/Xcode/DerivedData");
  try {
    const entries = await fs.readdir(derivedRoot);
    const candidates = [];
    for (const entry of entries) {
      if (!entry.startsWith("BeforeShow-")) continue;
      const appPath = path.join(derivedRoot, entry, "Build/Products/Debug-iphonesimulator/BeforeShow.app");
      if (!existsSync(appPath)) continue;
      const stat = await fs.stat(path.join(appPath, "BeforeShow"));
      candidates.push({ appPath, mtimeMs: stat.mtimeMs });
    }
    candidates.sort((a, b) => b.mtimeMs - a.mtimeMs);
    return candidates[0]?.appPath || null;
  } catch {
    return null;
  }
}

export async function ensureSimulatorAppInstalled(udid, { rebuild = false } = {}) {
  let appPath = rebuild ? null : await findLatestBuiltApp();
  if (!appPath) {
    await execFileAsync(
      "xcodebuild",
      [
        "-project",
        "BeforeShow.xcodeproj",
        "-scheme",
        "BeforeShow",
        "-destination",
        `platform=iOS Simulator,id=${udid}`,
        "-allowProvisioningUpdates",
        `DEVELOPMENT_TEAM=${DEV_TEAM}`,
        "build",
      ],
      { cwd: IOS_DIR, maxBuffer: 16 * 1024 * 1024 }
    );
    appPath = await findLatestBuiltApp();
  }
  if (!appPath) {
    throw new Error("Could not locate built BeforeShow.app in DerivedData after xcodebuild.");
  }
  await execFileAsync("xcrun", ["simctl", "install", udid, appPath]);
  return appPath;
}

async function waitForFile(filePath, timeoutMs) {
  const deadline = Date.now() + timeoutMs;
  while (Date.now() < deadline) {
    if (existsSync(filePath)) return true;
    await sleep(100);
  }
  return false;
}

async function probeDurationSeconds(videoPath) {
  const { stdout } = await execFileAsync("ffprobe", [
    "-v",
    "error",
    "-show_entries",
    "format=duration",
    "-of",
    "default=noprint_wrappers=1:nokey=1",
    videoPath,
  ]);
  const seconds = Number(stdout.trim());
  return Number.isFinite(seconds) && seconds > 0 ? seconds : 15;
}

async function measureWindowSmoothness(videoPath, startSec, durationSec) {
  const [{ stderr: decimateOut }, { stderr: freezeOut }] = await Promise.all([
    execFileAsync("ffmpeg", [
      "-ss",
      String(startSec),
      "-t",
      String(durationSec),
      "-i",
      videoPath,
      "-vf",
      "mpdecimate=hi=64:lo=32:frac=0.01",
      "-vsync",
      "vfr",
      "-f",
      "null",
      "-",
    ]).catch(err => ({ stderr: err?.stderr || "" })),
    execFileAsync("ffmpeg", [
      "-ss",
      String(startSec),
      "-t",
      String(durationSec),
      "-i",
      videoPath,
      "-vf",
      "freezedetect=n=0.0005:d=0.04",
      "-f",
      "null",
      "-",
    ]).catch(err => ({ stderr: err?.stderr || "" })),
  ]);

  const frameMatches = [...decimateOut.matchAll(/frame=\s*(\d+)/g)];
  const uniqueFrames = frameMatches.length > 0 ? Number(frameMatches.at(-1)[1]) : 0;
  const effectiveFps = Number((uniqueFrames / Math.max(durationSec, 0.1)).toFixed(1));

  const freezeDurations = [...freezeOut.matchAll(/freeze_duration:\s*([0-9.]+)/g)].map(m => Number(m[1]));
  const maxStutterMs = freezeDurations.length > 0 ? Math.round(Math.max(...freezeDurations) * 1000) : 0;

  return {
    uniqueFrames,
    effectiveFps,
    stutterCount: freezeDurations.length,
    maxStutterMs,
  };
}

export async function measureVideoSmoothness(videoPath, timing = {}) {
  const pressAt = timing.tossPressAt ?? 2.1;
  const holdDur = timing.tossHoldDuration ?? 0.55;
  const tossDur = timing.tossDuration ?? 5.6;
  const currDur = timing.currentShowDuration ?? 4.0;
  const fpTopHold = timing.footprintsTopHold ?? 0.9;
  const fpScrollDur = timing.footprintsScrollDuration ?? 3.8;

  // Measure moving windows only (excluding the intentional finger-press hold in Scene 1).
  const [tossBefore, tossAfter, fpScroll] = await Promise.all([
    measureWindowSmoothness(videoPath, 0.25, Math.max(1.2, pressAt - 0.35)),
    measureWindowSmoothness(videoPath, pressAt + holdDur + 0.35, Math.max(1.4, tossDur - (pressAt + holdDur + 0.55))),
    measureWindowSmoothness(videoPath, tossDur + currDur + fpTopHold + 0.25, Math.max(2.0, fpScrollDur - 0.5)),
  ]);

  const scene1Fps = Number(((tossBefore.effectiveFps + tossAfter.effectiveFps) / 2).toFixed(1));
  const scene1MaxStutterMs = Math.max(tossBefore.maxStutterMs, tossAfter.maxStutterMs);
  const scene3Fps = fpScroll.effectiveFps;
  const scene3MaxStutterMs = fpScroll.maxStutterMs;

  const passed =
    scene1Fps >= 48 &&
    scene3Fps >= 48 &&
    scene1MaxStutterMs <= 120 &&
    scene3MaxStutterMs <= 120;

  return {
    passed,
    scene1Fps,
    scene1MaxStutterMs,
    scene3Fps,
    scene3MaxStutterMs,
    detail: { tossBefore, tossAfter, fpScroll },
  };
}

async function captureAndEncodeOnce({ sim, stagingDir, payload, audioPath }) {
  const readyFile = path.join(stagingDir, "ready.flag");
  const goFile = path.join(stagingDir, "go.flag");
  const doneFile = path.join(stagingDir, "done.flag");
  const payloadPath = path.join(stagingDir, "showcase-payload.json");
  const rawVideoPath = path.join(stagingDir, "raw-recording.mov");
  const finalVideoPath = path.join(stagingDir, "video.mp4");
  const cover3x4Path = path.join(stagingDir, "cover-3x4.png");
  const coverFullPath = path.join(stagingDir, "cover-full.png");

  for (const f of [readyFile, goFile, doneFile, rawVideoPath, finalVideoPath, cover3x4Path, coverFullPath]) {
    await fs.rm(f, { force: true });
  }

  const fullPayload = {
    ...payload,
    readyFile,
    goFile,
    doneFile,
  };
  await fs.writeFile(payloadPath, JSON.stringify(fullPayload, null, 2) + "\n", "utf8");

  let ready = false;
  for (let attempt = 1; attempt <= 2; attempt += 1) {
    await fs.rm(readyFile, { force: true });
    await execFileAsync("xcrun", ["simctl", "terminate", sim.udid, BUNDLE_ID]).catch(() => {});
    await sleep(350);

    await execFileAsync("xcrun", [
      "simctl",
      "launch",
      sim.udid,
      BUNDLE_ID,
      "-AppleLanguages",
      "(zh-Hans)",
      "-AppleLocale",
      "zh_CN",
      "--social-video-payload",
      payloadPath,
    ]);

    ready = await waitForFile(readyFile, 45_000);
    if (ready) break;
  }
  if (!ready) {
    throw new Error("Timed out waiting for BeforeShow social showcase ready.flag after 2 attempts");
  }

  // Let simulator launchd/Metal caches settle before starting capture to prevent opening-second frame drops.
  await sleep(1200);

  // Use hardware HEVC VideoToolbox capture on Apple Silicon to minimize CPU contention during 60fps rendering.
  const recorder = spawn(
    "xcrun",
    ["simctl", "io", sim.udid, "recordVideo", "--codec=hevc", "--force", rawVideoPath],
    { stdio: ["ignore", "pipe", "pipe"] }
  );
  let recorderErr = "";
  recorder.stderr.on("data", chunk => {
    recorderErr += chunk.toString();
  });

  const recorderExited = new Promise(resolve => {
    recorder.on("close", code => resolve(code));
  });

  await sleep(500);
  await fs.writeFile(goFile, "go\n", "utf8");

  const done = await waitForFile(doneFile, 40_000);
  await sleep(300);
  recorder.kill("SIGINT");
  await recorderExited;

  // Terminate showcase app immediately before ffmpeg encoding so encoding never competes with simulator rendering.
  await execFileAsync("xcrun", ["simctl", "terminate", sim.udid, BUNDLE_ID]).catch(() => {});

  if (!done) {
    throw new Error(`Timed out waiting for choreography done.flag. Recorder stderr: ${recorderErr}`);
  }
  if (!existsSync(rawVideoPath)) {
    throw new Error(`raw-recording.mov was not produced. Recorder stderr: ${recorderErr}`);
  }

  const rawDuration = await probeDurationSeconds(rawVideoPath);
  const trimStart = 0.35;
  const outputDuration = Math.max(8, Number((rawDuration - trimStart - 0.15).toFixed(2)));
  const fadeOutStart = Math.max(1, Number((outputDuration - 1.4).toFixed(2)));

  // Encode H.264/AAC MP4 compatible with Xiaohongshu & Weibo, muxing real artist 30s preview BGM.
  const ffmpegArgs = [
    "-y",
    "-ss",
    String(trimStart),
    "-t",
    String(outputDuration),
    "-i",
    rawVideoPath,
  ];

  if (audioPath && existsSync(audioPath)) {
    ffmpegArgs.push(
      "-i",
      audioPath,
      "-map",
      "0:v:0",
      "-map",
      "1:a:0",
      "-vf",
      "scale=1080:-2:flags=lanczos,fps=60",
      "-af",
      `afade=t=in:st=0:d=0.6,afade=t=out:st=${fadeOutStart}:d=1.4,volume=0.88`,
      "-c:v",
      "libx264",
      "-preset",
      "medium",
      "-crf",
      "19",
      "-pix_fmt",
      "yuv420p",
      "-c:a",
      "aac",
      "-b:a",
      "192k",
      "-movflags",
      "+faststart",
      "-shortest",
      finalVideoPath
    );
  } else {
    ffmpegArgs.push(
      "-vf",
      "scale=1080:-2:flags=lanczos,fps=60",
      "-c:v",
      "libx264",
      "-preset",
      "medium",
      "-crf",
      "19",
      "-pix_fmt",
      "yuv420p",
      "-an",
      "-movflags",
      "+faststart",
      finalVideoPath
    );
  }

  await execFileAsync("ffmpeg", ffmpegArgs, { maxBuffer: 16 * 1024 * 1024 });

  // Extract sharp 「冲天抛洒」 cover frame during the face-front press-hold moment.
  const pressAt = payload.timing?.tossPressAt ?? 2.1;
  const holdDur = payload.timing?.tossHoldDuration ?? 0.55;
  const coverTimestamp = Number((pressAt + Math.min(0.45, holdDur * 0.7)).toFixed(2));
  await execFileAsync("ffmpeg", [
    "-y",
    "-ss",
    String(coverTimestamp),
    "-i",
    finalVideoPath,
    "-frames:v",
    "1",
    coverFullPath,
  ]);

  // Crop clean 1080x1440 (3:4 portrait) cover below the Dynamic Island, framing album title + flying covers.
  await execFileAsync("ffmpeg", [
    "-y",
    "-i",
    coverFullPath,
    "-vf",
    "crop=iw:min(ih\\,iw*4/3):0:ih*0.062,scale=1080:1440:flags=lanczos",
    "-frames:v",
    "1",
    cover3x4Path,
  ]);

  // Extract 3 QA verification frames (冲天抛洒, 当前现场, 足迹·全部现场).
  const tossDur = payload.timing?.tossDuration ?? 5.6;
  const qaFrames = {
    scene1Toss: path.join(stagingDir, "qa-scene1-toss.png"),
    scene2Current: path.join(stagingDir, "qa-scene2-current.png"),
    scene3Footprints: path.join(stagingDir, "qa-scene3-footprints.png"),
  };
  await Promise.all([
    execFileAsync("ffmpeg", ["-y", "-ss", String(coverTimestamp), "-i", finalVideoPath, "-frames:v", "1", qaFrames.scene1Toss]),
    execFileAsync("ffmpeg", ["-y", "-ss", String(Number((tossDur + 1.8).toFixed(2))), "-i", finalVideoPath, "-frames:v", "1", qaFrames.scene2Current]),
    execFileAsync("ffmpeg", ["-y", "-ss", String(Number(Math.max(0.5, outputDuration - 0.8).toFixed(2))), "-i", finalVideoPath, "-frames:v", "1", qaFrames.scene3Footprints]),
  ]);

  await fs.rm(rawVideoPath, { force: true });

  const [finalDuration, smoothness] = await Promise.all([
    probeDurationSeconds(finalVideoPath),
    measureVideoSmoothness(finalVideoPath, payload.timing),
  ]);

  return {
    durationSec: Number(finalDuration.toFixed(2)),
    videoPath: finalVideoPath,
    coverPath: cover3x4Path,
    coverFullPath,
    qaFrames,
    smoothness,
  };
}

/**
 * Checks macOS system load/memory pressure first, launches BeforeShow in DEBUG social-showcase
 * mode on a dedicated clean iPhone 18 Pro Simulator, records the 3-scene 60fps video, verifies
 * real rendered FPS & max stutter, and shuts down the dedicated simulator afterward to free RAM.
 */
export async function recordShowcaseVideo({
  stagingDir,
  payload,
  audioPath,
  rebuild = false,
  forceRecord = false,
  keepSimulatorBooted = false,
}) {
  await fs.mkdir(stagingDir, { recursive: true });

  // 1. Pre-flight system health check BEFORE booting/recording so heavy host load doesn't cause frame drops.
  const preflight = await waitForHealthyRecordingEnvironment({
    maxWaitSec: 90,
    pollIntervalSec: 6,
    force: forceRecord,
    dedicatedSimulatorName: DEDICATED_SIMULATOR_NAME,
  });

  const sim = await findOrBootSimulator();
  await ensureSimulatorAppInstalled(sim.udid, { rebuild });

  // Clean status bar for polished video appearance.
  try {
    await execFileAsync("xcrun", [
      "simctl",
      "status_bar",
      sim.udid,
      "override",
      "--time",
      "9:41",
      "--batteryState",
      "charged",
      "--batteryLevel",
      "100",
      "--wifiBars",
      "3",
      "--cellularMode",
      "active",
      "--cellularBars",
      "4",
    ]);
  } catch {
    // Non-fatal if simulator runtime ignores status_bar override
  }

  try {
    let capture = null;
    for (let attempt = 1; attempt <= 2; attempt += 1) {
      if (attempt > 1) {
        await sleep(8000);
        await waitForHealthyRecordingEnvironment({
          maxWaitSec: 60,
          pollIntervalSec: 6,
          force: forceRecord,
          dedicatedSimulatorName: DEDICATED_SIMULATOR_NAME,
        });
      }
      capture = await captureAndEncodeOnce({ sim, stagingDir, payload, audioPath });
      if (capture.smoothness.passed) {
        break;
      }
    }

    if (!capture.smoothness.passed && !forceRecord) {
      const s = capture.smoothness;
      const err = new Error(
        `VIDEO_STUTTER_DETECTED: Effective FPS / stutter check failed after 2 attempts (scene1=${s.scene1Fps}fps max=${s.scene1MaxStutterMs}ms, scene3=${s.scene3Fps}fps max=${s.scene3MaxStutterMs}ms). Close extra simulators or heavy apps and retry.`
      );
      err.code = "VIDEO_STUTTER_DETECTED";
      err.smoothness = s;
      throw err;
    }

    return {
      simulator: sim.name,
      udid: sim.udid,
      systemHealth: preflight.snapshot,
      ...capture,
    };
  } finally {
    await execFileAsync("xcrun", ["simctl", "terminate", sim.udid, BUNDLE_ID]).catch(() => {});
    await execFileAsync("xcrun", ["simctl", "status_bar", sim.udid, "clear"]).catch(() => {});
    if (!keepSimulatorBooted) {
      // Shut down the dedicated recording simulator after capture to immediately reclaim ~2.5 GB RAM.
      await execFileAsync("xcrun", ["simctl", "shutdown", sim.udid]).catch(() => {});
    }
  }
}

#!/usr/bin/env node
// Shared file-dropbox bridge between sandboxed Gemini tasks and unsandboxed local `agy` + `ego lite`.
//
// Usage:
//   # 1) Start listener once in macOS Terminal (outside sandbox):
//   node scripts/agy-social-bridge.mjs watch
//
//   # 2) Enqueue a publish job from Gemini (or scheduled task) and optionally wait for result:
//   node scripts/agy-social-bridge.mjs enqueue [--persona ticket] [--show sh-2026-6635] [--wait] [--timeout-sec 240]
//
//   # 3) Inspect worker heartbeat & queue state:
//   node scripts/agy-social-bridge.mjs status

import { spawn } from "node:child_process";
import { existsSync } from "node:fs";
import fs from "node:fs/promises";
import os from "node:os";
import path from "node:path";
import { fileURLToPath } from "node:url";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
export const REPO_ROOT = path.resolve(__dirname, "..");

const SHARED_LOCAL_SHARE = "/Users/yangpan/.local/share";
const DEFAULT_STATE_ROOT = existsSync(SHARED_LOCAL_SHARE)
  ? path.join(SHARED_LOCAL_SHARE, "beforeshow-social")
  : path.join(os.homedir(), ".beforeshow-xhs");

export function resolveDirs(stateRoot = process.env.BEFORESHOW_XHS_HOME || DEFAULT_STATE_ROOT) {
  return {
    stateRoot,
    inboxDir: path.join(stateRoot, "inbox"),
    runningDir: path.join(stateRoot, "running"),
    outboxDir: path.join(stateRoot, "outbox"),
    heartbeatPath: path.join(stateRoot, "worker-heartbeat.json"),
  };
}

export async function ensureDirs(dirs) {
  await Promise.all([
    fs.mkdir(dirs.inboxDir, { recursive: true }),
    fs.mkdir(dirs.runningDir, { recursive: true }),
    fs.mkdir(dirs.outboxDir, { recursive: true }),
  ]);
}

export function buildDefaultPrompt({ showId = null, persona = null } = {}) {
  const selectorArgs = [
    showId ? `--show ${showId}` : null,
    persona ? `--persona ${persona}` : null,
  ]
    .filter(Boolean)
    .join(" ");
  const selectorCmd = selectorArgs
    ? `node apps/web/scripts/select-next-xhs-post.mjs ${selectorArgs}`
    : "npm --prefix apps/web run xhs:next";

  return [
    "请先阅读仓库内的 `.agents/skills/beforeshow-social-publisher/SKILL.md`、`.agents/skills/ego-browser/SKILL.md` 与 `docs/specs/approved-shows/social-auto-publish.md`，按规范完成一轮《开场前》过审演出自动发布：",
    `1. 运行 \`${selectorCmd}\` 获取本轮待发的 JSON（含 showId、persona、title、bodyFilePath、commentFilePath、weiboFilePath、imageFiles）。若返回 queue_exhausted 则直接说明并结束。`,
    "2. 运行 `/Users/yangpan/.local/bin/ego-browser skill` 加载运行时接口，确认 `ego lite.app` 已打开，在 `beforeshow-social` TaskSpace 内执行浏览器操作。",
    "3. 在小红书创作者服务平台图文发布页上传全部 `imageFiles`、填入 `title` 与 `bodyFilePath` 正文（零外链、零二维码）并发布；若发现未登录需要扫码，立即停止并在输出中包含 `LOGIN_REQUIRED:xiaohongshu`；发布成功后在新笔记下将 `commentFilePath` 发为首条评论。",
    "4. 在同一 `beforeshow-social` TaskSpace 打开微博网页版发布器，若未登录则停止并输出 `LOGIN_REQUIRED:weibo`；已登录则上传 `imageFiles`（最多 9 张）并填入 `weiboFilePath` 文案发送。",
    "5. 双端发送成功后，立即执行 `node apps/web/scripts/select-next-xhs-post.mjs --mark-posted --show <showId> --persona <persona> --note-id <小红书笔记ID或空>` 更新共享台账，并在最后一行输出精简 JSON 结果摘要。",
  ].join("\n");
}

function sleep(ms) {
  return new Promise(resolve => setTimeout(resolve, ms));
}

export async function readHeartbeat(dirs, maxAgeMs = 20000) {
  try {
    const raw = JSON.parse(await fs.readFile(dirs.heartbeatPath, "utf8"));
    const ageMs = Date.now() - Date.parse(raw.updatedAt || 0);
    return {
      online: Number.isFinite(ageMs) && ageMs >= 0 && ageMs <= maxAgeMs,
      ageMs,
      ...raw,
    };
  } catch {
    return { online: false, ageMs: null };
  }
}

export async function enqueueJob(
  { showId = null, persona = null, prompt = null, source = "cli" } = {},
  { stateRoot } = {}
) {
  const dirs = resolveDirs(stateRoot);
  await ensureDirs(dirs);

  const now = new Date();
  const stamp = now.toISOString().replace(/[-:.TZ]/g, "").slice(0, 14);
  const rand = Math.random().toString(36).slice(2, 7);
  const jobId = `job-${stamp}-${rand}`;
  const job = {
    jobId,
    createdAt: now.toISOString(),
    source,
    showId,
    persona,
    prompt: prompt || buildDefaultPrompt({ showId, persona }),
  };

  const tmpFile = path.join(dirs.inboxDir, `${jobId}.tmp`);
  const finalFile = path.join(dirs.inboxDir, `${jobId}.json`);
  await fs.writeFile(tmpFile, JSON.stringify(job, null, 2) + "\n", "utf8");
  await fs.rename(tmpFile, finalFile);

  const heartbeat = await readHeartbeat(dirs);
  return { job, inboxFile: finalFile, outboxFile: path.join(dirs.outboxDir, `${jobId}.json`), workerOnline: heartbeat.online };
}

export async function waitForJobResult(jobId, { stateRoot, timeoutMs = 240000, pollMs = 1500 } = {}) {
  const dirs = resolveDirs(stateRoot);
  const outboxFile = path.join(dirs.outboxDir, `${jobId}.json`);
  const deadline = Date.now() + timeoutMs;

  while (Date.now() <= deadline) {
    try {
      const content = await fs.readFile(outboxFile, "utf8");
      return JSON.parse(content);
    } catch {
      await sleep(pollMs);
    }
  }
  return {
    jobId,
    status: "timeout",
    error: `Timed out after ${Math.round(timeoutMs / 1000)}s waiting for local agy worker result at ${outboxFile}`,
  };
}

function defaultRunner(job, { agyBin, repoRoot }) {
  return new Promise(resolve => {
    const env = {
      ...process.env,
      PATH: `/Users/yangpan/.local/bin:/opt/homebrew/bin:/usr/local/bin:${process.env.PATH || "/usr/bin:/bin"}`,
    };
    const child = spawn(
      agyBin,
      ["-p", job.prompt, "--dangerously-skip-permissions"],
      { cwd: repoRoot, env, stdio: ["ignore", "pipe", "pipe"] }
    );

    let stdout = "";
    let stderr = "";
    child.stdout.on("data", chunk => {
      const text = chunk.toString();
      stdout += text;
      process.stdout.write(text);
    });
    child.stderr.on("data", chunk => {
      const text = chunk.toString();
      stderr += text;
      process.stderr.write(text);
    });
    child.on("error", err => {
      resolve({ exitCode: 127, stdout, stderr: `${stderr}\n${err.message}`.trim() });
    });
    child.on("close", code => {
      resolve({ exitCode: code ?? 1, stdout, stderr });
    });
  });
}

export async function processNextInboxJob({
  stateRoot,
  agyBin = process.env.AGY_BIN || "/Users/yangpan/.local/bin/agy",
  repoRoot = REPO_ROOT,
  runner = defaultRunner,
} = {}) {
  const dirs = resolveDirs(stateRoot);
  await ensureDirs(dirs);

  const entries = (await fs.readdir(dirs.inboxDir))
    .filter(name => name.endsWith(".json"))
    .sort();

  for (const name of entries) {
    const inboxFile = path.join(dirs.inboxDir, name);
    const runningFile = path.join(dirs.runningDir, name);
    try {
      await fs.rename(inboxFile, runningFile);
    } catch {
      continue;
    }

    const startedAt = new Date().toISOString();
    let job;
    try {
      job = JSON.parse(await fs.readFile(runningFile, "utf8"));
    } catch (err) {
      await fs.rm(runningFile, { force: true });
      return { processed: true, status: "invalid_json", error: err.message };
    }

    console.log(`\n[agy-bridge] ▶ Running ${job.jobId} (show=${job.showId || "auto"}, persona=${job.persona || "auto"})`);
    const execRes = await runner(job, { agyBin, repoRoot });
    const combined = `${execRes.stdout}\n${execRes.stderr}`;
    const loginRequired = combined.includes("LOGIN_REQUIRED:");
    const status = loginRequired
      ? "login_required"
      : execRes.exitCode === 0
        ? "succeeded"
        : "failed";

    const result = {
      jobId: job.jobId,
      status,
      startedAt,
      finishedAt: new Date().toISOString(),
      exitCode: execRes.exitCode,
      showId: job.showId,
      persona: job.persona,
      stdout: execRes.stdout.slice(-12000),
      stderr: execRes.stderr.slice(-4000),
    };

    const outTmp = path.join(dirs.outboxDir, `${job.jobId}.tmp`);
    const outFile = path.join(dirs.outboxDir, `${job.jobId}.json`);
    await fs.writeFile(outTmp, JSON.stringify(result, null, 2) + "\n", "utf8");
    await fs.rename(outTmp, outFile);
    await fs.rm(runningFile, { force: true });

    console.log(`[agy-bridge] ✔ Finished ${job.jobId} -> ${status}`);
    return { processed: true, ...result };
  }

  return { processed: false };
}

async function writeHeartbeat(dirs, meta) {
  const payload = {
    ...meta,
    updatedAt: new Date().toISOString(),
  };
  await fs.writeFile(dirs.heartbeatPath, JSON.stringify(payload, null, 2) + "\n", "utf8");
}

async function getStatus({ stateRoot } = {}) {
  const dirs = resolveDirs(stateRoot);
  await ensureDirs(dirs);
  const [heartbeat, inbox, running, outbox] = await Promise.all([
    readHeartbeat(dirs),
    fs.readdir(dirs.inboxDir),
    fs.readdir(dirs.runningDir),
    fs.readdir(dirs.outboxDir),
  ]);
  const outboxJson = outbox.filter(f => f.endsWith(".json")).sort().slice(-5);
  const recentResults = [];
  for (const name of outboxJson) {
    try {
      const parsed = JSON.parse(await fs.readFile(path.join(dirs.outboxDir, name), "utf8"));
      recentResults.push({
        jobId: parsed.jobId,
        status: parsed.status,
        finishedAt: parsed.finishedAt,
        showId: parsed.showId,
        persona: parsed.persona,
      });
    } catch {
      // ignore partial reads
    }
  }
  return {
    stateRoot: dirs.stateRoot,
    workerOnline: heartbeat.online,
    workerHeartbeat: heartbeat,
    inboxCount: inbox.filter(f => f.endsWith(".json")).length,
    runningCount: running.filter(f => f.endsWith(".json")).length,
    recentResults,
  };
}

const isMain = process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url);
if (isMain) {
  const [subcmd = "status", ...rest] = process.argv.slice(2);
  const getOpt = flag => {
    const idx = rest.indexOf(flag);
    return idx !== -1 && rest[idx + 1] ? rest[idx + 1] : null;
  };

  if (subcmd === "watch" || subcmd === "worker") {
    const dirs = resolveDirs();
    await ensureDirs(dirs);
    const agyBin = getOpt("--agy-bin") || process.env.AGY_BIN || "/Users/yangpan/.local/bin/agy";
    const once = rest.includes("--once");
    const meta = {
      pid: process.pid,
      startedAt: new Date().toISOString(),
      repoRoot: REPO_ROOT,
      agyBin,
    };
    await writeHeartbeat(dirs, meta);
    console.log(`[agy-bridge] Watching ${dirs.inboxDir}`);
    console.log(`[agy-bridge] Repo: ${REPO_ROOT} | agy: ${agyBin}`);

    if (once) {
      const res = await processNextInboxJob({ agyBin });
      console.log(JSON.stringify(res, null, 2));
      process.exit(0);
    }

    let lastHeartbeat = Date.now();
    while (true) {
      if (Date.now() - lastHeartbeat >= 5000) {
        await writeHeartbeat(dirs, meta);
        lastHeartbeat = Date.now();
      }
      await processNextInboxJob({ agyBin });
      await sleep(2000);
    }
  } else if (subcmd === "enqueue" || subcmd === "submit") {
    const showId = getOpt("--show");
    const persona = getOpt("--persona");
    const prompt = getOpt("--prompt");
    const source = getOpt("--source") || "gemini";
    const wait = rest.includes("--wait");
    const timeoutSec = Number(getOpt("--timeout-sec") || "240");

    const queued = await enqueueJob({ showId, persona, prompt, source });
    if (!wait) {
      console.log(JSON.stringify({ ok: true, queued: queued.job, inboxFile: queued.inboxFile, outboxFile: queued.outboxFile, workerOnline: queued.workerOnline }, null, 2));
      process.exit(0);
    }

    if (!queued.workerOnline) {
      console.log(
        JSON.stringify(
          {
            ok: false,
            reason: "worker_offline",
            message: "Job queued in inbox, but local agy bridge worker is not running. Start `npm run social:worker` in macOS Terminal.",
            jobId: queued.job.jobId,
            inboxFile: queued.inboxFile,
            outboxFile: queued.outboxFile,
          },
          null,
          2
        )
      );
      process.exit(0);
    }

    const result = await waitForJobResult(queued.job.jobId, { timeoutMs: timeoutSec * 1000 });
    console.log(JSON.stringify({ ok: result.status === "succeeded", result }, null, 2));
    process.exit(result.status === "succeeded" ? 0 : 1);
  } else {
    const status = await getStatus();
    console.log(JSON.stringify(status, null, 2));
  }
}

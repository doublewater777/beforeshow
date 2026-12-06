import assert from "node:assert/strict";
import fs from "node:fs/promises";
import os from "node:os";
import path from "node:path";
import test from "node:test";
import {
  buildDefaultPrompt,
  enqueueJob,
  processNextInboxJob,
  waitForJobResult,
} from "../../../scripts/agy-social-bridge.mjs";

test("agy-social-bridge enqueues ShowStart video job, runs mock agy worker, and writes outbox result", async () => {
  const stateRoot = await fs.mkdtemp(path.join(os.tmpdir(), "beforeshow-bridge-test-"));
  try {
    const queued = await enqueueJob(
      { city: "上海", activityId: "315522", source: "unit-test" },
      { stateRoot }
    );
    assert.match(queued.job.jobId, /^job-/);
    assert.match(queued.job.prompt, /--city 上海 --activity-id 315522/);
    assert.match(queued.job.prompt, /冲天抛洒/);

    const processed = await processNextInboxJob({
      stateRoot,
      runner: async job => ({
        exitCode: 0,
        stdout: JSON.stringify({ ok: true, city: job.city, activityId: job.activityId }),
        stderr: "",
      }),
    });
    assert.equal(processed.processed, true);
    assert.equal(processed.status, "succeeded");

    const result = await waitForJobResult(queued.job.jobId, { stateRoot, timeoutMs: 2000, pollMs: 50 });
    assert.equal(result.status, "succeeded");
    assert.equal(result.city, "上海");
    assert.equal(result.activityId, "315522");
  } finally {
    await fs.rm(stateRoot, { recursive: true, force: true });
  }
});

test("agy-social-bridge flags LOGIN_REQUIRED output from local worker", async () => {
  const stateRoot = await fs.mkdtemp(path.join(os.tmpdir(), "beforeshow-bridge-login-"));
  try {
    const prompt = buildDefaultPrompt({ city: "成都" });
    assert.match(prompt, /--city 成都/);

    const queued = await enqueueJob({ city: "成都" }, { stateRoot });
    const processed = await processNextInboxJob({
      stateRoot,
      runner: async () => ({
        exitCode: 0,
        stdout: "Snapshot shows QR code modal -> LOGIN_REQUIRED:xiaohongshu",
        stderr: "",
      }),
    });
    assert.equal(processed.status, "login_required");

    const result = await waitForJobResult(queued.job.jobId, { stateRoot, timeoutMs: 2000, pollMs: 50 });
    assert.equal(result.status, "login_required");
  } finally {
    await fs.rm(stateRoot, { recursive: true, force: true });
  }
});

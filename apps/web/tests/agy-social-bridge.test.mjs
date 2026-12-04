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

test("agy-social-bridge enqueues, runs mock agy worker, and writes outbox result", async () => {
  const stateRoot = await fs.mkdtemp(path.join(os.tmpdir(), "beforeshow-bridge-test-"));
  try {
    const queued = await enqueueJob(
      { showId: "sh-2026-6635", persona: "lineup", source: "unit-test" },
      { stateRoot }
    );
    assert.match(queued.job.jobId, /^job-/);
    assert.match(queued.job.prompt, /--show sh-2026-6635 --persona lineup/);

    const processed = await processNextInboxJob({
      stateRoot,
      runner: async job => ({
        exitCode: 0,
        stdout: JSON.stringify({ ok: true, showId: job.showId, persona: job.persona }),
        stderr: "",
      }),
    });
    assert.equal(processed.processed, true);
    assert.equal(processed.status, "succeeded");

    const result = await waitForJobResult(queued.job.jobId, { stateRoot, timeoutMs: 2000, pollMs: 50 });
    assert.equal(result.status, "succeeded");
    assert.equal(result.showId, "sh-2026-6635");
    assert.equal(result.persona, "lineup");
  } finally {
    await fs.rm(stateRoot, { recursive: true, force: true });
  }
});

test("agy-social-bridge flags LOGIN_REQUIRED output from local worker", async () => {
  const stateRoot = await fs.mkdtemp(path.join(os.tmpdir(), "beforeshow-bridge-login-"));
  try {
    const prompt = buildDefaultPrompt({ persona: "ticket" });
    assert.match(prompt, /--persona ticket/);

    const queued = await enqueueJob({ persona: "ticket" }, { stateRoot });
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

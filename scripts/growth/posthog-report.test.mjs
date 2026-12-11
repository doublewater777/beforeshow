import assert from "node:assert/strict";
import fs from "node:fs/promises";
import os from "node:os";
import path from "node:path";
import test from "node:test";
import {
  CLEAN_ORGANIC_FILTER,
  buildGrowthQueries,
  parseEnvContent,
  resolvePostHogConfig,
} from "./posthog-report.mjs";

test("parseEnvContent parses quoted and unquoted KEY=VALUE lines and skips comments", () => {
  const parsed = parseEnvContent(`
    # comment
    POSTHOG_HOST=https://us.posthog.com
    POSTHOG_PROJECT_ID="461647"
    POSTHOG_PERSONAL_API_KEY='phx_demo_token'
  `);
  assert.equal(parsed.POSTHOG_HOST, "https://us.posthog.com");
  assert.equal(parsed.POSTHOG_PROJECT_ID, "461647");
  assert.equal(parsed.POSTHOG_PERSONAL_API_KEY, "phx_demo_token");
});

test("resolvePostHogConfig prefers env var, then env file, then keychain reader", async () => {
  const tmpDir = await fs.mkdtemp(path.join(os.tmpdir(), "bs-ph-cfg-"));
  const envFile = path.join(tmpDir, "posthog.env");
  try {
    await fs.writeFile(envFile, "POSTHOG_PERSONAL_API_KEY=phx_from_file\nPOSTHOG_PROJECT_ID=999\n", "utf8");

    const fromEnv = resolvePostHogConfig({
      env: { POSTHOG_PERSONAL_API_KEY: "phx_from_env" },
      envFile,
      readKeychain: () => "phx_from_keychain",
    });
    assert.equal(fromEnv.apiKey, "phx_from_env");
    assert.equal(fromEnv.projectId, "999");

    const fromFile = resolvePostHogConfig({
      env: {},
      envFile,
      readKeychain: () => "phx_from_keychain",
    });
    assert.equal(fromFile.apiKey, "phx_from_file");

    const fromKeychain = resolvePostHogConfig({
      env: {},
      envFile: path.join(tmpDir, "missing.env"),
      readKeychain: () => "phx_from_keychain",
    });
    assert.equal(fromKeychain.apiKey, "phx_from_keychain");
  } finally {
    await fs.rm(tmpDir, { recursive: true, force: true });
  }
});

test("buildGrowthQueries applies clean organic filter to every HogQL query", () => {
  const queries = buildGrowthQueries(14);
  for (const [name, sql] of Object.entries(queries)) {
    assert.ok(sql.includes(CLEAN_ORGANIC_FILTER), `Query ${name} missing CLEAN_ORGANIC_FILTER`);
  }
  assert.match(queries.period_comparison, /INTERVAL 14 DAY/);
  assert.match(queries.period_comparison, /INTERVAL 28 DAY/);
  assert.match(queries.year_poster_sharing, /year_poster_shared/);
});

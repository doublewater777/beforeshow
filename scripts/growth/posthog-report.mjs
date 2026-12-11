#!/usr/bin/env node
// Pulls comprehensive organic product analytics, funnel, monetization, experiment,
// and error/friction metrics from PostHog API (project 461647) using a locally stored
// Personal API Key (env var, ~/.config/beforeshow/posthog.env, or macOS Keychain).
//
// Usage:
//   node scripts/growth/posthog-report.mjs [--days 7] [--format json|markdown]

import { execFileSync } from "node:child_process";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { fileURLToPath } from "node:url";

export const DEFAULT_HOST = "https://us.posthog.com";
export const DEFAULT_PROJECT_ID = "461647";
export const DEFAULT_ENV_FILE = path.join(os.homedir(), ".config", "beforeshow", "posthog.env");
export const KEYCHAIN_SERVICE = "beforeshow-posthog-api-key";
export const KEYCHAIN_ACCOUNT = "posthog";

export const CLEAN_ORGANIC_FILTER =
  "properties.$app_namespace = 'com.doublewaterapps.beforeshow'" +
  " AND properties.$is_emulator = false" +
  " AND properties.$is_sideloaded = false" +
  " AND coalesce(properties.$is_testflight, false) = false" +
  " AND coalesce(properties.$geoip_city_name, '') NOT IN ('Cupertino', 'Maiden', 'Sunnyvale', 'Santa Clara')";

export function parseEnvContent(content) {
  const map = {};
  for (const rawLine of String(content || "").split(/\r?\n/)) {
    const line = rawLine.trim();
    if (!line || line.startsWith("#")) continue;
    const eq = line.indexOf("=");
    if (eq <= 0) continue;
    const key = line.slice(0, eq).trim();
    let val = line.slice(eq + 1).trim();
    if ((val.startsWith('"') && val.endsWith('"')) || (val.startsWith("'") && val.endsWith("'"))) {
      val = val.slice(1, -1);
    }
    map[key] = val;
  }
  return map;
}

export function resolvePostHogConfig({ env = process.env, envFile = DEFAULT_ENV_FILE, readKeychain = readKeyFromKeychain } = {}) {
  let fileVars = {};
  try {
    if (fs.existsSync(envFile)) {
      fileVars = parseEnvContent(fs.readFileSync(envFile, "utf8"));
    }
  } catch {
    // ignore unreadable file
  }

  const host = (env.POSTHOG_HOST || fileVars.POSTHOG_HOST || DEFAULT_HOST).replace(/\/$/, "");
  const projectId = String(env.POSTHOG_PROJECT_ID || fileVars.POSTHOG_PROJECT_ID || DEFAULT_PROJECT_ID);
  const apiKey =
    env.POSTHOG_PERSONAL_API_KEY ||
    fileVars.POSTHOG_PERSONAL_API_KEY ||
    readKeychain() ||
    null;

  return { host, projectId, apiKey };
}

function readKeyFromKeychain() {
  if (process.platform !== "darwin") return null;
  try {
    const out = execFileSync(
      "security",
      ["find-generic-password", "-s", KEYCHAIN_SERVICE, "-a", KEYCHAIN_ACCOUNT, "-w"],
      { encoding: "utf8", stdio: ["ignore", "pipe", "ignore"] }
    ).trim();
    return out || null;
  } catch {
    return null;
  }
}

export function buildGrowthQueries(days = 7) {
  const safeDays = Math.max(1, Math.min(180, Number.parseInt(String(days), 10) || 7));
  const doubleDays = safeDays * 2;
  const f = CLEAN_ORGANIC_FILTER;

  return {
    period_comparison: `
      SELECT
        if(timestamp >= now() - INTERVAL ${safeDays} DAY, 'current', 'previous') AS period,
        count(DISTINCT person_id) AS active_users,
        countIf(event = 'Application Installed') AS installs,
        count(DISTINCT if(event = 'show_added', person_id, null)) AS show_adders,
        countIf(event = 'show_added') AS shows_added,
        count(DISTINCT if(properties.core_action = true, coalesce(properties.show_id, properties.current_show_id), null)) AS accompanied_shows,
        countIf(event = 'pro_paywall_viewed') AS paywall_views,
        countIf(event = 'pro_purchase_completed') AS pro_purchases,
        sumIf(toFloat64OrZero(toString(properties.$amount)), event = '$revenue') AS revenue_sum
      FROM events
      WHERE ${f} AND timestamp >= now() - INTERVAL ${doubleDays} DAY
      GROUP BY period
      ORDER BY period
    `,
    show_added_methods: `
      SELECT
        toString(properties.method) AS method,
        count() AS cnt,
        count(DISTINCT person_id) AS users
      FROM events
      WHERE ${f} AND event = 'show_added' AND timestamp >= now() - INTERVAL ${safeDays} DAY
      GROUP BY method
      ORDER BY cnt DESC
    `,
    core_actions: `
      SELECT
        event,
        toString(properties.source) AS source,
        count() AS cnt,
        count(DISTINCT person_id) AS users
      FROM events
      WHERE ${f} AND properties.core_action = true AND timestamp >= now() - INTERVAL ${safeDays} DAY
      GROUP BY event, source
      ORDER BY users DESC, cnt DESC
    `,
    add_show_friction: `
      SELECT
        event,
        toString(properties.method) AS method,
        coalesce(toString(properties.reason), toString(properties.blocker), '') AS detail,
        count() AS cnt,
        count(DISTINCT person_id) AS users
      FROM events
      WHERE ${f} AND event IN ('add_show_failed', 'add_show_abandoned')
        AND timestamp >= now() - INTERVAL ${safeDays} DAY
      GROUP BY event, method, detail
      ORDER BY cnt DESC
      LIMIT 20
    `,
    paywall_and_winback: `
      SELECT
        coalesce(toString(properties['$feature/winback-save-copy-variant']), 'unassigned') AS winback_variant,
        countIf(event = 'pro_paywall_viewed') AS paywall_views,
        countIf(event = 'purchase_tapped') AS purchase_taps,
        countIf(event = 'purchase_cancelled') AS purchase_cancels,
        countIf(event = 'pro_purchase_completed') AS purchases
      FROM events
      WHERE ${f}
        AND event IN ('pro_paywall_viewed', 'purchase_tapped', 'purchase_cancelled', 'pro_purchase_completed')
        AND timestamp >= now() - INTERVAL 30 DAY
      GROUP BY winback_variant
      ORDER BY paywall_views DESC
    `,
    version_health: `
      SELECT
        toString(properties.$app_version) AS version,
        count(DISTINCT person_id) AS users,
        countIf(event = 'show_added') AS shows_added,
        countIf(event = '$exception') AS exceptions,
        countIf(event = '$rageclick') AS rageclicks
      FROM events
      WHERE ${f} AND timestamp >= now() - INTERVAL ${safeDays} DAY
      GROUP BY version
      ORDER BY users DESC
      LIMIT 10
    `,
    year_poster_sharing: `
      SELECT
        toString(properties.year) AS year,
        toString(properties.style) AS style,
        toString(properties.action) AS action,
        count() AS cnt,
        count(DISTINCT person_id) AS users
      FROM events
      WHERE ${f} AND event = 'year_poster_shared' AND timestamp >= now() - INTERVAL 30 DAY
      GROUP BY year, style, action
      ORDER BY cnt DESC
    `,
  };
}

async function runHogQL({ host, projectId, apiKey }, query) {
  const res = await fetch(`${host}/api/projects/${projectId}/query/`, {
    method: "POST",
    headers: {
      Authorization: `Bearer ${apiKey}`,
      "Content-Type": "application/json",
    },
    body: JSON.stringify({ query: { kind: "HogQLQuery", query } }),
  });
  const data = await res.json().catch(() => ({}));
  if (!res.ok) {
    return { error: { status: res.status, detail: data?.detail || data } };
  }
  return { columns: data.columns || [], results: data.results || [] };
}

async function fetchJson({ host, projectId, apiKey }, subpath) {
  const res = await fetch(`${host}/api/projects/${projectId}/${subpath}`, {
    headers: { Authorization: `Bearer ${apiKey}` },
  });
  const data = await res.json().catch(() => ({}));
  if (!res.ok) return { error: { status: res.status, detail: data?.detail || data } };
  return data;
}

export async function pullPostHogGrowthReport({ days = 7, config = resolvePostHogConfig() } = {}) {
  if (!config.apiKey) {
    throw new Error(
      `Missing PostHog Personal API Key. Store it via:\n` +
        `  security add-generic-password -U -s ${KEYCHAIN_SERVICE} -a ${KEYCHAIN_ACCOUNT} -w '<phx_...>'`
    );
  }

  const queries = buildGrowthQueries(days);
  const queryEntries = Object.entries(queries);
  const settled = await Promise.all(
    queryEntries.map(async ([name, sql]) => [name, await runHogQL(config, sql)])
  );

  const [flagsData, errorsData] = await Promise.all([
    fetchJson(config, "feature_flags/?limit=20"),
    fetchJson(config, "error_tracking/issues/?limit=10"),
  ]);

  const metrics = Object.fromEntries(settled);
  const flags = Array.isArray(flagsData?.results)
    ? flagsData.results.map(f => ({ id: f.id, key: f.key, active: f.active }))
    : flagsData;

  return {
    generatedAt: new Date().toISOString(),
    projectId: config.projectId,
    windowDays: days,
    metrics,
    featureFlags: flags,
    errorTracking: errorsData,
  };
}

async function main() {
  const args = process.argv.slice(2);
  const daysIdx = args.indexOf("--days");
  const days = daysIdx !== -1 && args[daysIdx + 1] ? Number.parseInt(args[daysIdx + 1], 10) : 7;

  const report = await pullPostHogGrowthReport({ days });
  console.log(JSON.stringify(report, null, 2));
}

if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  main().catch(err => {
    console.error(err.message || err);
    process.exit(1);
  });
}

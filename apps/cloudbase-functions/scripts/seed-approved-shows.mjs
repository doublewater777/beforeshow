import { execFileSync } from "node:child_process";
import fs from "node:fs/promises";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { GOV_APPROVED_SHOWS } from "../../web/scripts/data/gov-approved-shows.mjs";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const PKG_DIR = path.resolve(__dirname, "..");
const BATCH_SIZE = 20;

const envId = (process.env.TCB_ENV_ID || "beforeshow-d2g0gv0zz4cc249dc").trim();

console.log(`Seeding ${GOV_APPROVED_SHOWS.length} pure *.gov.cn shows to CloudBase env ${envId} in batches of ${BATCH_SIZE}...`);

let totalSaved = 0;
for (let i = 0; i < GOV_APPROVED_SHOWS.length; i += BATCH_SIZE) {
  const chunk = GOV_APPROVED_SHOWS.slice(i, i + BATCH_SIZE);
  const payload = JSON.stringify({ directShows: chunk });
  const out = execFileSync(
    "tcb",
    ["fn", "invoke", "syncApprovedShows", "-e", envId, "--params", payload],
    {
      cwd: PKG_DIR,
      encoding: "utf8",
      env: { ...process.env, PATH: `/opt/homebrew/bin:/usr/local/bin:${process.env.PATH || ""}` },
      stdio: ["ignore", "pipe", "pipe"],
    }
  );
  totalSaved += chunk.length;
  console.log(`Batch ${Math.floor(i / BATCH_SIZE) + 1}: seeded ${totalSaved}/${GOV_APPROVED_SHOWS.length}`);
  if (process.env.VERBOSE) console.log(out);
}

console.log(`Completed seeding ${totalSaved} pure *.gov.cn shows.`);

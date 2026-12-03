#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PKG_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$PKG_DIR"

if [ -f .env ]; then
  set -a
  # shellcheck disable=SC1091
  source .env
  set +a
fi

if ! command -v tcb >/dev/null 2>&1; then
  echo "Error: tcb CLI not found. Install via 'npm install -g @cloudbase/cli' and run 'tcb login' first." >&2
  exit 1
fi

if [ -z "${TCB_ENV_ID:-}" ]; then
  echo "Error: TCB_ENV_ID is not set. Add TCB_ENV_ID to apps/cloudbase-functions/.env or export it." >&2
  exit 1
fi

echo "1/4 Bundling syncApprovedShows (Event + Timer) and getApprovedShow (HTTP)..."
npm run prepare:deploy:syncApprovedShows
npm run prepare:deploy:getApprovedShow

echo "2/4 Deploying functions and timer trigger (twiceDailyGovSync: 10:00 & 20:00)..."
tcb fn deploy syncApprovedShows --force --yes
tcb fn deploy getApprovedShow --force --yes

echo "3/4 Ensuring HTTP access route /getApprovedShow is bound..."
tcb service create -p getApprovedShow -f getApprovedShow -e "$TCB_ENV_ID" || true

echo "4/4 Seeding 138 pure *.gov.cn approved shows into CloudBase approvedShows collection..."
node scripts/seed-approved-shows.mjs

echo "Done! CloudBase approved shows pipeline & daily timer are live."

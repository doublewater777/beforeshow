#!/usr/bin/env bash
set -euo pipefail

export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
for d in /Users/yangpan/.nvm/versions/node/*/bin; do [ -d "$d" ] && PATH="$d:$PATH"; done
export PATH

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PKG_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$PKG_DIR"

if [ -f .env ]; then
  set -a
  # shellcheck disable=SC1091
  source .env
  set +a
fi

export TCB_ENV_ID="${TCB_ENV_ID:-beforeshow-d2g0gv0zz4cc249dc}"
export TCB_REGION="${TCB_REGION:-ap-shanghai}"
export APPROVAL_MODEL="${APPROVAL_MODEL:-qwen3.7-flash}"
export APPROVAL_SYNC_TOKEN="${APPROVAL_SYNC_TOKEN:-}"

if ! command -v tcb >/dev/null 2>&1; then
  echo "Error: tcb CLI not found." >&2
  exit 1
fi

# Inherit DASHSCOPE_API_KEY / DASHSCOPE_BASE_URL from existing recognizeTimetable in memory if unset locally
if [ -z "${DASHSCOPE_API_KEY:-}" ]; then
  DETAIL_JSON="$(tcb fn detail recognizeTimetable -e "$TCB_ENV_ID" --json 2>/dev/null || true)"
  if [ -n "$DETAIL_JSON" ]; then
    eval "$(DETAIL_JSON="$DETAIL_JSON" python3 - <<'PY'
import json, os, shlex
raw = os.environ.get("DETAIL_JSON", "")
try:
    idx = raw.find("{")
    data = json.loads(raw[idx:]) if idx >= 0 else {}
except Exception:
    data = {}

def find_vars(obj):
    if isinstance(obj, dict):
        if "Variables" in obj and isinstance(obj["Variables"], list):
            return {x.get("Key"): x.get("Value") for x in obj["Variables"] if isinstance(x, dict)}
        for v in obj.values():
            res = find_vars(v)
            if res:
                return res
    elif isinstance(obj, list):
        for v in obj:
            res = find_vars(v)
            if res:
                return res
    return {}

env_map = find_vars(data)
for k in ("DASHSCOPE_API_KEY", "DASHSCOPE_BASE_URL"):
    val = env_map.get(k, "")
    if val:
        print(f"export {k}={shlex.quote(val)}")
PY
)"
  fi
fi

export DASHSCOPE_API_KEY="${DASHSCOPE_API_KEY:-}"
export DASHSCOPE_BASE_URL="${DASHSCOPE_BASE_URL:-}"

echo "1/4 Bundling syncApprovedShows (Event + Timer) and getApprovedShow (HTTP)..."
npm run prepare:deploy:syncApprovedShows
npm run prepare:deploy:getApprovedShow

echo "2/4 Deploying functions and timer trigger (twiceDailyGovSync: 10:00 & 20:00) to $TCB_ENV_ID..."
tcb fn deploy syncApprovedShows -e "$TCB_ENV_ID" --force --yes
tcb fn deploy getApprovedShow -e "$TCB_ENV_ID" --force --yes

echo "3/4 Binding HTTP access route /getApprovedShow on $TCB_ENV_ID..."
tcb service create -p getApprovedShow -f getApprovedShow -e "$TCB_ENV_ID" || true

echo "4/4 Seeding 138 pure *.gov.cn approved shows into CloudBase approvedShows collection..."
node scripts/seed-approved-shows.mjs

echo "Done! CloudBase approved shows pipeline & daily timer are live on $TCB_ENV_ID."

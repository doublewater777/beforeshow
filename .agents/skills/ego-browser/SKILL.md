---
name: ego-browser
description: Drive the local macOS ego lite browser via ego-browser CLI and TaskSpace JavaScript API using the existing logged-in browser state. Use whenever opening websites, publishing Xiaohongshu or Weibo posts, uploading images, filling rich-text editors, or inspecting pages without disturbing the user's active browser tabs.
---

# ego-browser Local Automation Skill

Drive the local `ego lite` browser (`/Applications/ego lite.app`) via `/Users/yangpan/.local/bin/ego-browser`. Every automation session runs inside an isolated `TaskSpace`, reusing the user's logged-in cookies (Xiaohongshu Creator Center, Weibo, Cloud consoles) without stealing focus from active tabs.

## 1. Load Runtime API Guide First

Before writing any `ego-browser nodejs` script in a new session, inspect the active runtime API:

```bash
/Users/yangpan/.local/bin/ego-browser skill
```

If `ego lite.app` is not running yet, launch it once:

```bash
open -a "/Applications/ego lite.app"
```

## 2. Core Execution Pattern

Pass ES module JavaScript via stdin to `ego-browser nodejs`:

```bash
/Users/yangpan/.local/bin/ego-browser nodejs <<'EOF'
const space = await useOrCreateTaskSpace('beforeshow-social');
const tab = await space.newTab('about:blank');
await tab.waitForLoad();
const snap = await tab.snapshot();
console.log(snap.text);
EOF
```

## 3. Essential TaskSpace & Tab Primitives

- `await useOrCreateTaskSpace(name)` — Creates or reuses an isolated named workspace (`'beforeshow-social'`).
- `await space.listTabs()` / `await space.newTab(url)` — Lists existing tabs or opens a new tab in the TaskSpace.
- `await tab.goto(url)` / `await tab.waitForLoad()` — Navigates and waits for document load.
- `await tab.snapshot()` — Returns accessibility tree text with `[ref=s1e...]` element refs for reliable clicking and typing.
- `await tab.click(ref)` / `await tab.fill(ref, text)` — Interacts with elements via snapshot ref.
- `await tab.uploadFile(selectorOrRef, filePaths)` — Uploads local PNG poster files (`string` or `string[]`) to `<input type="file">`.
- `await tab.evaluate(fn, ...args)` — Runs DOM expressions inside page context when rich-text editors (`contenteditable` / TipTap / ProseMirror) need `ClipboardEvent` or `InputEvent` insertion.
- `await sleep(ms)` — Pauses between UI transitions so animations and upload progress settle cleanly.

## 4. Guardrails

- Never clear cookies or log out of existing sessions.
- If a snapshot shows a login QR modal (`扫码登录` / `登录小红书` / `登录微博`), pause and ask the user to scan once in the `ego lite` window; subsequent runs reuse that login automatically.
- Keep human-paced waits (`1500ms` to `3000ms`) after image uploads and before clicking publish buttons.

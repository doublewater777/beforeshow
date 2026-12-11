---
name: beforeshow-xhs-publisher
description: Autonomously select upcoming ShowStart (秀动) live music shows from popular Chinese cities without duplicates, render 6-page 3:4 dark-editorial LIVEHOUSE 行前手册 multi-image Slides (default preferred mode; zero simulator overhead) or optional 15s 60fps BeforeShow iOS in-app videos, and publish to Xiaohongshu (图文笔记 + pinned first comment) and Weibo (多图博文) via agy-social-bridge and local agy + ego lite.
---

# beforeshow-xhs-publisher

Autonomously turns trending upcoming ShowStart (`秀动`) live-music shows across 10 popular Chinese cities into **6-page 3:4 (`1080×1440`) dark-editorial `LIVEHOUSE 行前手册` multi-image Slides** (default preferred mode; zero simulator CPU overhead) — or optionally 15-second native BeforeShow (`《开场前》`) iOS app videos (`--mode video`) — publishing to both Xiaohongshu (图文笔记 + pinned first comment) and Weibo (多图博文) via `scripts/agy-social-bridge.mjs` and `ego-browser` (`ego lite`).

## 1. Core Content & Selection Rules

1. **ShowStart Hot-City Queue & Data-Driven Selection (Dec 2026 Rules)**:
   - Rotates through 10 hot domestic cities (`上海、北京、广州、深圳、成都、杭州、南京、武汉、重庆、西安`) and ranks upcoming live-music shows with `rankCandidatesForGrowth`:
     - **Lead-time window**: Hard-skips imminent shows (`< 3 days` away) because last-minute posts miss Xiaohongshu's search & collect indexing window; boosts the **4–30 day golden pre-show search window**.
     - **Heat floor**: Prioritizes shows with `hotScore >= 1500` or `soldOut` (Dec 2026 data showed obscure low-demand gigs stalled at 12–16 views while mid/high-demand 6-page guides reached 201 views & 4 saves).
   - Skips non-music events (theater, standup, magic, exhibitions, tribute/fan parties) and skips artists without `>= 4` Apple Music / iTunes album covers.
   - Shared dedup ledger: `/Users/yangpan/.local/share/beforeshow-social/showstart-video-ledger.json`.
   - **Strict Format Rule**: Always use **6-page 3:4 `LIVEHOUSE 行前手册` Slides** (`--mode slides`). Do NOT use 15s screen-recording videos unless the user explicitly overrides (`--mode video`) — Dec 2026 XHS telemetry confirmed 6-page guides deliver **5–16× views and real saves/shares** vs 0 saves for 15s videos.
2. **Primary Format — 6-Page 3:4 `LIVEHOUSE 行前手册` Slides (`npm run social:next-slides`, Default)**:
   - **P1 封面登机牌**: Blurred poster atmospheric backdrop + crisp concert poster + countdown & venue floating badges + TOC bar.
   - **P2 场馆定位与到场指南**: Exact date/weekday/start time, venue name/address, ticket status, and 3-step arrival guide (supports `--transit-json <path>` for verified subway/exit directions; never fabricates unverified subway exits).
   - **P3 核心专辑预习**: Top 3 full-length albums with real iTunes artwork, year/track count, and track pills.
   - **P4 曲库补全 & `冲天抛洒`**: 4 singles/extra releases + native-style BeforeShow `冲天抛洒` iPhone mockup with all real album covers.
   - **P5 入场防踩坑清单**: 5 practical Livehouse reminders (arrival buffer, ID/tickets, layering, bag/drinks, post-show exit).
   - **P6 倒计时 & 年度足迹海报墙**: Dual BeforeShow iPhone mockups (`当前现场` countdown + `足迹 · 全部现场` poster wall) + song-request engagement prompt.
   - Renders via headless Chrome (`playwright-core`) in ~5s with minimal CPU; never blocked by iOS Simulator load spikes.
3. **Optional Format — Three-Scene Native App Video (`npm run social:next-video` / `--mode video`)**:
   - **Scene 1 (`冲天抛洒`) → Scene 2 (`当前现场`) → Scene 3 (`足迹 · 全部现场`)** with real iTunes 30s BGM + system-health & FPS smoothness gate. If `SYSTEM_OVERLOADED` or `VIDEO_STUTTER_DETECTED` occurs, fall back to `npm run social:next-slides` rather than publishing choppy video.
4. **Dual-Platform Anti-Throttling Rules**:
   - **Xiaohongshu (图文笔记, Default)**: Open `https://creator.xiaohongshu.com/publish/publish?target=image` (`上传图文`), upload all 6 `slides` in order, title `<= 20` weighted units explicitly targeting showgoers, link-free body (`bodyFilePath`), and `App Store 搜「开场前」` posted in the author's first comment (`commentFilePath`).
   - **Weibo (多图博文, Default)**: Open `https://weibo.com/`, upload all 6 `slides` + `weiboFilePath` (hashtags + `https://beforeshow.doublewaterapps.com`).

## 2. Execution Workflows

### Mode A: Dispatch via Dropbox Bridge (from Scheduled Tasks or Sandboxed Agent)

```bash
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
node scripts/agy-social-bridge.mjs enqueue --wait --timeout-sec 360
```

Optional overrides: `--mode slides|video` (defaults to `slides`), `--city <上海|北京|广州|深圳|成都|杭州|南京|武汉|重庆|西安>`, or `--activity-id <showStartId>`.
Ensure the unsandboxed local worker is running in macOS Terminal:

```bash
npm run social:worker
```

### Mode B: Direct Execution (from Unsandboxed Local `agy`)

1. **Select Next Unpublished ShowStart Concert & Render 6-Page Slides**:
   ```bash
   npm run social:next-slides
   ```
   (Optional: verify subway/transit directions via web search and pass `--transit-json <path>` to enrich Slide 2 with exact verified subway/exit steps; or use `npm run social:next-video` when video is explicitly requested.)
2. **Publish via `ego-browser` (`ego lite`)**:
   - Run `/Users/yangpan/.local/bin/ego-browser skill` and use dedicated agent TaskSpace `taskSpace("beforeshow-social-auto")` (never hijack user space `beforeshow-social`).
   - Upload all 6 `slides` on Xiaohongshu Creator Center (`https://creator.xiaohongshu.com/publish/publish?target=image`), fill `title` + `bodyFilePath`, publish, record the new note ID, and add `commentFilePath` as the author's first comment.
   - Upload all 6 `slides` on Weibo (`https://weibo.com/`), fill `weiboFilePath`, publish, and record the Weibo permalink.
   - Finish cleanly with `await task.finish({ keep: [] })`.
3. **Mark Ledger Posted**:
   ```bash
   node scripts/social-video/select-next-showstart-video.mjs --mark-posted --activity-id <activityId> --note-id <optionalNoteId> --weibo-url <optionalWeiboUrl>
   ```

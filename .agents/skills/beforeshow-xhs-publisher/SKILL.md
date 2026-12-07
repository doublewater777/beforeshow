---
name: beforeshow-xhs-publisher
description: Autonomously select upcoming ShowStart (秀动) live music shows from popular Chinese cities without duplicates, record 15s 60fps BeforeShow iOS in-app videos (冲天抛洒 hook + 当前现场 + 足迹全部现场) with artist iTunes preview BGM and 冲天抛洒 cover extraction, and dispatch Xiaohongshu + Weibo video publishing via agy-social-bridge and local agy + ego lite with pinned conversion comments.
---

# beforeshow-xhs-publisher

Autonomously turns trending upcoming ShowStart (`秀动`) live-music shows across 10 popular Chinese cities into 15-second native BeforeShow (`《开场前》`) iOS app videos (`冲天抛洒` opening & cover → `当前现场` countdown → `足迹 · 全部现场` retention poster wall) with real artist iTunes preview BGM, publishing to both Xiaohongshu (video note + pinned first comment) and Weibo (video post) via `scripts/agy-social-bridge.mjs` and `ego-browser` (`ego lite`).

## 1. Core Content & Selection Rules

1. **ShowStart Hot-City Queue & Zero Duplicates**:
   - Rotates through 10 hot domestic cities (`上海、北京、广州、深圳、成都、杭州、南京、武汉、重庆、西安`) and scans each city's upcoming live-music list top-to-bottom.
   - Skips non-music events (theater, standup, magic, exhibitions, tribute/fan parties) and skips artists without `>= 4` Apple Music / iTunes album covers or a downloadable 30s preview clip.
   - Shared dedup ledger: `/Users/yangpan/.local/share/beforeshow-social/showstart-video-ledger.json`.
2. **Three-Scene Native Video + Cover + Artist BGM**:
   - **Scene 1 (`冲天抛洒`)**: Opens directly on `听 → 挑一张 → 冲天抛洒` with the show artist's real album covers flying and catching mid-air; extracts a sharp face-front frame as `cover-3x4.png` (`1080x1440`) and `cover-full.png`.
   - **Scene 2 (`当前现场`)**: Switches smoothly to the show's real countdown, poster, date, and venue.
   - **Scene 3 (`足迹 · 全部现场`)**: Switches to `足迹` and smoothly scrolls down through the multi-year `全部现场` poster wall to convey long-term retention value.
   - **System Health & Smoothness Gate**: Automatically checks macOS CPU/memory load before recording (waits for load spikes to clear; aborts with `SYSTEM_OVERLOADED` if overloaded), audits rendered FPS & max stutter after recording (aborts with `VIDEO_STUTTER_DETECTED` if still choppy after 1 retry), and shuts down the dedicated `BeforeShow Social Video` simulator right after capture to free RAM. Never publish if `social:next-video` reports `SYSTEM_OVERLOADED` or `VIDEO_STUTTER_DETECTED`.
   - **BGM**: Muxes the artist's real iTunes 30-second song preview with smooth fade-in/out.
3. **Dual-Platform Anti-Throttling Rules**:
   - **Xiaohongshu**: Video note (`videoPath`) + `冲天抛洒` 3:4 cover (`coverPath`), title `<= 20` weighted units, link-free body (`bodyFilePath`), and `App Store 搜「开场前」` posted in the author's first comment (`commentFilePath`).
   - **Weibo**: Same `videoPath` (with `coverFullPath` if supported) + `weiboFilePath` (hashtags + `https://beforeshow.doublewaterapps.com`).

## 2. Execution Workflows

### Mode A: Dispatch via Dropbox Bridge (from Scheduled Tasks or Sandboxed Agent)

```bash
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
node scripts/agy-social-bridge.mjs enqueue --wait --timeout-sec 360
```

Optional overrides: `--city <上海|北京|广州|深圳|成都|杭州|南京|武汉|重庆|西安>` or `--activity-id <showStartId>`.
Ensure the unsandboxed local worker is running in macOS Terminal:

```bash
npm run social:worker
```

### Mode B: Direct Execution (from Unsandboxed Local `agy`)

1. **Select Next Unpublished ShowStart Concert & Record Video**:
   ```bash
   npm run social:next-video
   ```
2. **Publish via `ego-browser` (`ego lite`)**:
   - Run `/Users/yangpan/.local/bin/ego-browser skill` and reuse TaskSpace `'beforeshow-social'`.
   - Upload `videoPath` + `coverPath` on Xiaohongshu Creator Center (`上传视频`), fill `title` + `bodyFilePath`, publish, and add `commentFilePath` as the first comment.
   - Upload `videoPath` on Weibo composer (`https://weibo.com`), fill `weiboFilePath`, and publish.
3. **Mark Ledger Posted**:
   ```bash
   node scripts/social-video/select-next-showstart-video.mjs --mark-posted --activity-id <activityId> --note-id <optionalNoteId> --weibo-url <optionalWeiboUrl>
   ```

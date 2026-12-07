---
name: beforeshow-social-publisher
description: End-to-end ShowStart hot-city concert selection (deduplicated), 15s 60fps iPhone 18 Pro native BeforeShow in-app video recording (冲天抛洒 + 当前现场 + 足迹全部现场) with artist iTunes preview BGM & 冲天抛洒 cover extraction, Xiaohongshu & Weibo video copy generation, and shared agy-social-bridge + ego-browser dual-platform publishing workflow for BeforeShow (开场前).
---

# BeforeShow ShowStart In-App Video Social Workflow (`开场前`)

Replaces the legacy `*.gov.cn` approval poster workflow with real **ShowStart (`秀动`) hot-city concert selection + BeforeShow iOS in-app video recording** for Xiaohongshu (video note) and Weibo (video post), dispatched via `scripts/agy-social-bridge.mjs` and executed locally via `agy` + `ego-browser` (`ego lite`). Full operational reference: `docs/specs/approved-shows/social-auto-publish.md`.

## 1. Core Rules

1. **ShowStart Hot-City Sequential Sourcing & Strict Deduplication**
   - Rotates across 10 popular Chinese live-music cities (`上海、北京、广州、深圳、成都、杭州、南京、武汉、重庆、西安`) and walks each city's ShowStart upcoming live-music list top-to-bottom.
   - Automatically filters out non-music noise (theater, standup, magic, exhibitions, tribute/fan parties) and skips niche shows whose artists lack `>= 4` Apple Music / iTunes album covers or a 30s preview track, ensuring `冲天抛洒` is filled with real album art and authentic artist BGM.
   - Deduplicates by `activityId` and `(city, mainArtist)` in `/Users/yangpan/.local/share/beforeshow-social/showstart-video-ledger.json` — never posts the same concert twice.
2. **Three-Scene Native App Video (~15s, 60fps, iPhone 18 Pro Simulator)**
   - **Scene 1 (`0s–5.8s`, Hook + Cover)**: `听` → `挑一张` → `冲天抛洒` (`.toss`) with the ShowStart artist's real album covers tumbling upward, including an interactive hold-and-catch pause (`~2.1s–3.2s`) where covers turn face-front; the sharpest face-front frame is extracted as both `cover-3x4.png` (`1080x1440` Xiaohongshu feed cover) and `cover-full.png`.
   - **Scene 2 (`5.8s–9.8s`, Concert Context)**: `当前现场` home screen displaying the ShowStart show's real poster, title, countdown, date, and venue.
   - **Scene 3 (`9.8s–15.6s`, Retention Value)**: `足迹` smoothly scrolling down into the `全部现场` multi-year concert poster wall.
   - **Pre-Flight System Health & Post-Recording Smoothness Gate**: Before launching the simulator, `video-recorder.mjs` checks macOS CPU idle (`>= 35%`), load/core (`<= 0.75`), memory free (`>= 18%`), and active `xcodebuild`/`ffmpeg` processes, waiting up to 90s for spikes to settle (aborting with `SYSTEM_OVERLOADED` if still overloaded). After recording via hardware HEVC, it audits actual rendered FPS & max stutter on Scene 1 (`冲天抛洒`) and Scene 3 (`足迹` scroll), auto-retrying once if `< 48fps` or stutter `> 120ms` (aborting with `VIDEO_STUTTER_DETECTED` rather than publishing choppy video), and shuts down the dedicated `BeforeShow Social Video` simulator immediately afterward to reclaim ~2.5 GB RAM.
   - **Audio**: Clean native recording muxed with the artist's real iTunes 30-second song preview (fade-in / fade-out, H.264/AAC MP4 `+faststart`).
3. **Channel Formatting Rules**
   - **Xiaohongshu (视频笔记)**: Upload `videoPath` on the video publish tab (`上传视频`), set `coverPath` (`cover-3x4.png`, `冲天抛洒`) as the cover, keep title `<= 20` weighted units (`CJK = 1`, `ASCII = 0.5`) and body free of URLs / QR codes / store-download words, then post `commentFilePath` (`App Store 搜「开场前」`) as the author's first comment.
   - **Weibo (视频博文)**: Upload `videoPath` (and `coverFullPath` if cover upload is present) with `weiboFilePath` (includes hashtags + `https://beforeshow.doublewaterapps.com`).

## 2. CLI & Bridge Commands

Run from `/Users/yangpan/Desktop/dev/beforeshow`:

```bash
# Start unsandboxed local agy + ego lite worker in macOS Terminal
npm run social:worker

# Enqueue a ShowStart video publish job and wait for local agy + ego lite result
npm run social:enqueue -- --wait

# Optional city / activity overrides
node scripts/agy-social-bridge.mjs enqueue --city 成都 --wait
node scripts/social-video/select-next-showstart-video.mjs --dry-run
npm run social:next-video

# Record completed publication in /Users/yangpan/.local/share/beforeshow-social/showstart-video-ledger.json
node scripts/social-video/select-next-showstart-video.mjs --mark-posted --activity-id <activityId> --note-id <optionalXhsNoteId> --weibo-url <optionalWeiboUrl>
```

## 3. Browser Workflow with `ego-browser`

1. Read `.agents/skills/ego-browser/SKILL.md` and run `/Users/yangpan/.local/bin/ego-browser skill`.
2. Reuse TaskSpace `'beforeshow-social'` so logged-in sessions in `ego lite.app` are preserved.
3. Open Xiaohongshu Creator Center video publisher (`https://creator.xiaohongshu.com/publish/publish`), upload `videoPath`, set `coverPath` (`冲天抛洒` 3:4 cover), fill `title` + `bodyFilePath`, publish, and post `commentFilePath` as the author's first comment.
4. Open Weibo composer (`https://weibo.com`) in the same TaskSpace, upload `videoPath` (and cover if available), fill `weiboFilePath`, and publish.
5. Run `--mark-posted` to record the published `activityId` and advance the hot-city rotation cursor.

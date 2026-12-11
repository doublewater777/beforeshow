---
name: beforeshow-social-publisher
description: End-to-end ShowStart hot-city concert selection (deduplicated), 15s 60fps iPhone 18 Pro native BeforeShow in-app video recording (冲天抛洒 + 当前现场 + 足迹全部现场) with artist iTunes preview BGM & 冲天抛洒 cover extraction, Xiaohongshu & Weibo video copy generation, and shared agy-social-bridge + ego-browser dual-platform publishing workflow for BeforeShow (开场前).
---

# BeforeShow ShowStart Social Workflow (`开场前`)

Turns trending upcoming **ShowStart (`秀动`) hot-city concerts** into high-retention **6-page 3:4 (`1080×1440`)《LIVEHOUSE 行前手册》multi-image Slides** (default preferred format) — or optionally 15s 60fps BeforeShow iOS in-app videos (`--mode video`) — for Xiaohongshu and Weibo via `scripts/agy-social-bridge.mjs` and local `agy` + `ego-browser` (`ego lite`). Full operational reference: `docs/specs/approved-shows/social-auto-publish.md`.

## 1. Core Rules

1. **ShowStart Hot-City Sequential Sourcing & Strict Deduplication**
   - Rotates across 10 popular Chinese live-music cities (`上海、北京、广州、深圳、成都、杭州、南京、武汉、重庆、西安`) and ranks upcoming shows by ShowStart `hotScore` (soldOut / soonest tie-breakers).
   - Filters non-music noise (theater, standup, magic, exhibitions, tribute/fan parties) and skips niche shows lacking `>= 4` Apple Music / iTunes album covers.
   - Deduplicates by `activityId` and `(city, mainArtist)` in `/Users/yangpan/.local/share/beforeshow-social/showstart-video-ledger.json` — never posts the same concert twice.
2. **Primary Format: 6-Page 3:4 `LIVEHOUSE 行前手册` Multi-Image Slides (`npm run social:next-slides`)**
   - Dark-editorial livehouse magazine cards (`1080×1440`, zero simulator overhead, ~5s render via headless Chrome):
     1. **P1 封面登机牌**: Poster + countdown & venue badges + TOC.
     2. **P2 场馆与到场指南**: Exact date/time/venue/address + 3-step arrival guide (optional `--transit-json` for verified subway/exit directions).
     3. **P3 核心专辑预习**: Top 3 full-length albums with real covers & representative tracks.
     4. **P4 单曲补全 & 冲天抛洒**: 4 singles/extra releases + BeforeShow `冲天抛洒` iPhone showcase.
     5. **P5 入场防踩坑清单**: 5 practical Livehouse prep items.
     6. **P6 倒计时 & 足迹海报墙**: Dual BeforeShow iPhone mockups (`当前现场` + `足迹 · 全部现场`) + song-request prompt.
3. **Optional Format: Three-Scene Native App Video (`npm run social:next-video` / `--mode video`)**
   - `冲天抛洒` (`0s–5.8s`) → `当前现场` (`5.8s–9.8s`) → `足迹 · 全部现场` (`9.8s–15.6s`) with iTunes 30s BGM, guarded by `system-health.mjs` & FPS smoothness audit. Never publish choppy video; switch to `social:next-slides` when overloaded.
4. **Channel Formatting Rules**
   - **Xiaohongshu (图文笔记, Default)**: Open `https://creator.xiaohongshu.com/publish/publish?target=image`, upload all 6 `slides` in order, title `<= 20` weighted units (`CJK = 1`, `ASCII = 0.5`) clearly naming the target audience, link-free body (`bodyFilePath`), and post `commentFilePath` (`App Store 搜「开场前」`) as the author's first comment.
   - **Weibo (多图博文, Default)**: Upload all 6 `slides` on `https://weibo.com/` with `weiboFilePath` (hashtags + `https://beforeshow.doublewaterapps.com`).

## 2. CLI & Bridge Commands

Run from `/Users/yangpan/Desktop/dev/beforeshow`:

```bash
# 1. Generate next unpublished ShowStart concert's 6-page Slides (default preferred mode)
npm run social:next-slides

# 2. Optional: pass verified venue transit steps JSON or target a specific city/activity
node scripts/social-video/select-next-showstart-video.mjs --mode slides --city 成都 --transit-json /path/to/transit.json
node scripts/social-video/select-next-showstart-video.mjs --mode slides --dry-run

# 3. Optional: record 15s 60fps iPhone 18 Pro native video instead
npm run social:next-video

# 4. Dropbox bridge worker & enqueue (defaults to slides mode; pass --mode video for video)
npm run social:worker
npm run social:enqueue -- --wait

# 5. Record completed publication in /Users/yangpan/.local/share/beforeshow-social/showstart-video-ledger.json
node scripts/social-video/select-next-showstart-video.mjs --mark-posted --activity-id <activityId> --note-id <optionalXhsNoteId> --weibo-url <optionalWeiboUrl>
```

## 3. Browser Workflow with `ego-browser`

1. Read `.agents/skills/ego-browser/SKILL.md` and run `/Users/yangpan/.local/bin/ego-browser skill`.
2. Use dedicated agent space `taskSpace("beforeshow-social-auto")` (do not hijack user space `beforeshow-social`).
3. Upload all 6 `slides` on Xiaohongshu Creator Center (`https://creator.xiaohongshu.com/publish/publish?target=image`), fill `title` + `bodyFilePath`, publish, record note ID, and post `commentFilePath` as the author's first comment.
4. Open Weibo (`https://weibo.com/`) in the same TaskSpace, upload all 6 `slides`, fill `weiboFilePath`, publish, and record permalink.
5. Call `await task.finish({ keep: [] })` and run `--mark-posted` to advance the hot-city rotation cursor.

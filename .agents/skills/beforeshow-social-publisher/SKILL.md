---
name: beforeshow-social-publisher
description: Approved concert selection, 3:4 warm-paper poster rendering, 5-persona copy generation, and local ego-browser publishing workflow for BeforeShow (开场前). Use when updating gov.cn approved shows, rendering concert posters, or running local social publishing workflows.
---

# BeforeShow Approved Shows & Social Workflow (`开场前`)

Manages commercial performance approval (`营业性演出批文`) selection, `1080x1440` (`3:4`) warm-paper poster rendering, and 5-persona copy generation (`lineup`, `stage`, `photo`, `guide`, `ticket`, `postshow`). Full operational reference: `docs/specs/approved-shows/social-auto-publish.md`.

## 1. Core Rules

1. **Official `*.gov.cn` Sources Only**
   - Every show's `approvalSourceURL` must originate from official Chinese government portals (`*.gov.cn`).
   - Never use third-party websites, never invent approval numbers, and leave `setlist` as `[]` whenever the official notice omits song attachments.
2. **Five Audience Personas (`一篇只对一类人`)**
   - `lineup` (`冲阵容的`): 谁登台、演几首、有无嘉宾或变更曲目（仅用于已公开歌单或音乐节阵容）
   - `stage` (`冲现场的`): 舞台规模、场馆声场、看台与内场视距
   - `photo` (`冲拍照的`): 场馆出片机位、穿搭色系建议
   - `guide` (`冲攻略的`): 进散场交通、检票时间、饮水与强实名安检规则
   - `ticket` (`冲票务的`): 开票节奏、票档参考、退改规则
   - `postshow` (`散场返场`): 重点巡演散场次日复盘歌单与现场体感，承接下一站观众
   - Title must explicitly state the target persona and stay `<= 20` weighted units (`CJK = 1`, `ASCII = 0.5`).
   - One show may be covered up to 5 times across separate days (one persona per post); prioritize personas with stronger reader feedback.
3. **Channel Formatting Rules**
   - **Xiaohongshu (`mode: "xhs"`)**: Poster PNGs, title, and body contain zero QR codes, zero external links, and zero store-download keywords. Use `pinned-comment.txt` for the author's first comment (`App Store 搜「开场前」`).
   - **Weibo**: Use `weibo.txt` (includes hashtags and single-show web card path `/s/<showId>`) with up to 9 poster PNGs.

## 2. CLI Commands

Run from `/Users/yangpan/Desktop/dev/beforeshow`:

```bash
# Generate next unpublished (showId, persona) pack in shared staging
npm --prefix apps/web run xhs:next

# Optional overrides by persona or showId
node apps/web/scripts/select-next-xhs-post.mjs --persona ticket
node apps/web/scripts/select-next-xhs-post.mjs --show sh-jaychou-20261009 --persona lineup

# Record completed publication in /Users/yangpan/.local/share/beforeshow-social/publish-ledger.json
node apps/web/scripts/select-next-xhs-post.mjs --mark-posted --show <showId> --persona <persona> --note-id <optionalNoteId>
```

## 3. Browser Workflow with `ego-browser`

1. Read the `ego-browser` skill (`.agents/skills/ego-browser/SKILL.md`) and run `/Users/yangpan/.local/bin/ego-browser skill`.
2. Reuse TaskSpace `'beforeshow-social'` so existing logged-in sessions in `ego lite.app` are preserved.
3. Open the Xiaohongshu creator image-note editor and Weibo composer in separate tabs within `'beforeshow-social'`, upload `imageFiles`, fill `title` + `body.txt` (plus `pinned-comment.txt` after note creation) and `weibo.txt`, then run `--mark-posted` to update the shared ledger.

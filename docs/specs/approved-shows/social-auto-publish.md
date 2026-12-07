# 秀动热门城市选品 +《开场前》App 实录视频双端自动发帖手册

本文档说明《开场前 BeforeShow》最新社媒自动发帖流程：放弃原先流量偏弱的 `.gov.cn` 报批图文海报，改为**从秀动热门城市列表顺序选品（永不重复）→ 在 iPhone 18 Pro 模拟器实录 15 秒 60fps App 三段视频 + 自动配该艺人 30 秒原声试听 BGM + 截取「冲天抛洒」封面 → 通过 `agy-social-bridge` 驱动本地 `agy` + `ego lite` 同步发布小红书视频笔记与微博视频**。

## 1. 架构分工

1. **秀动选品、iTunes 曲库校验与去重引擎（`scripts/social-video/`）**
   - `showstart-client.mjs`：拉取秀动 10 座热门演出城市（上海、北京、广州、深圳、成都、杭州、南京、武汉、重庆、西安）的即将开演音乐现场列表（`独立 / 摇滚 / 流行 / 民谣 / HipHop / 电子`），过滤话剧/脱口秀/魔术/展览/粉丝派对等非乐队现场，调用 `showstartParser.js` 获取演出详情，并通过 Apple iTunes 公开接口校验艺人真实专辑数（`>= 4` 张高清封面）与 30 秒原声试听（`previewUrl`），自动跳过搜不到专辑的冷门场。
   - `video-recorder.mjs`：录屏前先做系统负载体检（`system-health.mjs`，检查 CPU 空闲率、单核负载、内存余量与 `xcodebuild`/`ffmpeg` 等重任务；过载时自动等待回落，仍过载则直接报 `SYSTEM_OVERLOADED` 拒绝拍卡顿视频）。通过 `#if DEBUG` 专属演播参数 `--social-video-payload` 拉起独立干净的 `BeforeShow Social Video`（iPhone 18 Pro）模拟器，采用硬件 HEVC 采集并预压缩海报纹理至 Retina 尺寸，录完自动执行帧率/卡顿质检（要求动效与足迹滚动有效帧率 `>= 48fps` 且最大卡顿 `<= 120ms`，不达标自动冷却重试一次，仍不达标报 `VIDEO_STUTTER_DETECTED` 拒发），结束后自动关闭录制模拟器释放约 2.5GB 内存。
   - `copy-builder.mjs`：生成小红书视频标题（严格 `<= 20` 权重字）、零外链正文、首评引导（`App Store 搜「开场前」`）与微博视频文案。
   - `select-next-showstart-video.mjs`：主入口（快捷命令 `npm run social:next-video`），维护共享去重台账 `/Users/yangpan/.local/share/beforeshow-social/showstart-video-ledger.json`（按 `activityId` 与 `(城市, 主艺人)` 双重排重，同时缓存已跳过的冷门场与热门城市轮询游标 `cityCursor`）。
2. **iOS App 演播模式（`apps/ios/BeforeShow/Supporting/Debug/SocialVideoShowcase.swift`）**
   - 仅存在于 `#if DEBUG`，对 Release 构建与普通开发数据零侵入。
   - 预热全部本地 `file://` 封面进 `ShowCoverImageCache` 与 `FootprintLocalCoverCache` 后再发 `ready.flag`，确保第一帧零占位符、零加载圈。
   - 三段原生演播节奏（总长约 15.6 秒）：
     1. **`0.0s–5.8s` 开场强钩子（兼取封面）**：`听 → 挑一张 → 冲天抛洒`（`.toss`），真实专辑封面满屏抛洒，中段（`2.1s–3.2s`）模拟手指按住停顿、封面转向正面并抓取一张弹出（同时截该正面帧为封面）。
     2. **`5.8s–9.8s` 演出信息**：`冲天抛洒` 顺滑退场直接露出 `当前现场` 首页，展示本场秀动演出的真实海报、倒计时、时间与场馆。
     3. **`9.8s–15.6s` 留存价值**：切到 `足迹` 并由 `CADisplayLink` 驱动 60fps 匀速下滑至 `全部现场` 跨年海报墙。
3. **跨沙盒投递箱桥接器（`scripts/agy-social-bridge.mjs`）**
   - 本机 macOS 终端运行 `npm run social:worker` 监听 `/Users/yangpan/.local/share/beforeshow-social/inbox/`。
   - 定时任务或手动执行 `npm run social:enqueue -- --wait` 投递任务，本地无沙盒 `agy` 调用 `ego-browser` 在隔离 `beforeshow-social` TaskSpace 完成小红书视频笔记 + 微博视频发布并写回台账。

## 2. 双平台发布规范

- **小红书（视频笔记）**：
  - 入口：`https://creator.xiaohongshu.com/publish/publish`（默认「上传视频」Tab）
  - 上传 `videoPath`（H.264/AAC 60fps 竖屏 MP4），转码完成后使用 `coverPath`（`1080x1440` `3:4`「冲天抛洒」封面）设置封面。
  - 标题 `<= 20` 权重字，正文零外链、零二维码、零应用商店下载词。
  - 发布成功后立即在新笔记下发布作者首评 `commentFilePath`（引导 `App Store 搜「开场前」`）。
- **微博（视频博文）**：
  - 入口：`https://weibo.com` 发文框点击「视频」上传 `videoPath`（如有封面上传按钮则上传 `coverFullPath`），正文填入 `weiboFilePath`（含话题标签与 `https://beforeshow.doublewaterapps.com`）发送。

## 3. 常用命令

在仓库根目录 `/Users/yangpan/Desktop/dev/beforeshow` 执行：

```bash
# 1. 在本机 macOS 终端保持运行监听守护进程
npm run social:worker

# 2. 查看监听进程心跳与队列状态
npm run social:status

# 3. 投递一轮「秀动选品 + App 视频实录 + 小红书/微博双发」任务
npm run social:enqueue -- --wait

# 4. 指定城市或指定秀动 activityId 投递
node scripts/agy-social-bridge.mjs enqueue --city 成都 --wait
node scripts/agy-social-bridge.mjs enqueue --activity-id 315522 --wait

# 5. 仅演练选品与文案（不录屏不发帖）
node scripts/social-video/select-next-showstart-video.mjs --dry-run

# 6. 仅本地生成下一条视频与封面到 staging-video 目录
npm run social:next-video

# 7. 运行选品与文案单测
npm run test:social-video
```

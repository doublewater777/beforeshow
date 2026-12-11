# 秀动热门城市选品 +《开场前》6页行前手册多图 Slides / 视频双端自动发帖手册

本文档说明《开场前 BeforeShow》社媒自动发帖流程：**优先采用「秀动热门城市热度选品（永不重复）→ 免模拟器渲染 6 页 3:4《LIVEHOUSE 行前手册》高清多图 Slides（封面登机牌 → 场馆交通定位 → 核心专辑预习 → 单曲 & 冲天抛洒 → 入场防踩坑清单 → 倒计时 & 足迹海报墙）→ 驱动本地 `agy` + `ego lite` 同步发布小红书 6 图笔记与微博 6 图博文」**，并保留 `--mode video` 15 秒 60fps iPhone 18 Pro 实录视频模式作为可选模式。

## 1. 架构分工

1. **秀动选品、iTunes 曲库校验与去重引擎（`scripts/social-video/`）**
   - `showstart-client.mjs`：拉取秀动 10 座热门演出城市（上海、北京、广州、深圳、成都、杭州、南京、武汉、重庆、西安）的即将开演音乐现场列表（`独立 / 摇滚 / 流行 / 民谣 / HipHop / 电子`），过滤话剧/脱口秀/魔术/展览/粉丝派对等非乐队现场，按秀动热度（`hotScore`）排序，通过 Apple iTunes 公开接口校验艺人真实专辑数（`>= 4` 张高清封面）与曲目信息，自动跳过冷门场。
   - `slides-renderer.mjs`（**默认优先模式**）：基于 `playwright-core` + 本机 Chrome 无头渲染 6 张 `1080×1440`（3:4）暗黑舞台杂志风卡片，耗时约 5 秒且几乎不占 CPU，彻底避免模拟器高负载/掉帧问题；支持传入 `--transit-json <path>` 注入核实后的地铁/出口交通路线（未传入时仅使用真实场馆地址与时间线，绝不编造地铁口）。
   - `video-recorder.mjs`（可选 `--mode video` 模式）：录屏前做系统负载体检（`system-health.mjs`），拉起独立 `BeforeShow Social Video`（iPhone 18 Pro）模拟器硬件 HEVC 采集三段视频并执行帧率质检。
   - `copy-builder.mjs`：生成小红书图文/视频标题（严格 `<= 20` 权重字、点明目标受众）、零外链正文、首评引导（`App Store 搜「开场前」`）与微博文案。
   - `select-next-showstart-video.mjs`：主入口（默认 `--mode slides`，快捷命令 `npm run social:next-slides` / `npm run social:next-video`），维护共享去重台账 `/Users/yangpan/.local/share/beforeshow-social/showstart-video-ledger.json`（按 `activityId` 与 `(城市, 主艺人)` 双重排重与热门城市游标 `cityCursor`）。
2. **6 页 3:4《LIVEHOUSE 行前手册》模版结构**
   1. **P1 封面登机牌**：真实海报模糊氛围底 + 高清海报卡 + 倒计时/场馆双浮卡 + 目录条。
   2. **P2 场馆定位与到场指南**：日期/星期/开演时间、场馆地址、参考票价/售罄状态与三步到场指引。
   3. **P3 核心专辑预习**：自动精选最多 3 张全长专辑真实封面、发行年份与代表曲目标签。
   4. **P4 曲库补全 & 冲天抛洒**：4 张单曲/精选发行封面 +《开场前》冲天抛洒 iPhone 展示。
   5. **P5 入场防踩坑清单**：提前到场、证件票夹、洋葱穿搭、安检轻装与散场错峰 5 项实操备忘。
   6. **P6 倒计时 & 年度足迹墙**：双机位展示《开场前》当前现场倒计时与足迹全部现场海报墙 + 评论区点歌互动。
3. **跨沙盒投递箱桥接器（`scripts/agy-social-bridge.mjs`）**
   - 本机 macOS 终端运行 `npm run social:worker` 监听 `/Users/yangpan/.local/share/beforeshow-social/inbox/`。
   - 默认投递 `slides` 多图模式（可传 `--mode video` 切回视频），由本地无沙盒 `agy` 在隔离 `beforeshow-social-auto` TaskSpace 完成双端发布并写回台账。

## 2. 双平台发布规范

- **小红书（默认 6 图图文笔记）**：
  - 入口：`https://creator.xiaohongshu.com/publish/publish?target=image`（`上传图文` Tab）
  - 按顺序上传全部 6 张 `slides`（`1080×1440` PNG），标题 `<= 20` 权重字，正文零外链、零二维码、零应用商店下载词。
  - 发布成功后记录新笔记 ID，并在新笔记下发布作者首评 `commentFilePath`（引导 `App Store 搜「开场前」`）。
- **微博（默认 6 图博文）**：
  - 入口：`https://weibo.com/` 发文框上传全部 6 张 `slides`，正文填入 `weiboFilePath`（含话题标签与 `https://beforeshow.doublewaterapps.com`）发送。

## 3. 常用命令

在仓库根目录 `/Users/yangpan/Desktop/dev/beforeshow` 执行：

```bash
# 1. 本地生成下一场演出的 6 页 3:4 行前手册 Slides（默认推荐）
npm run social:next-slides

# 2. 仅演练选品与图文文案（不渲染图片不发帖）
node scripts/social-video/select-next-showstart-video.mjs --mode slides --dry-run

# 3. 注入已核实的场馆地铁交通 JSON 渲染指定城市
node scripts/social-video/select-next-showstart-video.mjs --mode slides --city 成都 --transit-json /path/to/transit.json

# 4. 可选：生成 15 秒 60fps 模拟器实录视频
npm run social:next-video

# 5. 投递一轮自动发帖任务（默认 slides；加 --mode video 可走视频）
npm run social:worker
npm run social:enqueue -- --wait

# 6. 运行选品、文案与 Slides 数据单测
npm run test:social-video
```

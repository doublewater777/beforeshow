# 过审演出数据更新与小红书 / 微博自动发帖操作手册

本文档说明《开场前 BeforeShow》「全国营业性演出批文库」的数据更新机制、五类受众内容规则、双平台账号人设资料配置，以及通过「共享投递箱监听桥接脚本」驱动本地 `agy` + `ego lite`（`ego-browser`）自动发布的完整流程。

## 1. 架构分工

1. **云端定时同步与查询接口（腾讯云开发 CloudBase）**
   - 环境 ID：`beforeshow-d2g0gv0zz4cc249dc`（`ap-shanghai`）
   - 定时同步函数：`syncApprovedShows`（内置触发器 `twiceDailyGovSync`，每天 `10:00` 与 `20:00` 巡检各省市文旅部门 `.gov.cn` 公示页并更新 `approvedShows` 集合）
   - 查询接口函数：`getApprovedShow`（支持 `?id=<showId>` 单场查询与 `?list=recent&status=approved&limit=60` 列表拉取，供 Web `/approvals/` 与 iOS「开场前 · 全国过审演出库」使用）
2. **本地选品、3:4 海报渲染与五类受众文案引擎（`apps/web`）**
   - 官方批文数据源：`apps/web/scripts/data/gov-approved-shows.mjs`（覆盖华东、华北、华南、华中、西南、东北、西北 7 大区 37 城）
   - 选品排重脚本：`apps/web/scripts/select-next-xhs-post.mjs`（快捷命令 `npm --prefix apps/web run xhs:next`）
   - 共享状态目录：`/Users/yangpan/.local/share/beforeshow-social/`（内含去重台账 `publish-ledger.json`、渲染目录 `staging/`，以及桥接队列 `inbox/`、`running/`、`outbox/`）
3. **跨沙盒投递箱桥接器（`scripts/agy-social-bridge.mjs`）**
   - 你在 macOS 终端启动无沙盒守护进程 `npm run social:worker`，脚本实时监听 `inbox/`。
   - Gemini（或每天 `12:30` / `19:30` 的定时任务）运行 `npm run social:enqueue -- --wait` 投递任务文件，本机守护进程自动拉起 `/Users/yangpan/.local/bin/agy` 调用 `ego-browser` 在隔离 `TaskSpace` 内完成小红书与微博发帖，并将结果写回 `outbox/`。

## 2. 核心业务规则

### 2.1 数据源铁律：仅限中国政府 `.gov.cn` 报批公示

- 所有演出的 `approvalSourceURL` 必须来自各级文化和旅游行政部门官网（`*.gov.cn`）。
- 严禁采集本地宝、搜狐、新浪、微博或第三方票务资讯页；严禁虚构批准文号或拼凑“代表曲目歌单”。
- 若政务「双公示」结果未附报批歌单，`setlist` 必须保持 `[]`，海报与网页自动以「政务许可摘要」单页卡片呈现。

### 2.2 五类受众单点切入 + 散场返场接力

每篇内容只面向一类观众，标题直接点明受众，且小红书标题严格控制在 `<= 20` 权重字（中文计 `1`，英文与数字计 `0.5`）：

| Persona ID | 面向人群 | 标题示例 | 核心信息点 | 触发条件 |
| --- | --- | --- | --- | --- |
| `lineup` | 冲阵容的 | `歌单党速存！任贤齐上海加歌6首` | 谁登台、报批曲目数、有无嘉宾或新增曲目 | 已公开批文歌单或音乐节阵容 |
| `stage` | 冲现场的 | `冲现场必看｜孙燕姿苏州站场馆视野` | 体育场/体育馆体量、声场听感、看台与内场视距 | 全部过审演出 |
| `photo` | 冲拍照的 | `冲拍照必看｜蔡依林厦门站出片穿搭` | 场馆外立面与日落机位、适合现场灯光的穿搭色系 | 全部过审演出 |
| `guide` | 冲攻略的 | `冲攻略必看｜五月天北京站进场交通` | 地铁进散场路线、检票时间、强实名与饮水安检须知 | 全部过审演出 |
| `ticket` | 冲票务的 | `冲票务必看｜刘德华广州站开票前瞻` | 批文下发至开票节奏、票档参考、阶梯退改规则 | 全部过审演出 |
| `postshow` | 散场返场 | `散场别走｜周杰伦上海站歌单复盘` | 已唱曲目核对、观众返图与合唱感受、下一站巡演接力 | 重点巡演散场次日自动优先触发 |

### 2.3 双平台排版与防限流规范

- **小红书（图文笔记）**：使用 `mode: "xhs"` 生成 `1080x1440`（`3:4`）暖纸编辑部海报，图片与正文内无二维码、无外链、无应用商店引导词；发布后将 `pinned-comment.txt` 发为作者首评。
- **微博（快报直发）**：使用 `weibo.txt` 正文（含话题词与 `/s/<showId>` 单场卡片链接），配同一组高清海报（最多 9 张）。

## 3. 小红书与微博账号资料填写指南

账号统一定位为**「克制、温暖的现场演出报批情报与观演手账站」**，既建立自然搜索词心智（「开场前」），又避免硬广营销号限流：

| 字段 | 小红书填写建议（防限流人设版） | 微博填写建议（直搜快报版） |
| --- | --- | --- |
| **昵称** | `开场前 · 演出手账`（备选：`开场前Live报批站`） | `开场前演出快报`（备选：`开场前BeforeShow`） |
| **账号 ID** | `beforeshow` 或 `beforeshow_live` | 个性域名 `beforeshow` |
| **头像** | 直接使用《开场前》App「暗场灯缝」原版高清无字圆角图标（不要叠二维码或「App下载」字样） | 同左「暗场灯缝」原版高清图标 |
| **主页背景图** | 暖纸点阵底色（`#EAE3D5`）配一句衬线小字：`灯亮之前，先进入状态` | 同左暖纸氛围横幅，可加小字 `全国演唱会 · 音乐节过审情报` |
| **个人简介** | `🕯️ 灯亮之前，先进入状态`<br>`📋 每日整理全国文旅公开过审演出与报批歌单`<br>`🏟️ 按歌单 / 现场 / 拍照 / 进场 / 票务拆解看演干货`<br>`🎫 不卖票 · 不代抢 · 纯现场同好备忘` | `灯亮之前，先进入状态 🕯️`<br>`每日同步全国文化和旅游部门公开过审演唱会、音乐节批文与报批歌单。`<br>`iOS 锁屏倒计时与歌单预习工具《开场前》官方快报号。` |
| **地区 / 职业** | 地区选常驻一线城市（如上海/北京），兴趣身份选「音乐 / 演出现场」 | 分类选「音乐 / 演出资讯」 |

**资料避坑提醒**：
- 小红书未做蓝 V 企业认证前，**简介里不要出现「App」「官方号」「点击下载」「微信号」「网址」**，靠昵称里的「开场前」三字加上置顶首评即可自然承接 App Store 搜索回流。
- 微博对个人工具开发者友好，简介可直接写明 iOS 工具《开场前》，后续发帖直带 `/s/<showId>` 网页卡片链接也不会限流。

## 4. 投递箱桥接脚本使用命令

在仓库根目录 `/Users/yangpan/Desktop/dev/beforeshow` 执行：

```bash
# 1. 在你本机 macOS 终端启动无沙盒监听守护进程（保持运行即可）
npm run social:worker

# 2. 查看监听进程心跳与投递箱排队状态
npm run social:status

# 3. 投递一轮自动发帖任务并等待结果回传（Gemini 定时任务每天会自动调这一条）
npm run social:enqueue -- --wait

# 4. 定向投递某个表现最好的受众切角（例如 ticket / guide / lineup）
npm run social:enqueue -- --persona ticket --wait
```

## 5. 数据更新常用命令

```bash
# 手动触发云端巡检省市文旅厅 .gov.cn 公示页
tcb fn invoke syncApprovedShows -e beforeshow-d2g0gv0zz4cc249dc

# 更新本地 gov-approved-shows.mjs 后，重新生成 Web 静态数据与 iOS 种子文件并同步云端
node apps/web/scripts/build-approvals-showcase.mjs
npm --prefix apps/web test
python3 apps/ios/scripts/check_architecture.py
node scripts/seed-approved-shows.mjs
```

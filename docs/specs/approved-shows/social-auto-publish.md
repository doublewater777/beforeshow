# 过审演出数据更新与小红书 / 微博自动发帖操作手册

本文档说明《开场前 BeforeShow》「全国营业性演出批文库」的数据更新机制、五类受众内容规则，以及在本地终端启动 `agy` 配合 `ego lite`（`ego-browser`）完成日常选品、海报渲染与图文发布的标准流程。

## 1. 架构分工

1. **云端定时同步与查询接口（腾讯云开发 CloudBase）**
   - 环境 ID：`beforeshow-d2g0gv0zz4cc249dc`（`ap-shanghai`）
   - 定时同步函数：`syncApprovedShows`（内置触发器 `twiceDailyGovSync`，每天 `10:00` 与 `20:00` 巡检各省市文旅部门 `.gov.cn` 公示页并更新 `approvedShows` 集合）
   - 查询接口函数：`getApprovedShow`（支持 `?id=<showId>` 单场查询与 `?list=recent&status=approved&limit=60` 列表拉取，供 Web `/approvals/` 与 iOS「开场前 · 全国过审演出库」使用）
2. **本地选品、3:4 海报渲染与五类受众文案引擎（`apps/web`）**
   - 官方批文数据源：`apps/web/scripts/data/gov-approved-shows.mjs`（覆盖华东、华北、华南、华中、西南、东北、西北 7 大区 37 城）
   - 选品排重脚本：`apps/web/scripts/select-next-xhs-post.mjs`（快捷命令 `npm --prefix apps/web run xhs:next`）
   - 共享发布台账：`/Users/yangpan/.local/share/beforeshow-social/publish-ledger.json`（产物暂存于同级 `staging/<showId>-<persona>/`，Gemini 定时任务与本地 `agy` 共用同一份台账，避免重复发帖）
3. **本地执行器（`agy` + `ego lite`）**
   - 终端运行 `/Users/yangpan/.local/bin/agy` 时会自动发现仓库内的 `.agents/skills/beforeshow-social-publisher/SKILL.md` 与 `.agents/skills/ego-browser/SKILL.md`，通过 `/Users/yangpan/.local/bin/ego-browser` 在隔离 `TaskSpace` 中复用 `ego lite.app` 已登录账号完成图文发布，不打扰日常浏览标签页。

## 2. 核心业务规则

### 2.1 数据源铁律：仅限中国政府 `.gov.cn` 报批公示

- 所有演出的 `approvalSourceURL` 必须来自各级文化和旅游行政部门官网（`*.gov.cn`）。
- 严禁采集本地宝、搜狐、新浪、微博或第三方票务资讯页；严禁虚构批准文号或拼凑“代表曲目歌单”。
- 若政务「双公示」结果未附报批歌单，`setlist` 必须保持 `[]`，海报与网页自动以「政务许可摘要」单页卡片呈现。
- `apps/web/scripts/build-approvals-showcase.mjs`、云函数 `isOfficialGovCnUrl` 与 iOS `ApprovedShowSetlistSyncTests.swift` 均开启 `.gov.cn` 强制校验。

### 2.2 五类受众单点切入 + 散场返场接力

每篇内容只面向一类观众，标题直接点明受众，且小红书标题严格控制在 `<= 20` 权重字（中文计 `1`，英文与数字计 `0.5`）：

| Persona ID | 面向人群 | 标题示例 | 核心信息点 | 触发条件 |
| --- | --- | --- | --- | --- |
| `lineup` | 冲阵容的 | `冲阵容必看｜周杰伦上海站过审歌单` | 谁登台、报批曲目数、有无嘉宾或新增曲目 | 已公开批文歌单或音乐节阵容 |
| `stage` | 冲现场的 | `冲现场必看｜孙燕姿苏州站场馆视野` | 体育场/体育馆体量、声场听感、看台与内场视距 | 全部过审演出 |
| `photo` | 冲拍照的 | `冲拍照必看｜蔡依林厦门站出片穿搭` | 场馆外立面与日落机位、适合现场灯光的穿搭色系 | 全部过审演出 |
| `guide` | 冲攻略的 | `冲攻略必看｜五月天北京站进场交通` | 地铁进散场路线、检票时间、强实名与饮水安检须知 | 全部过审演出 |
| `ticket` | 冲票务的 | `冲票务必看｜刘德华广州站开票前瞻` | 批文下发至开票节奏、票档参考、阶梯退改规则 | 全部过审演出 |
| `postshow` | 散场返场 | `散场别走｜周杰伦上海站歌单复盘` | 已唱曲目核对、观众返图与合唱感受、下一站巡演接力 | 重点巡演散场次日自动优先触发 |

放量与排重规则：
- **一场演出最多拆 5 篇**：跨不同日期按不同 `persona` 轮换（同一天不会重复选同一场演出）。
- **数据反馈加码**：哪类受众互动与收藏高，后续可通过 `--persona <id>` 定向多排该切角。
- **散场不停更**：重点场次散场次日优先输出 `postshow` 复盘帖，用现场反馈带动下一城观众。

### 2.3 双平台排版与防限流规范

- **小红书（图文笔记）**
  - 使用 `mode: "xhs"` 生成 `1080x1440`（`3:4`）暖纸编辑部海报，图片内无二维码、无网址。
  - 标题与正文不放任何外链、二维码或应用商店下载引导词。
  - 笔记发出后，将 `pinned-comment.txt` 发为作者首条评论（温和提示可在 App Store 搜索「开场前」导入歌单与锁屏倒计时）。
- **微博（快报直发）**
  - 使用 `weibo.txt` 正文（含演出批文话题与 `/s/<showId>` 单场分享页链接），配同一组高清海报（最多 9 张）。

## 3. 数据更新常用命令

在 `/Users/yangpan/Desktop/dev/beforeshow` 根目录运行：

```bash
# 1. 手动触发云端巡检省市文旅厅 .gov.cn 公示页（云端默认每天 10:00 / 20:00 自动执行）
tcb fn invoke syncApprovedShows -e beforeshow-d2g0gv0zz4cc249dc

# 2. 更新本地 gov-approved-shows.mjs 后，重新生成 Web 静态数据与 iOS 种子文件
node apps/web/scripts/build-approvals-showcase.mjs

# 3. 运行全量单元校验、前端构建与 iOS 架构检查
npm --prefix apps/web test
npm --prefix apps/web run build:web
python3 apps/ios/scripts/check_architecture.py

# 4. 将本地全量 .gov.cn 过审演出同步写入 CloudBase 生产数据库
node scripts/seed-approved-shows.mjs
```

## 4. 使用本地 `agy` 驱动 `ego lite` 发帖

### 4.1 首次登录准备（仅需一次）

打开 `/Applications/ego lite.app`，在浏览器内登录一次小红书创作者服务平台与微博网页版。之后 `ego-browser` 会在独立 `TaskSpace`（`beforeshow-social`）中直接复用登录态。

### 4.2 本地预览下一篇待发队列

```bash
cd /Users/yangpan/Desktop/dev/beforeshow
npm --prefix apps/web run xhs:next
```

脚本会输出本轮选中的 `showId`、`persona`、`title`、`bodyFilePath`、`commentFilePath`、`weiboFilePath` 与 `imageFiles` 海报数组。

### 4.3 启动 `agy` 执行自动发布

在终端进入仓库并启动 `agy`：

```bash
cd /Users/yangpan/Desktop/dev/beforeshow
/Users/yangpan/.local/bin/agy
```

可直接复制以下提示词给 `agy`：

- **日常自动轮换发帖**：
  > 请按仓库里的 `beforeshow-social-publisher` 和 `ego-browser` 技能执行一轮发帖：先运行 `npm --prefix apps/web run xhs:next` 生成下一篇待发演出海报与受众文案，再用 `ego-browser` 在 `beforeshow-social` TaskSpace 中完成小红书图文发布（含 `pinned-comment.txt` 首评）与微博发布，最后运行 `--mark-posted` 记录到共享台账。

- **按表现最好的受众切角定向发帖**（如指定 `ticket` / `guide` / `lineup`）：
  > 请按 `beforeshow-social-publisher` 技能定向发一篇票务切角内容：运行 `node apps/web/scripts/select-next-xhs-post.mjs --persona ticket`，用 `ego-browser` 同步发布小红书（附首评）与微博，完成后执行 `--mark-posted` 更新台账。

### 4.4 备选纯 CLI 方式

若未启动 `ego lite.app`，本机已安装的 `/Users/yangpan/.local/bin/xhs` 也支持通过 `xhs status` / `xhs post` / `xhs comment` 发送小红书笔记，完成后同样执行 `--mark-posted` 写入 `/Users/yangpan/.local/share/beforeshow-social/publish-ledger.json` 即可。

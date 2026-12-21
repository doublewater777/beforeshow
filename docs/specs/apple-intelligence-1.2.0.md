# BeforeShow 1.2.0 Design Spec — Apple 智能与系统原生增强

- **目标版本**：`1.2.0`
- **最低系统兼容**：保持 `iOS 17.0` 部署目标不变；所有 Apple Intelligence (`FoundationModels`) 能力使用 `#available(iOS 26.0, *)` + 运行时 `SystemLanguageModel.default.availability` 门控，未支持设备自动走本地规则或现有云端兜底。
- **产品原则**：
  - 延续「不是票夹，不是行程表，只陪你慢慢靠近这一场」的克制气质，**不做聊天框、不做泛化 AI 助手入口**。
  - 所有个人足迹、评分、笔记、偏好计算均在**端侧完成**，不向第三方模型上传私人观演记录。
  - **零 SwiftData `@Model` 结构变更**（不引入持久化迁移风险）；所有新增缓存均为可丢弃的本地派生缓存或轻量 `UserDefaults` 存储。
  - 严格遵守 `apps/ios/ARCHITECTURE.md`（单文件源码 ≤ 600 行、新文件尽量 < 400 行、依赖单向流动）与 `Presentation Discipline`（不连续接力弹窗）。

---

## 0. 公共基础设施：`Infrastructure/Intelligence/`

所有 `FoundationModels` 调用统一收口到一个薄基础设施层，业务 Feature 不直接操作 `LanguageModelSession`。

```text
apps/ios/BeforeShow/Infrastructure/Intelligence/
├── AppleIntelligenceAvailability.swift   // 运行时可用性判断 + 统一门控协议
├── OnDeviceTextExtractionEngine.swift    // 演出海报/文本结构化提取 (@Generable)
├── OnDeviceTimetableAdvisorEngine.swift  // 音乐节撞档排期参谋 (@Generable)
└── OnDeviceArtistDiscoveryEngine.swift   // 艺人推荐口味合成 (@Generable)
```

- **可用性协议**：
  - 定义纯协议 `OnDeviceIntelligenceAvailabilityProviding`，在 `#available(iOS 26.0, *)` 下检查 `SystemLanguageModel.default.availability == .available`。
  - 所有 Engine 都提供可注入的协议抽象与纯 Swift 单元测试替身（保证模拟器与 CI 无需真机 Apple Intelligence 权重即可 100% 覆盖测试）。
  - 统一超时与取消处理：每个生成任务支持 `Task.checkCancellation()` 并带 6–8 秒超时保护；超时、拒答（`guardrailViolation`）或不可用时静默回退，不弹出技术报错。

---

## 1. 海报 / 文本本地秒收场（Local-First Show Extraction）

### 目标
把现有的截图 OCR（纯正则）和剪贴板/分享文本解析升级为 **端侧语义理解优先、正则与云端无缝兜底**，提升添加演出的首步成功率，降低云端解析成本。

### 现有接入点
- [OnDeviceShowScreenshotRecognizer.swift](../../apps/ios/BeforeShow/Infrastructure/Vision/OnDeviceShowScreenshotRecognizer.swift)
- [ShowScreenshotRecognitionService.swift](../../apps/ios/BeforeShow/Infrastructure/Parsing/ShowScreenshotRecognitionService.swift)
- [AddShowLinkEntryView.swift](../../apps/ios/BeforeShow/Features/AddShow/AddShowLinkEntryView.swift)（新增粘贴整段微信群/小红书非链接文本的识别分流）

### 数据流
1. **敏感信息前置脱敏**：沿用 `ShowScreenshotRecognitionService.containsSensitiveTicketField(_:)`，在送入 `FoundationModels` 前先剔除订单号、身份证、手机号、取票码、核销码、支付信息。
2. **双路提取与合并**：
   - 已有正则解析器产出 `regexDraft`（日期/时间精确度高、稳定）。
   - 若 Apple 智能可用，`OnDeviceTextExtractionEngine` 通过 `@Generable struct ExtractedShowDraft` 提取：`showName`、`artists: [String]`、`dateISO: String?`、`startTimeHHmm: String?`、`city: String?`、`venueName: String?`、`isDateUnannounced: Bool`。
   - **合并策略（纯函数，单测锁死）**：
     - 显式 `YYYY-MM-DD` 日期以正则结果优先，防止小模型日期幻觉；语义模型补齐正则容易漏掉的演出全称、多艺人阵容、英文/中英混排场馆名和「时间待定」判定。
     - 字段级 `recognizedFields` provenance 严格按实际识别结果标记，回退默认日期绝不标为已识别。
3. **文本直接收场**：
   - 用户在「添加现场」粘贴一段非 URL 的演出宣传文本（如微信群转发/大麦分享文案含演出时间地点但无有效链接）时，不再直接报「请粘贴有效链接」，而是端侧直接抽成 `ShowDraft` 进入编辑确认页。
4. **降级边界**：
   - 未开启 Apple 智能的设备完全走现有 Vision OCR + `ShowScreenshotRecognitionService` 正则解析，体验零回归。

---

## 2. 音乐节撞档排期参谋（Festival Clash Advisor）

### 目标
帮音乐节用户在多舞台撞档时，结合自己的观演历史与预习记录，一键生成一份克制、可执行、可微调的个人排期建议。

### 现有接入点
- Domain：[Timetable.swift](../../apps/ios/BeforeShow/Domain/Timetable/Timetable.swift)（`TimetablePerformance`、`isSelected` 等既有字段）
- UI：[TimetableSheet.swift](../../apps/ios/BeforeShow/Features/Timetable/TimetableSheet.swift) / [TimetableManageView.swift](../../apps/ios/BeforeShow/Features/Timetable/TimetableManageView.swift)
- 权益：[ProFeatureGate.swift](../../apps/ios/BeforeShow/Features/Subscription/ProFeatureGate.swift)

### 模块拆分（`Features/Timetable/`）
- `TimetableClashAnalyzer.swift`（纯 Domain/算法层）：
  - 精确识别同一天内时间区间重叠的演出组（撞档群组），计算换场间隔（同舞台 0 分钟、跨舞台建议预留 10 分钟）。
- `TimetableAdvisorService.swift`：
  - 汇总本地信号：**已看过/高评分艺人**（来自 `Show` 足迹）、**已收藏/高播放预习艺人**（来自 Listening 记录）、**用户已手动勾选的必看场次**（作为硬约束不可被覆盖）。
  - 支持 Apple 智能时，调用 `OnDeviceTimetableAdvisorEngine`（`@Generable`），在**真实撞档候选集内**给出选择建议 + 每组 1 句 20 字内克制理由（例如「还没看过这支乐队现场」「与主舞台留出 15 分钟换场」），并支持拆段建议（如「前 25 分钟看 A → 转场 B」仅作文字提示，不破坏现有单场勾选模型）。
  - 不支持 Apple 智能时，走确定性评分规则兜底（用户已勾必看 > 历史高分/常预习艺人 > 避免同时间重叠），同样输出清晰排期方案。
- `TimetableAdvisorSheet.swift`：
  - 仅在音乐节存在 ≥ 2 个舞台且存在时间重叠时显示轻量入口按钮「排期建议」。
  - 展示推荐清单 + 每场勾选开关，底部单按钮「应用到我的排期」（一次操作完成，关闭后回到时刻表，不接力二次弹窗）。

### 商业化定位
- 全量免费开放，不设 Pro 门控，拉口碑与音乐节场景留存。

---

## 3. 艺人推荐：同场挖宝 + 跨场发现（Grounded Artist Recommendations）

### 目标
在不引入幻觉、不新增 Tab 的前提下，让用户在「音乐节听歌预习」和「看演出空窗期」发现真正对味、且能**当场试听**的下一组艺人。

### 现有复用能力
- 艺人实体校验与头像：[AppleMusicArtistSearchService.swift](../../apps/ios/BeforeShow/Infrastructure/Music/AppleMusicArtistSearchService.swift)
- 30 秒试听：[SongPreviewLookup.swift](../../apps/ios/BeforeShow/Infrastructure/Music/SongPreviewLookup.swift) + 现有 `ListeningRoomCoordinator` 播放管线
- 口味信号来源：本地 `Show` 列表（艺人名、评分 `rating`、是否去过、同行常看）+ `Listening` 播放记录

### 模块拆分
```text
apps/ios/BeforeShow/Domain/Listening/
└── ArtistRecommendation.swift               // 纯值对象：推荐来源、艺人名、理由、已校验曲目预览

apps/ios/BeforeShow/Features/Listening/Recommendations/
├── ArtistTasteProfileBuilder.swift          // 从本地 Show/Listening 提取脱敏口味画像
├── FestivalLineupDiscoveryService.swift     // 场景 A：音乐节同场挖宝（封闭候选集，零幻觉）
├── CrossShowArtistRecommendationService.swift // 场景 B：跨场发现 + iTunes/MusicKit 真实验证
└── ArtistRecommendationStripView.swift      // 克制的紧凑推荐卡片（含 30s 试听 + 添加想看）
```

### 两种推荐场景设计

#### 场景 A：音乐节「同场挖宝」（最高优先级）
- **输入**：当前音乐节真实阵容 − 用户已认识/已看过/已勾选的艺人 = **封闭陌生候选池**。
- **生成**：
  - Apple 智能可用时：`OnDeviceArtistDiscoveryEngine` 从封闭候选池中选出 3 组，附带 1 句结合用户口味的理由（≤ 24 字）。
  - 降级策略：从陌生候选池按 `AppleMusicArtistSearchService` 可校验且有可播放预览曲目的艺人中稳定挑选 3 组，标注客观标签（如「同场不同舞台 · 可直接试听」）。
- **交互**：
  - 挂在音乐节场景下的「听」Tab 顶部轻量条（可收起）。
  - 点击播放按钮直接调用现有播放器试听 30 秒代表作；点击「加入排期」直接同步到时刻表选中态。

#### 场景 B：跨场「下一场值得看的人」
- **输入**：用户至少有 ≥ 2 场已记录演出时激活（新用户空态不硬推）。
- **生成 + 强校验防幻觉**：
  1. Apple 智能可用时：`OnDeviceArtistDiscoveryEngine` 基于本地口味画像输出 6–8 位候选独立/现场艺人 + 1 句入坑理由，严格约束排除用户已看过的艺人。
  2. **硬过滤校验层**：并发通过 `AppleMusicArtistSearchService`（`exactMatchRequired: true`）+ `SongPreviewLookup` 校验；**搜不到真实艺人或拉不到可播放代表曲的一律丢弃**，最终只展示 3–5 位「有真实头像 + 可当场试听 30 秒」的艺人。
  3. 缓存策略：按「用户艺人集合哈希 + 7 天 TTL」本地缓存，支持手动点「换一批」刷新。
- **交互**：
  - 落位在「足迹 → 艺人星图」（[FootprintConstellationView.swift](../../apps/ios/BeforeShow/Features/Footprints/FootprintConstellationView.swift)）底部或「听」Tab 空窗期卡片，不破坏原有布局。
  - 点击试听 30 秒代表曲；点击「记一场」直接拉起 `AddShowFlowView` 并预填该艺人名。
- **降级策略**：
  - 未开启 Apple 智能的设备：暂不硬凑跨场瞎猜列表（避免拉低质感），仅在有音乐节时提供场景 A「同场挖宝」，保持宁缺毋滥。

---

## 4. Siri & Spotlight 系统语义直达（`AppIntents` + `CoreSpotlight`）

### 目标
全机型可用（不依赖 Apple 智能地区限制），把 BeforeShow 的核心观演数据接入 iOS 系统级入口，同时大幅提升 App Store 编辑推荐概率。

### 模块拆分（`apps/ios/BeforeShow/App/Intents/`）
```text
apps/ios/BeforeShow/App/Intents/
├── ShowAppEntity.swift                 // AppEntity + EntityStringQuery（匹配演出名/艺人/城市/场馆）
├── NextShowCountdownIntent.swift       // 「开场前，我下一场演出还有几天？」（返回对话摘要 + Snippet View）
├── OpenShowIntent.swift                // 打开指定演出详情页
├── PlayShowWarmupIntent.swift          // 开始播放下一场演出的预习歌单
├── BeforeShowShortcutsProvider.swift   // AppShortcutsProvider（注册中英文短语）
└── ShowSpotlightIndexer.swift          // CoreSpotlight 索引同步（新增/编辑/删除 Show 时增量更新）
```

### 关键细节
- **数据读取**：Intent 复用现有 `ModelContainerFactory` 只读访问 SwiftData，不重复初始化 PostHog / RevenueCat。
- **Spotlight 索引内容**：
  - `title`：演出名
  - `contentDescription`：日期 · 城市 · 场馆 · 艺人阵容 · 用户散场一句话（仅本地设备索引，不离端）
  - `keywords`：艺人列表、城市、场馆、年份
  - 点击 Spotlight 结果通过 `NSUserActivity` (`CSSearchableItemActionType`) 路由到对应演出详情页，复用现有 `RootView` 路由机制，不在 `RootView.swift` 新增业务逻辑。
- **Siri 短语**（中英文全配，放进 `AppShortcuts.xcstrings` 或 `Localizable.xcstrings`）：
  - 「用开场前看下一场倒计时」/ "Check my next show countdown in BeforeShow"
  - 「用开场前听下一场预习歌单」/ "Play my next show warmup in BeforeShow"

---

## 5. 分阶段交付计划与验收标准

按风险从低到高、每阶段独立可合入可测拆为 4 个 PR/里程碑：

| 阶段 | 交付内容 | 核心验收标准 |
|---|---|---|
| **Phase 1** | 公共 `Infrastructure/Intelligence/` + **模块 4（Siri & Spotlight）** | 真机/模拟器 Spotlight 可搜到已保存演出并直达详情；Siri / Shortcuts 可查询下一场倒计时与拉起预习；单元测试覆盖 Entity 查询与索引生成 |
| **Phase 2** | **模块 1（海报 / 文本本地秒收场）** | 粘贴非链接宣传文案与导入海报截图均走「脱敏 → 本地语义提取 → 正则合并」；敏感票务字段 100% 剔除；不支持 Apple 智能设备零回归 |
| **Phase 3** | **模块 2（音乐节撞档排期参谋）** | 纯函数单测锁死冲突识别与硬约束（用户已勾必看不可被覆盖）；端侧生成 + 规则兜底双通路可运行；应用排期一次完成无弹窗接力 |
| **Phase 4** | **模块 3（艺人推荐：同场挖宝 + 跨场发现）** | 场景 A 严格锁定真实阵容池；场景 B 所有展示艺人均通过 `AppleMusicArtistSearchService` + `SongPreviewLookup` 校验可试听；三语 `xcstrings` 完整 + `check_architecture.py` 通过 |

---

## 6. 已确认决策

1. **排期参谋**：全量免费开放拉口碑。
2. **版本号**：直接升至 `MARKETING_VERSION = 1.2.0`（Build `116`）开始 1.2.0 开发。

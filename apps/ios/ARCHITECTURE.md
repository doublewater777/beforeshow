# BeforeShow iOS Architecture

目标不是为了“分文件夹”而分层，而是让新增功能有唯一归属，避免继续把状态、路由、业务规则、媒体 I/O 和 SwiftUI 视图堆进同一个文件。

## 目标目录

新增代码按下面的归属放置。

```text
BeforeShow/
├── App/
│   ├── App bootstrap / lifecycle
│   ├── Root routing
│   └── Deep links
├── Domain/
│   ├── Show
│   ├── Time / lifecycle policies
│   └── Pure domain values
├── Features/
│   ├── AddShow/
│   ├── Companion/
│   ├── CurrentShow/
│   ├── Footprints/
│   ├── Listening/
│   ├── Memory/
│   ├── Onboarding/
│   ├── PlaylistExport/
│   ├── Settings/
│   ├── ShowRecords/
│   ├── Shows/
│   ├── Subscription/
│   └── Timetable/
├── Infrastructure/
│   ├── Analytics/
│   ├── Calendar/
│   ├── Cloud/
│   ├── LiveActivity/
│   ├── Maps/
│   ├── Media/
│   ├── Music/
│   ├── Notifications/
│   ├── Observation/
│   ├── Parsing/
│   ├── Persistence/
│   ├── Photos/
│   ├── Places/
│   ├── Recommendations/
│   ├── Region/
│   ├── Video/
│   ├── Vision/
│   ├── Weather/
│   └── Widgets/
├── UI/
│   ├── DesignSystem/
│   └── SystemPresentation/
├── Resources/
└── Supporting/
```

`Shared/` 只放 App 与 Widget 都需要的代码。不能因为“不知道放哪”就放进 `Shared/`。

## 依赖方向

依赖只能大体沿下面方向流动：

```text
App -> Features -> Domain
App -> Infrastructure
Features -> Infrastructure
Features -> UI
Infrastructure -> Domain
Widget -> Shared
App -> Shared
```

禁止：

- `Domain` import SwiftUI / UIKit / Photos / RevenueCat / PostHog。
- `Infrastructure` 持有具体 feature View 或导航状态。
- `RootView` 实现 feature 级 UI、媒体 I/O 或业务 mutation。
- 一个 Feature 为了复用直接读取另一个 Feature 的私有状态；跨 feature 行为应通过 Domain 值、Coordinator 或窄接口连接。

## 文件职责

### App

只负责组装依赖、scene lifecycle、tab/root navigation、deep-link dispatch。`RootView` 应最终只看见“当前现场 feature”和“足迹 feature”的公开入口。

### Domain

只负责持久化实体、纯值对象、校验、状态转换和无 UI 的 policy。SwiftData model 不负责生成页面文案或控制 sheet/navigation。

### Features

一个 feature 自己拥有：

- SwiftUI views
- presentation state
- feature coordinator / use-case orchestration
- 只服务该 feature 的 formatter/policy

如果一个类型只有一个 feature 使用，不要提前放到全局 `UI` 或 `Shared`。

`Footprints` 的 archive 计算、城市映射、封面解析、可见性策略和艺人媒体回写分别保持独立 owner；不要重新聚合成单个 archive helper 大文件。

`Companion` 只做本地同行名字的编辑与按人历史（ADR 0048）；名字的领域操作与统计口径在 `Domain/Shows/ShowCompanions.swift`。旧邀请链接只由 `LegacyCompanionInvite` 解码和路由，不再新增邀请能力。

`Subscription` 的 offer 路由、产品目录、entitlement 编解码、store contract、Mock、RevenueCat 适配、免费容量纯 policy、月度基准持久化/协调和限额文案分别保持独立 owner；不要重新聚合成 `ProSubscription.swift`。

`ProPaywallView` 只拥有商品加载、购买/恢复、方案选择和 winback 开关等流程状态；页面 chrome、方案卡渲染、winback 视觉和默认 Store 构造保持独立 owner。

`Settings` 的入口目录、会员摘要、通知状态文案、版本信息、反馈构造和本地数据盘点分别保持独立 owner；跨 Feature 使用的媒体清理 retry journal 属于 `Infrastructure/Media`，不能寄存在 Settings support 聚合文件。

### Infrastructure

负责文件系统、CloudKit、WeatherKit、通知、网络、系统权限、分析等副作用。尽量暴露窄接口，不让 View 直接拼接多个底层 store 的事务。

## 防止再次变乱的规则

1. **新增 Swift 文件不得继续放在 `BeforeShow/` 根目录。** 新 feature 默认放 `Features/<Feature>/`；只有真正跨 feature 的代码才进入 App/Domain/Infrastructure/UI。
2. **大文件只能缩，不能自然生长。** `scripts/check_architecture.py` 对所有 Swift 文件设上限（源码 600 行、测试 1000 行）；已超限的文件钉在当前行数，只能缩，缩了要同步下调。
3. **新文件尽量 < 400 行。** 接近上限时先检查是否混入多个职责，不要机械拆小组件。
4. **一个页面可以有多个 View 文件，但业务状态只能有一个明确 owner。** 不通过多个 `@State`/singleton 拼出隐式 coordinator。
5. **修改超限大文件时采用“顺手搬出本次涉及的完整职责”，不要做全仓库大爆炸重构。** 行为先由测试锁住，再移动。
6. **新增源文件后运行 `xcodegen generate` 并提交生成后的 `BeforeShow.xcodeproj`。** `project.yml` 是项目结构真源，不能只手改 pbxproj。

## Review checklist

每个新增功能在 review 时先回答：

- 它属于哪个 feature/domain/infrastructure？
- 状态 owner 是谁？
- View 是否直接做了持久化、文件、网络或系统服务编排？
- 是否为了方便又把代码加进已超限的大文件？
- 是否真的需要跨 feature 复用，还是只是两个页面长得像？

如果这五个问题说不清，先确定边界再写代码。

import AppIntents
import Foundation

/// Siri / 快捷指令：不打开 App 即可查询下一场演出倒计时。
struct NextShowCountdownIntent: AppIntent {
    static let title: LocalizedStringResource = "下一场演出倒计时"
    static let description = IntentDescription("查看距离下一场音乐现场还剩几天。")
    static let openAppWhenRun = false

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let next = await ShowIntentStoreReader.loadNextUpcomingShow()
        let text = ShowIntentStoreReader.countdownDialog(for: next)
        return .result(dialog: IntentDialog(stringLiteral: text))
    }
}

/// Siri / 快捷指令：直达某一场已保存的现场（未开演进当前，已散场进足迹详情）。
struct OpenShowIntent: AppIntent {
    static let title: LocalizedStringResource = "打开指定现场"
    static let description = IntentDescription("在开场前中打开你记录的某一场演出。")
    static let openAppWhenRun = true

    @Parameter(title: "现场")
    var show: ShowAppEntity

    func perform() async throws -> some IntentResult {
        await MainActor.run {
            let destination: NotificationDeepLink.Destination = show.isHistorical ? .footprint : .home
            NotificationDeepLinkRouter.shared.route(
                to: NotificationDeepLink(showID: show.id, destination: destination)
            )
        }
        return .result()
    }
}

/// Siri / 快捷指令：直接切换到「听」页并开始播放下一场演出的预习歌单。
struct PlayNextShowWarmupIntent: AppIntent {
    static let title: LocalizedStringResource = "播放下一场预习歌单"
    static let description = IntentDescription("打开开场前并播放下一场演出的预习曲目。")
    static let openAppWhenRun = true

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let next = await ShowIntentStoreReader.loadNextUpcomingShow()
        await MainActor.run {
            var link = NotificationDeepLink(
                showID: next?.id ?? UUID(),
                destination: .listen
            )
            link.requestsPlayback = true
            NotificationDeepLinkRouter.shared.route(to: link)
        }
        let dialog: String
        if let next {
            dialog = BSLocalization.format("正在为你准备「%@」的现场预习。", next.name)
        } else {
            dialog = BSLocalization.text("已打开现场预习。")
        }
        return .result(dialog: IntentDialog(stringLiteral: dialog))
    }
}

struct BeforeShowShortcutsProvider: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: NextShowCountdownIntent(),
            phrases: [
                "用\(.applicationName)看下一场倒计时",
                "\(.applicationName)下一场还有几天",
                "Check my next show in \(.applicationName)"
            ],
            shortTitle: "下一场倒计时",
            systemImageName: "sparkles"
        )
        AppShortcut(
            intent: PlayNextShowWarmupIntent(),
            phrases: [
                "用\(.applicationName)听预习歌单",
                "\(.applicationName)播放下一场预习",
                "Play warmup in \(.applicationName)"
            ],
            shortTitle: "播放现场预习",
            systemImageName: "opticaldisc"
        )
    }
}

import SwiftData
import SwiftUI
import UIKit
import UniformTypeIdentifiers

#if DEBUG
@MainActor
enum DebugSampleShowSeeder {
    static func seedIfRequested(in modelContext: ModelContext) {
        if ProcessInfo.processInfo.arguments.contains("--seed-app-store-screenshots") {
            seedAppStoreScreenshots(in: modelContext)
            return
        }
        if ProcessInfo.processInfo.arguments.contains("--seed-no-cover") {
            seedUpcomingNear(in: modelContext, offset: 42 * 60 + 17, withCover: false)
            return
        }
    }

    /// App Store 截屏演示包：当前「夜航」+ 两场未来现场 + 记忆碎片。
    /// 封面用自有 `default_cover`，避免真实艺人海报版权风险。
    /// Upsert by name — 不要删掉当前现场，否则已打开的 sheet 会绑到被 cascade 清掉的旧对象。
    static func seedAppStoreScreenshots(in modelContext: ModelContext) {
        let coverURL = installDefaultCoverURL() ?? ""
        let primary = appStorePrimaryDraft(coverURL: coverURL)
        let now = Date()
        let secondaryDrafts: [ShowDraft] = [
            ShowDraft(
                name: "潮汐 Livehouse · 杭州站",
                date: now.addingTimeInterval(18 * 86_400),
                startTime: appStoreWallTime(on: now.addingTimeInterval(18 * 86_400)),
                city: "杭州",
                venueName: "酒球会",
                artists: [ArtistSlot(name: "潮汐", avatarURL: nil)],
                coverImageURL: coverURL,
                source: .manual
            ),
            ShowDraft(
                name: "山海音乐节 · 成都",
                date: now.addingTimeInterval(42 * 86_400),
                startTime: appStoreWallTime(on: now.addingTimeInterval(42 * 86_400)),
                city: "成都",
                venueName: "露天音乐公园",
                artists: [ArtistSlot(name: "山海", avatarURL: nil)],
                coverImageURL: coverURL,
                source: .manual
            )
        ]
        // 足迹页需要已结束现场；全部虚构，避免真实艺人海报/名称风险。
        let endedDrafts: [(ShowDraft, TimeInterval, Int?)] = [
            (
                ShowDraft(
                    name: "南风 Live · 厦门站",
                    date: now.addingTimeInterval(-40 * 86_400),
                    startTime: appStoreWallTime(on: now.addingTimeInterval(-40 * 86_400)),
                    city: "厦门",
                    venueName: "岸边音乐空间",
                    artists: [ArtistSlot(name: "南风", avatarURL: nil)],
                    coverImageURL: coverURL,
                    source: .manual
                ),
                2.5 * 3_600,
                5
            ),
            (
                ShowDraft(
                    name: "极光音乐节 · 昆明",
                    date: now.addingTimeInterval(-120 * 86_400),
                    startTime: appStoreWallTime(on: now.addingTimeInterval(-120 * 86_400)),
                    city: "昆明",
                    venueName: "滇池草坪",
                    artists: [
                        ArtistSlot(name: "极光", avatarURL: nil),
                        ArtistSlot(name: "夜航", avatarURL: nil)
                    ],
                    coverImageURL: coverURL,
                    source: .manual
                ),
                5 * 3_600,
                4
            ),
            (
                ShowDraft(
                    name: "回声巡演 · 南京站",
                    date: now.addingTimeInterval(-220 * 86_400),
                    startTime: appStoreWallTime(on: now.addingTimeInterval(-220 * 86_400)),
                    city: "南京",
                    venueName: "奥体中心体育馆",
                    artists: [ArtistSlot(name: "回声", avatarURL: nil)],
                    coverImageURL: coverURL,
                    source: .manual
                ),
                2.5 * 3_600,
                5
            ),
            (
                ShowDraft(
                    name: "潮汐 Livehouse · 上海站",
                    date: now.addingTimeInterval(-300 * 86_400),
                    startTime: appStoreWallTime(on: now.addingTimeInterval(-300 * 86_400)),
                    city: "上海",
                    venueName: "育音堂",
                    artists: [ArtistSlot(name: "潮汐", avatarURL: nil)],
                    coverImageURL: coverURL,
                    source: .manual
                ),
                2 * 3_600,
                3
            )
        ]

        do {
            let existingShows = try modelContext.fetch(FetchDescriptor<Show>())
            let keepNames = Set(
                [primary.name]
                    + secondaryDrafts.map(\.name)
                    + endedDrafts.map(\.0.name)
            )

            let current: Show
            if let existing = existingShows.first(where: { $0.name == primary.name }) {
                try existing.apply(primary)
                existing.markScheduled()
                existing.clearEnded()
                current = existing
            } else {
                current = try primary.makeShow()
                modelContext.insert(current)
            }

            for draft in secondaryDrafts {
                if let existing = existingShows.first(where: { $0.name == draft.name }) {
                    try existing.apply(draft)
                    existing.markScheduled()
                    existing.clearEnded()
                } else {
                    modelContext.insert(try draft.makeShow())
                }
            }

            for (draft, duration, rating) in endedDrafts {
                let show: Show
                if let existing = existingShows.first(where: { $0.name == draft.name }) {
                    try existing.apply(draft)
                    show = existing
                } else {
                    show = try draft.makeShow()
                    modelContext.insert(show)
                }
                let endAt = (draft.startTime ?? draft.date).addingTimeInterval(duration)
                show.markEnded(at: endAt)
                if let rating {
                    try? show.setClosingRitual(rating: rating, note: nil)
                }
            }

            for show in existingShows where !keepNames.contains(show.name) {
                modelContext.delete(show)
            }

            let selections = try modelContext.fetch(FetchDescriptor<CurrentShowSelection>())
            if let selection = selections.first {
                selection.select(showID: current.id)
            } else {
                modelContext.insert(CurrentShowSelection(selectedShowID: current.id))
            }

            // 截屏包每次刷新记忆，保证带上图片素材（upsert 场景下旧纯文字碎片会被替换）。
            for fragment in current.memoryFragments {
                modelContext.delete(fragment)
            }
            try seedAppStoreMemoryFragments(for: current, now: now, in: modelContext)

            try modelContext.save()
        } catch {
            assertionFailure("Failed to seed app store screenshots: \(error)")
        }
    }

    private static func seedAppStoreMemoryFragments(
        for show: Show,
        now: Date,
        in modelContext: ModelContext
    ) throws {
        let before = try MemoryFragment(
            showID: show.id,
            text: "候场的风有点凉，票根捏在手里才觉得真的要开始了。",
            createdAt: now.addingTimeInterval(-3 * 86_400),
            phase: .before
        )
        before.show = show
        try attachDefaultCoverPhoto(to: before, showID: show.id)
        modelContext.insert(before)

        let live = try MemoryFragment(
            showID: show.id,
            text: "灯暗下来的一刻，整个场馆都安静了。",
            createdAt: now.addingTimeInterval(-2 * 86_400),
            phase: .live
        )
        live.show = show
        try attachDefaultCoverPhoto(to: live, showID: show.id)
        modelContext.insert(live)

        let after = try MemoryFragment(
            showID: show.id,
            text: "散场后还不想离开，想把这一晚多留一会儿。",
            createdAt: now.addingTimeInterval(-86_400),
            phase: .after
        )
        after.show = show
        try attachDefaultCoverPhoto(to: after, showID: show.id)
        modelContext.insert(after)
    }

    private static func attachDefaultCoverPhoto(to fragment: MemoryFragment, showID: UUID) throws {
        guard let image = UIImage(named: "default_cover"),
              let data = image.jpegData(compressionQuality: 0.88) else { return }
        let mediaID = UUID()
        let directory = "\(showID.uuidString)/\(fragment.id.uuidString)"
        let relativePath = "\(directory)/\(mediaID.uuidString).jpg"
        let thumbnailPath = "\(directory)/\(mediaID.uuidString)-thumbnail.jpg"
        let location = MemoryMediaLocation.applicationSupport()
        let originalURL = location.url(for: relativePath)
        try FileManager.default.createDirectory(
            at: originalURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try data.write(to: originalURL, options: .atomic)
        try data.write(to: location.url(for: thumbnailPath), options: .atomic)
        try fragment.appendMedia(MemoryMediaItem(
            id: mediaID,
            kind: .photo,
            relativePath: relativePath,
            thumbnailRelativePath: thumbnailPath,
            contentTypeIdentifier: UTType.jpeg.identifier,
            videoDuration: nil,
            sortOrder: 0
        ))
    }

    private static func appStorePrimaryDraft(coverURL: String) -> ShowDraft {
        let start = appStorePrimaryStartDate()
        return ShowDraft(
            name: "草东没有派对 · 如常",
            date: start,
            startTime: start,
            city: "杭州",
            venueName: "杭州奥体中心体育馆",
            artists: [ArtistSlot(name: "草东没有派对", avatarURL: nil)],
            coverImageURL: coverURL,
            source: .link,
            recognizedFields: [.name, .date, .startTime, .city, .venueName, .artist]
        )
    }

    private static func appStorePrimaryStartDate() -> Date {
        appStoreWallTime(on: Date().addingTimeInterval(56 * 86_400))
    }

    private static func appStoreWallTime(on day: Date) -> Date {
        var calendar = Calendar.current
        calendar.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        let parts = calendar.dateComponents([.year, .month, .day], from: day)
        return calendar.date(
            from: DateComponents(
                year: parts.year,
                month: parts.month,
                day: parts.day,
                hour: 19,
                minute: 30
            )
        ) ?? day
    }

    private static func installDefaultCoverURL() -> String? {
        guard let image = UIImage(named: "default_cover"),
              let data = image.jpegData(compressionQuality: 0.92) else {
            return nil
        }
        do {
            let fileName = "app-store-yehang-cover.jpg"
            try data.write(to: try ShowCoverLocalImageStore.directory().appendingPathComponent(fileName), options: .atomic)
            return ShowCoverReference.stored(fileName: fileName)
        } catch {
            return nil
        }
    }

    private static func seedUpcomingNear(in modelContext: ModelContext, offset: TimeInterval = 3 * 3_600 + 21 * 60 + 18, withCover: Bool = true) {
        let name = "夏夜音乐会"
        let now = Date()
        let start = now.addingTimeInterval(offset)
        let draft = ShowDraft(
            name: name,
            date: start,
            startTime: start,
            city: "南京",
            venueName: "南京奥体中心体育场",
            artists: [ArtistSlot(name: "夏夜乐队", avatarURL: nil)],
            coverImageURL: withCover ? "https://images.unsplash.com/photo-1470229722913-7c0e2dbbafd3?auto=format&fit=crop&w=1200&q=85" : "",
            source: .manual
        )
        do {
            let existingShows = try modelContext.fetch(FetchDescriptor<Show>())
            let show: Show
            if let existing = existingShows.first(where: { $0.name == name }) {
                try existing.apply(draft)
                existing.markScheduled()
                existing.clearEnded()
                show = existing
            } else {
                show = try draft.makeShow()
                modelContext.insert(show)
            }
            let selections = try modelContext.fetch(FetchDescriptor<CurrentShowSelection>())
            if let selection = selections.first {
                selection.select(showID: show.id)
            } else {
                modelContext.insert(CurrentShowSelection(selectedShowID: show.id))
            }
            try modelContext.save()
        } catch {
            assertionFailure("Failed to seed upcoming-near sample: \(error)")
        }
    }
}
#endif

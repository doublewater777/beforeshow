import AppIntents
import Foundation
import SwiftData

/// Siri / Shortcuts / 系统语义入口的演出实体。
struct ShowAppEntity: AppEntity, Identifiable, Equatable, Sendable {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "现场")
    static let defaultQuery = ShowAppEntityQuery()

    let id: UUID
    let name: String
    let city: String?
    let venueName: String?
    let artistsSummary: String
    let date: Date
    let isHistorical: Bool

    var displayRepresentation: DisplayRepresentation {
        let subtitleParts = [formattedDate, city, venueName]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        return DisplayRepresentation(
            title: LocalizedStringResource(stringLiteral: name),
            subtitle: subtitleParts.isEmpty
                ? nil
                : LocalizedStringResource(stringLiteral: subtitleParts.joined(separator: " · "))
        )
    }

    private var formattedDate: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy.MM.dd"
        return formatter.string(from: date)
    }

    init(
        id: UUID,
        name: String,
        city: String?,
        venueName: String?,
        artistsSummary: String,
        date: Date,
        isHistorical: Bool
    ) {
        self.id = id
        self.name = name
        self.city = city
        self.venueName = venueName
        self.artistsSummary = artistsSummary
        self.date = date
        self.isHistorical = isHistorical
    }

    init(show: Show) {
        self.id = show.id
        self.name = show.name
        self.city = show.city
        self.venueName = show.venueName
        self.artistsSummary = show.artistNames.joined(separator: " / ")
        self.date = show.postponedDate ?? show.date
        self.isHistorical = show.endedAt != nil || show.wasAddedAsHistorical == true
    }

    func matches(query: String) -> Bool {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !needle.isEmpty else { return true }
        let haystack = [name, city ?? "", venueName ?? "", artistsSummary]
            .joined(separator: " ")
            .lowercased()
        return haystack.contains(needle)
    }
}

struct ShowAppEntityQuery: EntityStringQuery {
    func entities(for identifiers: [UUID]) async throws -> [ShowAppEntity] {
        let idSet = Set(identifiers)
        return await ShowIntentStoreReader.loadAllEntities()
            .filter { idSet.contains($0.id) }
    }

    func entities(matching string: String) async throws -> [ShowAppEntity] {
        await ShowIntentStoreReader.loadAllEntities()
            .filter { $0.matches(query: string) }
    }

    func suggestedEntities() async throws -> [ShowAppEntity] {
        Array(await ShowIntentStoreReader.loadAllEntities().prefix(10))
    }
}

/// 仅供 AppIntents 后台只读查询 SwiftData，不初始化分析或订阅 SDK。
/// App 运行期间复用主进程共享容器，冷启动时才按需打开。
enum ShowIntentStoreReader {
    @MainActor
    private static var sharedContainer: ModelContainer?

    @MainActor
    static func configure(with container: ModelContainer) {
        sharedContainer = container
    }

    @MainActor
    private static func activeContainer() -> ModelContainer? {
        if let sharedContainer { return sharedContainer }
        return try? ModelContainerFactory.make()
    }

    @MainActor
    static func loadAllEntities() -> [ShowAppEntity] {
        guard let container = activeContainer() else { return [] }
        let context = ModelContext(container)
        let descriptor = FetchDescriptor<Show>(sortBy: [SortDescriptor(\Show.date, order: .forward)])
        let shows = (try? context.fetch(descriptor)) ?? []
        return shows.map(ShowAppEntity.init(show:))
    }

    @MainActor
    static func loadNextUpcomingShow(referenceDate: Date = Date()) -> ShowAppEntity? {
        guard let container = activeContainer() else { return nil }
        let context = ModelContext(container)
        let descriptor = FetchDescriptor<Show>(sortBy: [SortDescriptor(\Show.startTime, order: .forward)])
        let shows = (try? context.fetch(descriptor)) ?? []
        return Self.selectNextUpcomingShow(from: shows, referenceDate: referenceDate)
    }

    static func selectNextUpcomingShow(
        from shows: [Show],
        referenceDate: Date = Date()
    ) -> ShowAppEntity? {
        let upcoming = shows.filter { show in
            guard show.endedAt == nil, show.wasAddedAsHistorical != true else { return false }
            let effectiveDate = show.postponedDate ?? show.startTime
            return effectiveDate >= referenceDate
        }
        .sorted { ($0.postponedDate ?? $0.startTime) < ($1.postponedDate ?? $1.startTime) }
        return upcoming.first.map(ShowAppEntity.init(show:))
    }

    static func countdownDialog(
        for entity: ShowAppEntity?,
        referenceDate: Date = Date(),
        calendar: Calendar = .current
    ) -> String {
        guard let entity else {
            return BSLocalization.text("还没有即将到来的现场，打开开场前添加下一场吧。")
        }
        let startDay = calendar.startOfDay(for: referenceDate)
        let showDay = calendar.startOfDay(for: entity.date)
        let days = calendar.dateComponents([.day], from: startDay, to: showDay).day ?? 0
        if days <= 0 {
            return BSLocalization.format("今天就是「%@」，祝你现场尽兴。", entity.name)
        }
        return BSLocalization.format("距离「%@」还有 %lld 天。", entity.name, days)
    }
}

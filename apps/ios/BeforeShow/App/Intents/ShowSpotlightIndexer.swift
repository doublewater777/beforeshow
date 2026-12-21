import CoreSpotlight
import Foundation
import UniformTypeIdentifiers

/// 将用户本地保存的现场同步到系统 CoreSpotlight（全端侧，不离端）。
/// 点击系统搜索结果后通过 `CSSearchableItemActionType` 路由回对应现场。
enum ShowSpotlightIndexer {
    static let domainIdentifier = "com.doublewaterapps.beforeshow.shows"
    private static let identifierPrefix = "beforeshow.show."

    static func uniqueIdentifier(for showID: UUID) -> String {
        "\(identifierPrefix)\(showID.uuidString)"
    }

    static func showID(from uniqueIdentifier: String) -> UUID? {
        guard uniqueIdentifier.hasPrefix(identifierPrefix) else { return nil }
        let raw = String(uniqueIdentifier.dropFirst(identifierPrefix.count))
        return UUID(uuidString: raw)
    }

    static func showID(from userActivity: NSUserActivity) -> UUID? {
        guard userActivity.activityType == CSSearchableItemActionType,
              let identifier = userActivity.userInfo?[CSSearchableItemActivityIdentifier] as? String else {
            return nil
        }
        return showID(from: identifier)
    }

    private struct IndexableShowSnapshot: Sendable {
        let id: UUID
        let name: String
        let effectiveDate: Date
        let originalDate: Date
        let city: String?
        let venueName: String?
        let artistNames: [String]
        let closingNote: String?

        init(show: Show) {
            self.id = show.id
            self.name = show.name
            self.effectiveDate = show.postponedDate ?? show.date
            self.originalDate = show.date
            self.city = show.city
            self.venueName = show.venueName
            self.artistNames = show.artistNames
            self.closingNote = show.closingNote
        }
    }

    static func searchableItem(for show: Show, calendar: Calendar = .current) -> CSSearchableItem {
        searchableItem(from: IndexableShowSnapshot(show: show), calendar: calendar)
    }

    private static func searchableItem(
        from snapshot: IndexableShowSnapshot,
        calendar: Calendar = .current
    ) -> CSSearchableItem {
        let attributes = CSSearchableItemAttributeSet(contentType: .content)
        attributes.title = snapshot.name

        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.dateFormat = "yyyy.MM.dd"
        let dateText = formatter.string(from: snapshot.effectiveDate)

        var descriptionParts: [String] = [dateText]
        if let city = snapshot.city?.trimmingCharacters(in: .whitespacesAndNewlines), !city.isEmpty {
            descriptionParts.append(city)
        }
        if let venue = snapshot.venueName?.trimmingCharacters(in: .whitespacesAndNewlines), !venue.isEmpty {
            descriptionParts.append(venue)
        }
        if !snapshot.artistNames.isEmpty {
            descriptionParts.append(snapshot.artistNames.prefix(6).joined(separator: " / "))
        }
        if let note = snapshot.closingNote?.trimmingCharacters(in: .whitespacesAndNewlines), !note.isEmpty {
            descriptionParts.append(note)
        }
        attributes.contentDescription = descriptionParts.joined(separator: " · ")

        let yearText = String(calendar.component(.year, from: snapshot.originalDate))
        var keywords = snapshot.artistNames
        if let city = snapshot.city, !city.isEmpty { keywords.append(city) }
        if let venue = snapshot.venueName, !venue.isEmpty { keywords.append(venue) }
        keywords.append(yearText)
        attributes.keywords = keywords

        return CSSearchableItem(
            uniqueIdentifier: uniqueIdentifier(for: snapshot.id),
            domainIdentifier: domainIdentifier,
            attributeSet: attributes
        )
    }

    static func sync(shows: [Show]) {
        let snapshots = shows.map(IndexableShowSnapshot.init(show:))
        Task(priority: .utility) {
            await SpotlightSyncCoordinator.shared.enqueue(snapshots: snapshots)
        }
    }

    /// 串行化并合并连续的 Spotlight 索引同步，防止并发删除与写入竞态导致索引被清空。
    private actor SpotlightSyncCoordinator {
        static let shared = SpotlightSyncCoordinator()

        private var latestSnapshots: [IndexableShowSnapshot]?
        private var isRunning = false

        func enqueue(snapshots: [IndexableShowSnapshot]) async {
            latestSnapshots = snapshots
            guard !isRunning else { return }
            isRunning = true
            defer { isRunning = false }

            while let batch = latestSnapshots {
                latestSnapshots = nil
                let items = batch.map { ShowSpotlightIndexer.searchableItem(from: $0) }
                let index = CSSearchableIndex.default()
                try? await index.deleteSearchableItems(withDomainIdentifiers: [ShowSpotlightIndexer.domainIdentifier])
                if !items.isEmpty {
                    try? await index.indexSearchableItems(items)
                }
            }
        }
    }
}

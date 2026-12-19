import Foundation

struct FootprintCompanionIdentity: Equatable {
    let name: String
    let ordinal: Int
}

struct FootprintDetailIdentity: Equatable {
    let showOrdinal: Int
    let cityOrdinal: Int?
    let companions: [FootprintCompanionIdentity]

    var companionName: String? {
        if companions.count == 1 { return companions[0].name }
        return CompanionNameList.joined(companions.map(\.name))
    }

    var companionOrdinal: Int? {
        companions.count == 1 ? companions[0].ordinal : nil
    }
}

@MainActor
enum FootprintDetailIdentityBuilder {
    static func make(
        show: Show,
        archive: FootprintArchiveSnapshot,
        calendar: Calendar = .current
    ) -> FootprintDetailIdentity {
        let orderedShows = FootprintArchiveRankingBuilder.chronological(archive.shows, calendar: calendar)
        let showOrdinal = orderedShows.firstIndex { $0.id == show.id }.map { $0 + 1 } ?? 1

        let city = FootprintTextNormalizer.nonEmptyTrimmed(show.city)
        let cityShows = city.map { city in
            orderedShows.filter { FootprintTextNormalizer.nonEmptyTrimmed($0.city) == city }
        } ?? []
        let cityOrdinal = cityShows.firstIndex { $0.id == show.id }.map { $0 + 1 }

        // Archive shows are already footprints, so this is `CompanionHistory`'s rule.
        let companions = show.companionNames.compactMap { name -> FootprintCompanionIdentity? in
            let companionShows = orderedShows.filter { $0.companionNames.contains(name) }
            guard let index = companionShows.firstIndex(where: { $0.id == show.id }) else {
                return nil
            }
            return FootprintCompanionIdentity(name: name, ordinal: index + 1)
        }

        return FootprintDetailIdentity(
            showOrdinal: showOrdinal,
            cityOrdinal: cityOrdinal,
            companions: companions
        )
    }
}

enum FootprintTextNormalizer {
    static func nonEmptyTrimmed(_ value: String?) -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

enum FootprintAccessibilityPolicy {
    static func memoryLabel(
        ordinal: Int,
        kind: String,
        recordedAt: Date,
        text: String? = nil,
        timeZone: TimeZone = .current
    ) -> String {
        let kindAndTime = BSLocalization.format("第 %lld 条，%@，%@", ordinal, kind, BSDateFormat.clock(recordedAt, timeZone: timeZone))
        if let summary = summary(from: text) {
            return BSLocalization.format("打开记忆碎片，%@，内容：%@", kindAndTime, summary)
        }
        return BSLocalization.format("打开记忆碎片，%@", kindAndTime)
    }

    private static func summary(from text: String?) -> String? {
        guard let text = FootprintTextNormalizer.nonEmptyTrimmed(text) else { return nil }
        let summary = String(text.prefix(24))
        return summary.count < text.count ? "\(summary)…" : summary
    }
}

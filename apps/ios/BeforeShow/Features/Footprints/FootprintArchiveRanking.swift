import Foundation

struct FootprintYearActivity: Identifiable, Equatable {
    let year: Int
    let totalShows: Int
    let totalDurationMinutes: Int

    var id: Int { year }
}

struct FootprintCityArchiveItem: Identifiable, Equatable, Hashable {
    let name: String
    let count: Int
    let showIDs: [UUID]

    var id: String { name }
    var firstShowID: UUID? { showIDs.first }
}

struct FootprintVenueArchiveItem: Identifiable, Equatable, Hashable {
    let name: String
    let count: Int
    let cities: [String]
    let showIDs: [UUID]
    let latestShowDate: Date

    var id: String {
        let city = cities.sorted { $0.localizedStandardCompare($1) == .orderedAscending }.joined(separator: ",")
        return city.isEmpty ? name : "\(city)|\(name)"
    }
    var isRevisited: Bool { count > 1 }
    var rankItem: FootprintRankItem { FootprintRankItem(name: name, count: count, id: id) }
}

@MainActor
extension FootprintArchiveSnapshot {
    var cityArchiveItems: [FootprintCityArchiveItem] {
        FootprintArchiveRankingBuilder.cities(in: shows)
    }

    var venueArchiveItems: [FootprintVenueArchiveItem] {
        FootprintArchiveRankingBuilder.venues(in: shows)
    }

    var allYearActivities: [FootprintYearActivity] {
        years.map { group in
            let totalDuration = group.shows.reduce(0) { sum, show in
                let state = CurrentShowTimeState(show: show, calendar: show.timingCalendar())
                return sum + (ShowDurationFormatter.minutes(for: show, timeState: state) ?? 0)
            }
            return FootprintYearActivity(
                year: group.year,
                totalShows: group.shows.count,
                totalDurationMinutes: totalDuration
            )
        }
    }

    func shows(for ids: [UUID]) -> [Show] {
        let byID = Dictionary(uniqueKeysWithValues: shows.map { ($0.id, $0) })
        return ids.compactMap { byID[$0] }
    }

    static func identityOnly(shows: [Show]) -> FootprintArchiveSnapshot {
        FootprintArchiveSnapshot(
            shows: shows,
            artists: [],
            cities: [],
            venues: [],
            years: [],
            totalDurationMinutes: 0
        )
    }
}

@MainActor
enum FootprintArchiveRankingBuilder {
    private struct CacheRevision: Equatable {
        let id: UUID
        let updatedAt: Date
        let city: String?
        let venueName: String?
        let artistNames: [String]
    }

    private struct RankingCache {
        let revisions: [CacheRevision]
        var artists: [FootprintRankItem]?
        var cities: [FootprintCityArchiveItem]?
        var venues: [FootprintVenueArchiveItem]?
    }

    private static var rankingCache: RankingCache?

    static func artists(in shows: [Show]) -> [FootprintRankItem] {
        prepareCache(for: shows)
        if let cached = rankingCache?.artists { return cached }

        var byName: [String: [Show]] = [:]
        for show in shows {
            for artist in Set(show.artistNames) {
                byName[artist, default: []].append(show)
            }
        }
        let result = byName.compactMap { name, related -> (item: FootprintRankItem, latest: Date)? in
            let ordered = chronological(related)
            guard let latest = ordered.last else { return nil }
            return (FootprintRankItem(name: name, count: ordered.count), effectiveStart(for: latest))
        }
        .sorted { lhs, rhs in
            if lhs.item.count != rhs.item.count { return lhs.item.count > rhs.item.count }
            if lhs.latest != rhs.latest { return lhs.latest > rhs.latest }
            return lhs.item.name.localizedStandardCompare(rhs.item.name) == .orderedAscending
        }
        .map(\.item)
        rankingCache?.artists = result
        return result
    }

    static func cities(in shows: [Show]) -> [FootprintCityArchiveItem] {
        prepareCache(for: shows)
        if let cached = rankingCache?.cities { return cached }

        let grouped = Dictionary(grouping: shows) { FootprintTextNormalizer.nonEmptyTrimmed($0.city) }
        let result = grouped.compactMap { name, related -> FootprintCityArchiveItem? in
            guard let name else { return nil }
            let ordered = chronological(related)
            return FootprintCityArchiveItem(
                name: name,
                count: related.count,
                showIDs: ordered.map(\.id)
            )
        }.sorted { lhs, rhs in
            lhs.count == rhs.count
                ? lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
                : lhs.count > rhs.count
        }
        rankingCache?.cities = result
        return result
    }

    static func venues(in shows: [Show]) -> [FootprintVenueArchiveItem] {
        prepareCache(for: shows)
        if let cached = rankingCache?.venues { return cached }

        let grouped = Dictionary(grouping: shows) { venueIdentityKey(for: $0) }
        let result = grouped.compactMap { key, related -> FootprintVenueArchiveItem? in
            guard let key else { return nil }
            let ordered = chronological(related)
            let cities = Set(related.compactMap { FootprintTextNormalizer.nonEmptyTrimmed($0.city) })
                .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            return FootprintVenueArchiveItem(
                name: key.venue,
                count: related.count,
                cities: cities,
                showIDs: ordered.map(\.id),
                latestShowDate: ordered.last.map { effectiveStart(for: $0) } ?? .distantPast
            )
        }.sorted { lhs, rhs in
            if lhs.count != rhs.count { return lhs.count > rhs.count }
            if lhs.latestShowDate != rhs.latestShowDate { return lhs.latestShowDate > rhs.latestShowDate }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
        rankingCache?.venues = result
        return result
    }

    private static func prepareCache(for shows: [Show]) {
        let revisions = shows.map { show in
            CacheRevision(
                id: show.id,
                updatedAt: show.updatedAt,
                city: show.city,
                venueName: show.venueName,
                artistNames: show.artistNames
            )
        }
        if rankingCache?.revisions != revisions {
            rankingCache = RankingCache(revisions: revisions, artists: nil, cities: nil, venues: nil)
        }
    }

    private struct VenueIdentityKey: Hashable {
        let city: String
        let venue: String
    }

    private static func venueIdentityKey(for show: Show) -> VenueIdentityKey? {
        guard let venue = FootprintTextNormalizer.nonEmptyTrimmed(show.venueName) else { return nil }
        return VenueIdentityKey(city: FootprintTextNormalizer.nonEmptyTrimmed(show.city) ?? "", venue: venue)
    }

    static func chronological(_ shows: [Show], calendar: Calendar? = nil) -> [Show] {
        shows.sorted {
            let lhs = effectiveStart(for: $0, calendar: calendar)
            let rhs = effectiveStart(for: $1, calendar: calendar)
            if lhs != rhs { return lhs < rhs }
            if $0.createdAt != $1.createdAt { return $0.createdAt < $1.createdAt }
            return $0.id.uuidString < $1.id.uuidString
        }
    }

    private static func effectiveStart(for show: Show, calendar overrideCalendar: Calendar? = nil) -> Date {
        let calendar = overrideCalendar ?? show.timingCalendar()
        let day = calendar.dateComponents([.year, .month, .day], from: show.effectiveDate)
        let time = calendar.dateComponents([.hour, .minute, .second], from: show.startTime)
        var components = DateComponents()
        components.year = day.year
        components.month = day.month
        components.day = day.day
        components.hour = time.hour
        components.minute = time.minute
        components.second = time.second
        return calendar.date(from: components) ?? show.effectiveDate
    }
}

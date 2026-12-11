import EventKit
import Foundation

/// A calendar event that may be a show — many people tap "Add to Calendar" right after buying tickets.
struct CalendarShowCandidate: Identifiable, Equatable {
    let id: String
    let title: String
    let start: Date
    let end: Date
    let isAllDay: Bool
    let location: String?
    let timeZoneIdentifier: String?
    let url: URL?

    private static let showWords = [
        "concert", "tour", "live", "festival", "fest", "gig", "tickets", "dj set", "show",
        "演唱会", "音乐节", "livehouse", "现场", "巡演", "演出", "コンサート", "ライブ", "콘서트",
        "arena", "stadium", "theatre", "theater", "hall", "ballroom", "amphitheat", "garden",
    ]
    private static let ticketHosts = ["ticketmaster", "livenation", "dice.fm", "axs.com", "bandsintown", "songkick", "eventbrite", "seetickets"]

    /// Ticketing links and show words in the title or place; birthdays and meetings stay out.
    var isLikelyShow: Bool {
        let text = [title, location ?? ""].joined(separator: " ").lowercased()
        if Self.showWords.contains(where: text.contains) { return true }
        let host = url?.host()?.lowercased() ?? ""
        return Self.ticketHosts.contains(where: host.contains)
    }

    func draft() -> ShowDraft {
        var calendar = Calendar.current
        if let zone = timeZoneIdentifier.flatMap(TimeZone.init(identifier:)) { calendar.timeZone = zone }
        let lines = (location ?? "")
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        let endsLater = !isAllDay && end > start
        var draft = ShowDraft(
            name: title.trimmingCharacters(in: .whitespacesAndNewlines),
            date: calendar.startOfDay(for: start),
            startTime: isAllDay ? nil : start,
            endDate: endsLater && !calendar.isDate(end, inSameDayAs: start) ? calendar.startOfDay(for: end) : nil,
            endTime: endsLater ? end : nil,
            timeZoneIdentifier: timeZoneIdentifier,
            venueName: lines.first ?? "",
            venueAddress: lines.dropFirst().joined(separator: ", "),
            // Calendar URLs can be private. They are only used to identify likely shows.
            source: .calendar
        )
        var fields: Set<ShowDraftField> = [.name, .date]
        if !isAllDay { fields.insert(.startTime) }
        if !draft.venueName.isEmpty { fields.insert(.venueName) }
        draft.recognizedFields = fields
        return draft
    }
}

enum CalendarShowEventSource {
    enum Failure: Error { case denied }

    /// The next year of events, likely shows first; everything upcoming when nothing looks like a show.
    static func upcoming(now: Date = .now) async throws -> [CalendarShowCandidate] {
        let store = EKEventStore()
        guard try await store.requestFullAccessToEvents() else { throw Failure.denied }
        let end = Calendar.current.date(byAdding: .year, value: 1, to: now) ?? now
        let events = store.events(matching: store.predicateForEvents(withStart: now, end: end, calendars: nil))
        let candidates = events
            .sorted { $0.startDate < $1.startDate }
            .map { event in
                CalendarShowCandidate(
                    id: event.calendarItemIdentifier + "|\(event.startDate.timeIntervalSince1970)",
                    title: event.title ?? "",
                    start: event.startDate,
                    end: event.endDate,
                    isAllDay: event.isAllDay,
                    location: event.structuredLocation?.title ?? event.location,
                    timeZoneIdentifier: event.timeZone?.identifier,
                    url: event.url
                )
            }
            .filter { !$0.title.trimmingCharacters(in: .whitespaces).isEmpty }
        let likely = candidates.filter(\.isLikelyShow)
        return likely.isEmpty ? Array(candidates.prefix(50)) : likely
    }
}

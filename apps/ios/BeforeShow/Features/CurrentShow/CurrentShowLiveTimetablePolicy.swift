import Foundation
import SwiftUI

enum CurrentShowLiveTimetablePolicy {
    static func resolve(
        for show: Show,
        now: Date,
        calendar: Calendar = .current,
        focusedPerformanceID: UUID? = nil
    ) -> LiveModeState? {
        guard let timetable = show.lifecycleTimetable,
              show.endedAt == nil,
              show.wasAddedAsHistorical != true,
              show.changeStatus != .canceled,
              !(show.changeStatus == .postponed && show.postponedDate == nil) else {
            return nil
        }
        var eventCalendar = calendar
        eventCalendar.timeZone = TimeZone(identifier: timetable.timeZoneIdentifier) ?? calendar.timeZone
        let state = LiveModeStateEngine.calculate(
            days: LiveModeStateEngine.buildInputs(from: timetable),
            now: now,
            focusedPerformanceID: focusedPerformanceID
        )
        switch state.phase {
        case .active, .dayEnded:
            return state
        case .upcoming(let first):
            return eventCalendar.isDate(first, inSameDayAs: now) ? state : nil
        case .fullyEnded:
            guard CurrentShowTimeState(show: show, now: now).kind != .today else { return nil }
            guard let finalEnd = timetable.orderedDays.flatMap(\.performances).map(\.endsAt).max() else {
                return nil
            }
            // Keep the finale through the overnight wrap-up, then return to
            // the regular home at the festival's next 06:00 boundary.
            return FestivalDay.distance(from: finalEnd, to: now, calendar: eventCalendar) == 0 ? state : nil
        }
    }
}

/// Hidden and background home pages keep their state without scheduling ticks.
struct CurrentShowTimelineSchedule: TimelineSchedule {
    let isActive: Bool

    func entries(from startDate: Date, mode: Mode) -> AnySequence<Date> {
        guard isActive else { return AnySequence([startDate]) }
        return AnySequence(
            PeriodicTimelineSchedule(from: startDate, by: 1)
                .entries(from: startDate, mode: mode)
        )
    }
}

struct CurrentShowLiveTimetableContent<Content: View>: View {
    let show: Show
    let isActive: Bool
    @ViewBuilder let content: (Date, LiveModeState?) -> Content

    @AppStorage(LiveModeFocusStore.key, store: LiveModeFocusStore.defaults) private var focusedPerformanceID: String?

    var body: some View {
        TimelineView(CurrentShowTimelineSchedule(isActive: isActive)) { context in
            if show.isAttached {
                content(
                    context.date,
                    CurrentShowLiveTimetablePolicy.resolve(
                        for: show,
                        now: context.date,
                        focusedPerformanceID: focusedPerformanceID.flatMap(UUID.init(uuidString:))
                    )
                )
            }
        }
    }
}

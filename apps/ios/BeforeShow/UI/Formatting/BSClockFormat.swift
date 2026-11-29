import Foundation

/// Clock pattern in the reader's hour cycle: "HH:mm" for 24-hour readers, "h:mm a" (8:00 PM) for 12-hour ones.
/// Follows the 24-Hour Time switch in Settings as well as the region.
enum BSClockFormat {
    static func pattern(locale: Locale = .autoupdatingCurrent) -> String {
        uses12HourClock(locale) ? "h:mm a" : "HH:mm"
    }

    static func uses12HourClock(_ locale: Locale) -> Bool {
        let hours = DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: locale) ?? "H"
        return hours.contains("h") || hours.contains("K")
    }
}

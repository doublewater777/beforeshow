import Foundation

/// What a share from another app (Ticketmaster, DICE, Bandsintown…) hands to BeforeShow through the App Group.
/// A share extension cannot open its app, so the app picks this up the next time it becomes active.
enum ShareHandoff {
    static let appGroupID = "group.com.doublewaterapps.beforeshow"
    private static let textKey = "shareHandoff.text"
    private static let dateKey = "shareHandoff.date"
    /// A share the user never followed up on stops mattering after a while.
    static let lifetime: TimeInterval = 3600

    static func put(_ text: String, now: Date = .now, defaults: UserDefaults? = UserDefaults(suiteName: appGroupID)) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let defaults else { return }
        defaults.set(trimmed, forKey: textKey)
        defaults.set(now.timeIntervalSince1970, forKey: dateKey)
    }

    /// Returns the waiting share once; an expired one is dropped.
    static func take(now: Date = .now, defaults: UserDefaults? = UserDefaults(suiteName: appGroupID)) -> String? {
        guard let defaults, let text = defaults.string(forKey: textKey) else { return nil }
        let sharedAt = Date(timeIntervalSince1970: defaults.double(forKey: dateKey))
        defaults.removeObject(forKey: textKey)
        defaults.removeObject(forKey: dateKey)
        return now.timeIntervalSince(sharedAt) <= lifetime ? text : nil
    }
}

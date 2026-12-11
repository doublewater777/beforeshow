import Foundation
import StoreKit
import UIKit

enum AppReviewPromptMoment: String {
    case listenedToSong
    case dispersalRatedHigh
    case liveActivityReturned
    case settings
}

enum AppReviewPromptPolicy {
    static let lastPromptAtKey = "appReview.lastPromptAt"
    static let lastPromptVersionKey = "appReview.lastPromptVersion"
    static let liveActivityReturnCountKey = "appReview.liveActivityReturnCount"
    static let liveActivityReturnThreshold = 3
    static let minimumInterval: TimeInterval = 90 * 24 * 60 * 60

    static func presentationDelayNanoseconds(for moment: AppReviewPromptMoment) -> UInt64 {
        switch moment {
        case .listenedToSong:
            return 2_000_000_000
        case .dispersalRatedHigh, .liveActivityReturned:
            return 1_200_000_000
        case .settings:
            return 800_000_000
        }
    }

    static func shouldPromptAfterDispersal(rating: Int?) -> Bool {
        (rating ?? 0) >= 4
    }

    @discardableResult
    static func recordLiveActivityReturn(defaults: UserDefaults) -> Bool {
        let nextCount = defaults.integer(forKey: liveActivityReturnCountKey) + 1
        defaults.set(nextCount, forKey: liveActivityReturnCountKey)
        return nextCount >= liveActivityReturnThreshold
    }

    static func shouldPrompt(
        now: Date,
        version: String,
        defaults: UserDefaults,
        arguments: [String]
    ) -> Bool {
        guard !isAutomatedLaunch(arguments) else { return false }
        guard defaults.string(forKey: lastPromptVersionKey) != version else { return false }
        if let lastPromptAt = defaults.object(forKey: lastPromptAtKey) as? Date,
           now.timeIntervalSince(lastPromptAt) < minimumInterval {
            return false
        }
        return true
    }

    static func recordPrompt(
        now: Date,
        version: String,
        defaults: UserDefaults
    ) {
        defaults.set(now, forKey: lastPromptAtKey)
        defaults.set(version, forKey: lastPromptVersionKey)
    }

    static func isAutomatedLaunch(_ arguments: [String]) -> Bool {
        arguments.contains { argument in
            argument.hasPrefix("--seed-")
                || argument.hasPrefix("--open-")
                || argument.hasPrefix("--auto-")
        }
    }
}

enum AppReviewPrompt {
    static let appStoreID = "6780078298"

    static var writeReviewURL: URL? {
        URL(string: "https://apps.apple.com/app/id\(appStoreID)?action=write-review")
    }

    @MainActor
    static func consider(
        _ moment: AppReviewPromptMoment,
        now: Date = Date(),
        defaults: UserDefaults = .standard,
        version: String = AppVersionInformation.current.marketingVersion,
        arguments: [String] = ProcessInfo.processInfo.arguments
    ) {
        if moment == .settings {
            ProductAnalytics.capture(.appReviewStoreOpened(moment: moment.rawValue))
            openWriteReviewPage()
            return
        }

        guard AppReviewPromptPolicy.shouldPrompt(
            now: now,
            version: version,
            defaults: defaults,
            arguments: arguments
        ) else { return }

        AppReviewPromptPolicy.recordPrompt(
            now: now,
            version: version,
            defaults: defaults
        )
        ProductAnalytics.capture(.appReviewPromptRequested(moment: moment.rawValue))

        Task { @MainActor in
            try? await Task.sleep(
                nanoseconds: AppReviewPromptPolicy.presentationDelayNanoseconds(for: moment)
            )
            requestNativeReview()
        }
    }

    @MainActor
    static func recordLiveActivityReturn(
        now: Date = Date(),
        defaults: UserDefaults = .standard,
        version: String = AppVersionInformation.current.marketingVersion,
        arguments: [String] = ProcessInfo.processInfo.arguments
    ) {
        guard AppReviewPromptPolicy.recordLiveActivityReturn(defaults: defaults) else { return }
        consider(.liveActivityReturned, now: now, defaults: defaults, version: version, arguments: arguments)
    }

    @MainActor
    static func openWriteReviewPage() {
        guard let url = writeReviewURL else { return }
        UIApplication.shared.open(url)
    }

    @MainActor
    static func requestNativeReview() {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first else {
            return
        }
        AppStore.requestReview(in: scene)
    }
}

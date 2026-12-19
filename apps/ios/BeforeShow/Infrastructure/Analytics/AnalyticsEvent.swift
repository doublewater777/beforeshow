import Foundation

/// 产品分析事件。名称与属性已上线即固定；改动同步 `docs/observability/product-analytics.md`。
/// 不带姓名、现场名、艺人、场馆、token、URL 或任何用户输入文字。
enum AnalyticsEvent {
    enum OpenSource: String {
        case notification
        case widget
        case liveActivity = "live_activity"
    }

    enum RecommendationSurface: String {
        case notification
    }

    enum ListenEntrySource: String {
        case currentHome = "current_home"
        case listenTab = "listen_tab"
    }

    enum ShareExportAction: String {
        case save
        case share
    }

    enum NotificationPermissionPromptSource: String {
        case homeReturn = "home_return"
        case homeHint = "home_hint"
        case timetableInterested = "timetable_interested"
        case settings = "settings"
    }

    case onboardingStarted
    case onboardingPageViewed(page: String)
    case onboardingAddShowTapped
    case onboardingSkipped(fromPage: String)
    case onboardingCompleted(method: String)
    case screenshotRecognized
    case showLinkParsed(platform: String? = nil)
    case showLinkParseFailed(host: String, platform: String?, errorType: String)
    case duplicateShowBlocked(method: String, existingShowID: UUID)
    case proLimitReached
    /// 添加现场任一环节失败（解析 / 识别 / 校验 / 写库）；只带阶段与原因码，不带用户内容。
    case addShowFailed(method: String, stage: String, reason: String)
    /// 填了内容却没保存就离开：记录当时挡住保存的是什么。
    case addShowAbandoned(method: String, blocker: String)
    case showAdded(showID: UUID, method: String, lifecycle: String, isFirstShow: Bool, isFestival: Bool)
    case showEndedConfirmed(showID: UUID)
    case listenPlaybackStarted(source: ListeningPlaybackSource)
    case listenTapped(source: ListenEntrySource, outcome: String, reason: String?)
    case appleMusicAuthorizationStatus(status: ListeningMusicAuthorizationStatus, source: ListenEntrySource)
    case listeningCatalogMatchFailed(source: ListenEntrySource, stage: String, reason: String, failedCount: Int)
    case timetableSaved(showID: UUID, performanceCount: Int, isNew: Bool)
    case memoryFragmentCreated(showID: UUID, mediaCount: Int, phase: MemoryFragmentPhase)
    case dispersalCeremonyCompleted(showID: UUID, rating: Int?, hasNote: Bool)
    case dispersalCeremonySkipped(showID: UUID, trigger: String)
    case memoryCardShared(showID: UUID, materialCount: Int)
    case yearPosterShared(year: Int, showCount: Int, style: String, action: ShareExportAction)
    case appOpenedFrom(source: OpenSource, destination: String, feature: RecommendedFeature?)
    case featureRecommendationTapped(showID: UUID, feature: RecommendedFeature, surface: RecommendationSurface)
    case notificationPermissionPrompted(source: NotificationPermissionPromptSource, granted: Bool)
    case proPaywallViewed
    case purchaseTapped(plan: String, price: String)
    case purchaseCancelled(plan: String)
    case purchaseFailed(plan: String, errorCode: Int)
    case paywallClosed(durationSeconds: Int)
    case proPurchaseCompleted(plan: String)
    case proPurchaseFailed(plan: String)
    case proRestored
    case appReviewPromptRequested(moment: String)
    case appReviewStoreOpened(moment: String)

    var name: String {
        switch self {
        case .onboardingStarted: "onboarding_started"
        case .onboardingPageViewed: "onboarding_page_viewed"
        case .onboardingAddShowTapped: "onboarding_add_show_tapped"
        case .onboardingSkipped: "onboarding_skipped"
        case .onboardingCompleted: "onboarding_completed"
        case .screenshotRecognized: "screenshot_recognized"
        case .showLinkParsed: "show_link_parsed"
        case .showLinkParseFailed: "show_link_parse_failed"
        case .duplicateShowBlocked: "duplicate_show_blocked"
        case .proLimitReached: "pro_limit_reached"
        case .addShowFailed: "add_show_failed"
        case .addShowAbandoned: "add_show_abandoned"
        case .showAdded: "show_added"
        case .showEndedConfirmed: "show_ended_confirmed"
        case .listenPlaybackStarted: "listen_playback_started"
        case .listenTapped: "listen_tapped"
        case .appleMusicAuthorizationStatus: "apple_music_authorization_status"
        case .listeningCatalogMatchFailed: "listening_catalog_match_failed"
        case .timetableSaved: "timetable_saved"
        case .memoryFragmentCreated: "memory_fragment_created"
        case .dispersalCeremonyCompleted: "dispersal_ceremony_completed"
        case .dispersalCeremonySkipped: "dispersal_ceremony_skipped"
        case .memoryCardShared: "memory_card_shared"
        case .yearPosterShared: "year_poster_shared"
        case .appOpenedFrom: "app_opened_from"
        case .featureRecommendationTapped: "feature_recommendation_tapped"
        case .notificationPermissionPrompted: "notification_permission_prompted"
        case .proPaywallViewed: "pro_paywall_viewed"
        case .purchaseTapped: "purchase_tapped"
        case .purchaseCancelled: "purchase_cancelled"
        case .purchaseFailed: "purchase_failed"
        case .paywallClosed: "paywall_closed"
        case .proPurchaseCompleted: "pro_purchase_completed"
        case .proPurchaseFailed: "pro_purchase_failed"
        case .proRestored: "pro_restored"
        case .appReviewPromptRequested: "app_review_prompt_requested"
        case .appReviewStoreOpened: "app_review_store_opened"
        }
    }

    /// 北极星「月陪伴现场数」计入的陪伴行为。
    var isCoreAction: Bool {
        switch self {
        case .listenPlaybackStarted, .timetableSaved, .memoryFragmentCreated,
             .dispersalCeremonyCompleted, .memoryCardShared, .yearPosterShared:
            true
        case .appOpenedFrom(let source, _, _):
            source != .notification
        default:
            false
        }
    }

    var properties: [String: Any] {
        var properties = payload
        if isCoreAction { properties["core_action"] = true }
        return properties
    }

    private var payload: [String: Any] {
        switch self {
        case .onboardingStarted, .onboardingAddShowTapped,
             .screenshotRecognized, .proLimitReached,
             .proPaywallViewed, .proRestored:
            return [:]
        case .showLinkParsed(let platform):
            if let platform { return ["platform": platform] }
            return [:]
        case .purchaseTapped(let plan, let price):
            return ["plan": plan, "price": price]
        case .purchaseCancelled(let plan):
            return ["plan": plan]
        case .purchaseFailed(let plan, let errorCode):
            return ["plan": plan, "error_code": errorCode]
        case .paywallClosed(let durationSeconds):
            return ["duration_seconds": durationSeconds]
        case .onboardingPageViewed(let page):
            return ["page": page]
        case .onboardingSkipped(let fromPage):
            return ["from_page": fromPage]
        case .onboardingCompleted(let method):
            return ["method": method]
        case .duplicateShowBlocked(let method, let existingShowID):
            return ["method": method, "existing_show_id": existingShowID.uuidString]
        case .showAdded(let showID, let method, let lifecycle, let isFirstShow, let isFestival):
            return [
                "show_id": showID.uuidString,
                "method": method,
                "lifecycle": lifecycle,
                "is_first_show": isFirstShow,
                "is_festival": isFestival
            ]
        case .showEndedConfirmed(let showID):
            return ["show_id": showID.uuidString]
        case .addShowFailed(let method, let stage, let reason):
            return ["method": method, "stage": stage, "reason": reason]
        case .showLinkParseFailed(let host, let platform, let errorType):
            var properties: [String: Any] = ["host": host, "error_type": errorType]
            if let platform { properties["platform"] = platform }
            return properties
        case .addShowAbandoned(let method, let blocker):
            return ["method": method, "blocker": blocker]
        case .listenPlaybackStarted(let source):
            return ["source": source == .fullCatalog ? "full" : "preview"]
        case .listenTapped(let source, let outcome, let reason):
            var properties: [String: Any] = ["source": source.rawValue, "outcome": outcome]
            if let reason { properties["reason"] = reason }
            return properties
        case .appleMusicAuthorizationStatus(let status, let source):
            let statusValue: String
            switch status {
            case .notDetermined: statusValue = "not_determined"
            case .denied: statusValue = "denied"
            case .restricted: statusValue = "restricted"
            case .authorized: statusValue = "authorized"
            }
            return ["status": statusValue, "source": source.rawValue]
        case .listeningCatalogMatchFailed(let source, let stage, let reason, let failedCount):
            return [
                "source": source.rawValue,
                "stage": stage,
                "reason": reason,
                "failed_count": failedCount
            ]
        case .timetableSaved(let showID, let performanceCount, let isNew):
            return ["show_id": showID.uuidString, "performance_count": performanceCount, "is_new": isNew]
        case .memoryFragmentCreated(let showID, let mediaCount, let phase):
            return [
                "show_id": showID.uuidString,
                "has_media": mediaCount > 0,
                "media_count": mediaCount,
                "phase": phase.rawValue
            ]
        case .dispersalCeremonyCompleted(let showID, let rating, let hasNote):
            var properties: [String: Any] = [
                "show_id": showID.uuidString,
                "has_rating": rating != nil,
                "has_note": hasNote
            ]
            if let rating { properties["rating_value"] = rating }
            return properties
        case .dispersalCeremonySkipped(let showID, let trigger):
            return ["show_id": showID.uuidString, "trigger": trigger]
        case .memoryCardShared(let showID, let materialCount):
            return ["show_id": showID.uuidString, "material_count": materialCount]
        case .yearPosterShared(let year, let showCount, let style, let action):
            return [
                "year": year,
                "show_count": showCount,
                "style": style,
                "action": action.rawValue
            ]
        case .appOpenedFrom(let source, let destination, let feature):
            var properties: [String: Any] = ["source": source.rawValue, "destination": destination]
            if let feature { properties["feature"] = feature.rawValue }
            return properties
        case .featureRecommendationTapped(let showID, let feature, let surface):
            return ["show_id": showID.uuidString, "feature": feature.rawValue, "surface": surface.rawValue]
        case .notificationPermissionPrompted(let source, let granted):
            return ["source": source.rawValue, "granted": granted]
        case .proPurchaseCompleted(let plan), .proPurchaseFailed(let plan):
            return ["plan": plan]
        case .appReviewPromptRequested(let moment), .appReviewStoreOpened(let moment):
            return ["moment": moment]
        }
    }
}

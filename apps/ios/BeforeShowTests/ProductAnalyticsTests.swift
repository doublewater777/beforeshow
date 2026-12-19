import XCTest
@testable import BeforeShow

/// docs/observability/product-analytics.md：北极星陪伴行为与公共属性。
final class ProductAnalyticsTests: XCTestCase {
    private var calendar: Calendar!

    override func setUp() {
        super.setUp()
        calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
    }

    func testCoreActionsCarryFlagAndShowID() {
        let showID = UUID()
        let core: [AnalyticsEvent] = [
            .listenPlaybackStarted(source: .preview),
            .timetableSaved(showID: showID, performanceCount: 3, isNew: true),
            .memoryFragmentCreated(showID: showID, mediaCount: 0, phase: .live),
            .dispersalCeremonyCompleted(showID: showID, rating: nil, hasNote: false),
            .memoryCardShared(showID: showID, materialCount: 2),
            .yearPosterShared(year: 2026, showCount: 6, style: "film", action: .share),
            .appOpenedFrom(source: .widget, destination: "listen", feature: nil),
            .appOpenedFrom(source: .liveActivity, destination: "route", feature: nil)
        ]
        for event in core {
            XCTAssertEqual(event.properties["core_action"] as? Bool, true, event.name)
        }

        let other: [AnalyticsEvent] = [
            .showAdded(showID: showID, method: "manual", lifecycle: "future", isFirstShow: true, isFestival: false),
            .appOpenedFrom(source: .notification, destination: "listen", feature: .listen),
            .featureRecommendationTapped(showID: showID, feature: .listen, surface: .notification),
            .listenTapped(source: .currentHome, outcome: "started", reason: nil),
            .appleMusicAuthorizationStatus(status: .authorized, source: .currentHome),
            .listeningCatalogMatchFailed(source: .currentHome, stage: "artist_identity", reason: "no_match", failedCount: 2),
            .notificationPermissionPrompted(source: .homeReturn, granted: true),
            .proPaywallViewed
        ]
        for event in other {
            XCTAssertNil(event.properties["core_action"], event.name)
        }
    }

    func testEventPayloads() {
        let showID = UUID()
        let added = AnalyticsEvent.showAdded(
            showID: showID, method: "link", lifecycle: "future", isFirstShow: true, isFestival: true
        ).properties
        XCTAssertEqual(added["show_id"] as? String, showID.uuidString)
        XCTAssertEqual(added["is_first_show"] as? Bool, true)
        XCTAssertEqual(added["is_festival"] as? Bool, true)

        let memory = AnalyticsEvent.memoryFragmentCreated(showID: showID, mediaCount: 2, phase: .after).properties
        XCTAssertEqual(memory["has_media"] as? Bool, true)
        XCTAssertEqual(memory["phase"] as? String, "after")

        let listen = AnalyticsEvent.listenPlaybackStarted(source: .fullCatalog)
        XCTAssertEqual(listen.name, "listen_playback_started")
        XCTAssertEqual(listen.properties["source"] as? String, "full")

        let listenTap = AnalyticsEvent.listenTapped(
            source: .currentHome,
            outcome: "requires_artist_match",
            reason: "no_playable_disc_unmatched_artist"
        )
        XCTAssertEqual(listenTap.name, "listen_tapped")
        XCTAssertEqual(listenTap.properties["source"] as? String, "current_home")
        XCTAssertEqual(listenTap.properties["outcome"] as? String, "requires_artist_match")
        XCTAssertEqual(listenTap.properties["reason"] as? String, "no_playable_disc_unmatched_artist")

        let authorization = AnalyticsEvent.appleMusicAuthorizationStatus(status: .notDetermined, source: .currentHome)
        XCTAssertEqual(authorization.name, "apple_music_authorization_status")
        XCTAssertEqual(authorization.properties["status"] as? String, "not_determined")
        XCTAssertEqual(authorization.properties["source"] as? String, "current_home")

        let matchFailure = AnalyticsEvent.listeningCatalogMatchFailed(
            source: .currentHome,
            stage: "artist_identity",
            reason: "no_match",
            failedCount: 2
        )
        XCTAssertEqual(matchFailure.name, "listening_catalog_match_failed")
        XCTAssertEqual(matchFailure.properties["stage"] as? String, "artist_identity")
        XCTAssertEqual(matchFailure.properties["reason"] as? String, "no_match")
        XCTAssertEqual(matchFailure.properties["failed_count"] as? Int, 2)

        let tapped = AnalyticsEvent.featureRecommendationTapped(showID: showID, feature: .timetable, surface: .notification)
        XCTAssertEqual(tapped.properties["feature"] as? String, "timetable")
        XCTAssertEqual(tapped.properties["surface"] as? String, "notification")

        let rated = AnalyticsEvent.dispersalCeremonyCompleted(showID: showID, rating: 4, hasNote: true).properties
        XCTAssertEqual(rated["rating_value"] as? Int, 4)
        XCTAssertEqual(rated["has_rating"] as? Bool, true)

        let yearPoster = AnalyticsEvent.yearPosterShared(year: 2026, showCount: 9, style: "poster", action: .save)
        XCTAssertEqual(yearPoster.name, "year_poster_shared")
        XCTAssertEqual(yearPoster.properties["year"] as? Int, 2026)
        XCTAssertEqual(yearPoster.properties["show_count"] as? Int, 9)
        XCTAssertEqual(yearPoster.properties["style"] as? String, "poster")
        XCTAssertEqual(yearPoster.properties["action"] as? String, "save")
        XCTAssertEqual(yearPoster.properties["core_action"] as? Bool, true)

        let permission = AnalyticsEvent.notificationPermissionPrompted(source: .timetableInterested, granted: false)
        XCTAssertEqual(permission.name, "notification_permission_prompted")
        XCTAssertEqual(permission.properties["source"] as? String, "timetable_interested")
        XCTAssertEqual(permission.properties["granted"] as? Bool, false)
        XCTAssertNil(permission.properties["core_action"])
    }

    func testShowDraftAnalyticsMethodDistinguishesCatalogAndCalendar() {
        XCTAssertEqual(ShowDraft(source: .manual).analyticsMethod, "manual")
        XCTAssertEqual(ShowDraft(source: .screenshotOCR).analyticsMethod, "screenshot")
        XCTAssertEqual(ShowDraft(source: .link).analyticsMethod, "link")
        XCTAssertEqual(ShowDraft(source: .calendar).analyticsMethod, "calendar")
        XCTAssertEqual(ShowDraft(source: .approvedCatalog).analyticsMethod, "approved_catalog")

        var fromApprovalLink = ShowDraft(source: .link)
        fromApprovalLink.approvalID = "gov-2026-001"
        XCTAssertEqual(fromApprovalLink.analyticsMethod, "approved_catalog")
    }

    @MainActor
    func testFootprintYearRecapResolvesTargetYearAndUpcomingCount() throws {
        let past1 = try show(day: 1)
        past1.markEnded(at: date(day: 1, hour: 23))
        let past2 = try show(day: 5)
        past2.markEnded(at: date(day: 5, hour: 23))
        let upcoming = try show(day: 20)

        let now = date(day: 10, hour: 12)
        let recap = FootprintBookRecap.forYear(2026, archived: [past2, past1], allShows: [past2, past1, upcoming], now: now)
        XCTAssertEqual(recap?.year, 2026)
        XCTAssertEqual(recap?.shows.count, 2)
        XCTAssertEqual(recap?.upcomingCount, 1)
        XCTAssertNil(FootprintBookRecap.forYear(2025, archived: [past1], allShows: [past1], now: now))
    }

    func testOverseasLinkPlatformsIncludeEventbriteAndBandsintown() {
        XCTAssertEqual(ShowLinkPlatformCatalog.displayName(forHost: "www.eventbrite.com"), "Eventbrite")
        XCTAssertEqual(ShowLinkPlatformCatalog.displayName(forHost: "www.eventbrite.co.uk"), "Eventbrite")
        XCTAssertEqual(ShowLinkPlatformCatalog.displayName(forHost: "www.bandsintown.com"), "Bandsintown")
    }

    func testHighEmotionReviewPromptRules() {
        XCTAssertFalse(AppReviewPromptPolicy.shouldPromptAfterDispersal(rating: nil))
        XCTAssertFalse(AppReviewPromptPolicy.shouldPromptAfterDispersal(rating: 3))
        XCTAssertTrue(AppReviewPromptPolicy.shouldPromptAfterDispersal(rating: 4))
        XCTAssertTrue(AppReviewPromptPolicy.shouldPromptAfterDispersal(rating: 5))

        let suiteName = "AppReviewPromptPolicyTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        XCTAssertFalse(AppReviewPromptPolicy.recordLiveActivityReturn(defaults: defaults))
        XCTAssertFalse(AppReviewPromptPolicy.recordLiveActivityReturn(defaults: defaults))
        XCTAssertTrue(AppReviewPromptPolicy.recordLiveActivityReturn(defaults: defaults))
    }

    func testDispersalShareCardStylesGateProLooks() {
        XCTAssertEqual(DispersalShareCardStyle.allCases, [.paper, .stage, .ticket])
        XCTAssertFalse(DispersalShareCardStyle.paper.isPro)
        XCTAssertTrue(DispersalShareCardStyle.stage.isPro)
        XCTAssertTrue(DispersalShareCardStyle.ticket.isPro)
    }

    func testFreeShowCapacityExperimentAndGrandfathering() {
        XCTAssertEqual(ProFeatureGate.effectiveFreeShowCapacity(variantKey: nil, existingSelfAddedCount: 0), 15)
        XCTAssertEqual(ProFeatureGate.effectiveFreeShowCapacity(variantKey: "control", existingSelfAddedCount: 2), 15)
        XCTAssertEqual(ProFeatureGate.effectiveFreeShowCapacity(variantKey: "cap_8", existingSelfAddedCount: 3), 8)
        XCTAssertEqual(ProFeatureGate.effectiveFreeShowCapacity(variantKey: "cap_5", existingSelfAddedCount: 2), 5)
        // Existing live users who already have >8 shows keep 15-show grandfather capacity
        XCTAssertEqual(ProFeatureGate.effectiveFreeShowCapacity(variantKey: "cap_8", existingSelfAddedCount: 10), 15)
        XCTAssertEqual(ProFeatureGate.effectiveFreeShowCapacity(variantKey: "cap_5", existingSelfAddedCount: 9), 15)
    }

    func testShowLinkParseFailedSanitizesHostAndCapturesErrorType() {
        XCTAssertEqual(
            AddShowFailureReason.sanitizedLinkHost(from: "https://www.eventbrite.co.uk/e/secret-show-12345678?utm=foo"),
            "eventbrite.co.uk"
        )
        XCTAssertEqual(
            AddShowFailureReason.sanitizedLinkHost(from: "kktix.cc/events/abc"),
            "kktix.cc"
        )
        XCTAssertEqual(
            AddShowFailureReason.sanitizedLinkHost(from: "   "),
            "invalid"
        )
        let event = AnalyticsEvent.showLinkParseFailed(host: "axs.com", platform: "axs", errorType: "parse_failed")
        XCTAssertEqual(event.name, "show_link_parse_failed")
        XCTAssertEqual(event.properties["host"] as? String, "axs.com")
        XCTAssertEqual(event.properties["platform"] as? String, "axs")
        XCTAssertEqual(event.properties["error_type"] as? String, "parse_failed")

        let parsed = AnalyticsEvent.showLinkParsed(platform: "kktix")
        XCTAssertEqual(parsed.name, "show_link_parsed")
        XCTAssertEqual(parsed.properties["platform"] as? String, "kktix")
    }

    func testOverseasLinkRoutesToCloudflareEdgeAndFallsBackToOnDeviceJSONLD() async throws {
        XCTAssertTrue(ShowLinkPlatformCatalog.isOverseasLink("https://www.eventbrite.com/e/test-12345678"))
        XCTAssertTrue(ShowLinkPlatformCatalog.isOverseasLink("https://www.bandsintown.com/e/123456"))
        XCTAssertTrue(ShowLinkPlatformCatalog.isOverseasLink("https://justlive.kktix.cc/events/abc"))
        XCTAssertTrue(ShowLinkPlatformCatalog.isOverseasLink("https://tixcraft.com/activity/detail/26_demo"))
        XCTAssertTrue(ShowLinkPlatformCatalog.isOverseasLink("https://shows.cityline.com/tc/2026/demo.html"))
        XCTAssertTrue(ShowLinkPlatformCatalog.isOverseasLink("https://eplus.jp/sf/detail/123456"))
        XCTAssertTrue(ShowLinkPlatformCatalog.isOverseasLink("https://t.pia.jp/pia/event/event.do?eventCd=2612345"))
        XCTAssertTrue(ShowLinkPlatformCatalog.isOverseasLink("https://l-tike.com/order/?gLcode=71234"))
        XCTAssertTrue(ShowLinkPlatformCatalog.isOverseasLink("https://www.sistic.com.sg/events/demo0926"))
        XCTAssertFalse(ShowLinkPlatformCatalog.isOverseasLink("https://m.damai.cn/shows/item.html?itemId=123"))

        let requestedURLs = LockedBox<[String]>([])
        let failJSON = #"{"ok":false,"error":{"code":"PARSE_FAILED","message":"403 blocked"}}"#
        let eventHTML = """
        <html><head><script type="application/ld+json">
        {"@type":"MusicEvent","name":"Fred again.. Live","startDate":"2026-10-20T20:00:00+01:00","location":{"name":"Alexandra Palace","address":{"addressLocality":"London","streetAddress":"Alexandra Palace Way"}},"performer":[{"name":"Fred again.."}]}
        </script></head><body></body></html>
        """

        let session = RoutingMockSession { request in
            let url = request.url?.absoluteString ?? ""
            requestedURLs.append(url)
            if url.contains("/api/parse-show-link") {
                return (Data(failJSON.utf8), 200)
            }
            return (Data(eventHTML.utf8), 200)
        }

        let service = RemoteShowLinkParsingService(
            client: BeforeShowCloudClient(
                rootURL: URL(string: "https://cloudbase.example")!,
                credentials: BeforeShowAppCredentials(appInstanceId: "inst", appSignature: "sig"),
                session: session
            )
        )

        let draft = try await service.parse(link: "https://www.eventbrite.co.uk/e/fred-again-123456789")
        XCTAssertEqual(draft.name, "Fred again.. Live")
        XCTAssertEqual(draft.city, "London")
        XCTAssertEqual(draft.venueName, "Alexandra Palace")
        XCTAssertEqual(draft.artists.map(\.name), ["Fred again.."])
        XCTAssertEqual(requestedURLs.snapshot.first, RemoteShowLinkParsingService.defaultOverseasEndpoint.absoluteString)
        XCTAssertEqual(requestedURLs.snapshot.last, "https://www.eventbrite.co.uk/e/fred-again-123456789")
    }

    @MainActor
    func testContextResolvesCurrentShowPhase() throws {
        let now = date(day: 15, hour: 12)
        let future = try show(day: 25)
        let today = try show(day: 15, hour: 20)
        let live = try show(day: 15, hour: 11)
        let past = try show(day: 1)
        past.markEnded(at: date(day: 1, hour: 23))
        let shows = [future, today, live, past]

        let before = AnalyticsContext(
            shows: shows,
            currentShowID: future.id,
            isPro: true,
            hasWidget: false,
            hasNotificationPermission: true,
            now: now
        )
        XCTAssertEqual(before.phase, .before)
        XCTAssertEqual(before.daysUntil, 10)
        XCTAssertEqual(before.properties["current_show_id"] as? String, future.id.uuidString)
        XCTAssertEqual(before.properties["is_pro"] as? Bool, true)
        XCTAssertEqual(before.properties["has_notification_permission"] as? Bool, true)
        XCTAssertEqual(before.showCount, 4)
        XCTAssertEqual(before.footprintCount, 1)

        XCTAssertEqual(AnalyticsContext(shows: shows, currentShowID: today.id, isPro: false, hasWidget: false, now: now).phase, .showDay)
        XCTAssertEqual(AnalyticsContext(shows: shows, currentShowID: live.id, isPro: false, hasWidget: false, now: now).phase, .live)

        let none = AnalyticsContext(shows: shows, currentShowID: nil, isPro: false, hasWidget: true, now: now)
        XCTAssertEqual(none.phase, .none)
        XCTAssertNil(none.properties["current_show_id"])
        XCTAssertNil(none.properties["current_show_days_until"])
        XCTAssertEqual(none.properties["has_widget"] as? Bool, true)
        XCTAssertEqual(none.properties["has_notification_permission"] as? Bool, false)
        XCTAssertEqual(Set(none.properties.keys).subtracting(AnalyticsContext.keys), [])
    }

    private func show(day: Int, hour: Int = 20) throws -> Show {
        try Show(
            name: "现场",
            date: date(day: day, hour: 0),
            startTime: date(day: day, hour: hour),
            timeZoneIdentifier: "UTC"
        )
    }

    private func date(day: Int, hour: Int) -> Date {
        DateComponents(calendar: calendar, timeZone: calendar.timeZone, year: 2026, month: 6, day: day, hour: hour).date!
    }
}

private final class LockedBox<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Value
    init(_ value: Value) { self.value = value }
    var snapshot: Value { lock.withLock { value } }
    func append<Element>(_ element: Element) where Value == [Element] {
        lock.withLock { value.append(element) }
    }
}

private struct RoutingMockSession: URLSessionProtocol {
    let handler: @Sendable (URLRequest) -> (Data, Int)
    func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        let (data, status) = handler(request)
        let response = HTTPURLResponse(
            url: request.url ?? URL(string: "https://example.com")!,
            statusCode: status,
            httpVersion: nil,
            headerFields: nil
        )!
        return (data, response)
    }
}

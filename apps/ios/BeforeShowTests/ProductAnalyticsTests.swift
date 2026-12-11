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

    @MainActor
    func testContextResolvesCurrentShowPhase() throws {
        let now = date(day: 15, hour: 12)
        let future = try show(day: 25)
        let today = try show(day: 15, hour: 20)
        let live = try show(day: 15, hour: 11)
        let past = try show(day: 1)
        past.markEnded(at: date(day: 1, hour: 23))
        let shows = [future, today, live, past]

        let before = AnalyticsContext(shows: shows, currentShowID: future.id, isPro: true, hasWidget: false, now: now)
        XCTAssertEqual(before.phase, .before)
        XCTAssertEqual(before.daysUntil, 10)
        XCTAssertEqual(before.properties["current_show_id"] as? String, future.id.uuidString)
        XCTAssertEqual(before.properties["is_pro"] as? Bool, true)
        XCTAssertEqual(before.showCount, 4)
        XCTAssertEqual(before.footprintCount, 1)

        XCTAssertEqual(AnalyticsContext(shows: shows, currentShowID: today.id, isPro: false, hasWidget: false, now: now).phase, .showDay)
        XCTAssertEqual(AnalyticsContext(shows: shows, currentShowID: live.id, isPro: false, hasWidget: false, now: now).phase, .live)

        let none = AnalyticsContext(shows: shows, currentShowID: nil, isPro: false, hasWidget: true, now: now)
        XCTAssertEqual(none.phase, .none)
        XCTAssertNil(none.properties["current_show_id"])
        XCTAssertNil(none.properties["current_show_days_until"])
        XCTAssertEqual(none.properties["has_widget"] as? Bool, true)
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

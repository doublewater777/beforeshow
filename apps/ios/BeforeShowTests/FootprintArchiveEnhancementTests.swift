import XCTest
import SwiftData
@testable import BeforeShow

@MainActor
final class FootprintArchiveEnhancementTests: XCTestCase {
    private var calendar: Calendar {
        var value = Calendar(identifier: .gregorian)
        value.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        return value
    }

    func testYearActivityTotalsDurationPerYearUsingShowDurationRules() throws {
        let january = try makeShow("一月现场", year: 2026, month: 1, durationHours: 2)
        let march = try makeShow("三月现场", year: 2026, month: 3, durationHours: 3)
        let lastYear = try makeShow("去年现场", year: 2025, month: 6, durationHours: 4)
        january.markEnded(at: date(2026, 1, 10, 22))
        march.markEnded(at: date(2026, 3, 10, 23))
        lastYear.markEnded(at: date(2025, 6, 10, 24))
        let noEnd = try Show(name: "没有结束时间", date: date(2026, 5, 10), startTime: date(2026, 5, 10, 20),
                             timeZoneIdentifier: calendar.timeZone.identifier)

        let archive = FootprintArchiveBuilder.make(
            shows: [january, march, lastYear, noEnd],
            now: date(2026, 8, 1, 12),
            calendar: calendar
        )

        let byYear = Dictionary(uniqueKeysWithValues: archive.allYearActivities.map { ($0.year, $0) })
        XCTAssertEqual(byYear[2026]?.totalShows, 3)
        XCTAssertEqual(byYear[2026]?.totalDurationMinutes, 300)
        XCTAssertEqual(byYear[2025]?.totalDurationMinutes, 240)
        XCTAssertEqual(archive.allYearActivities.reduce(0) { $0 + $1.totalDurationMinutes }, archive.totalDurationMinutes)
    }

    func testYearsSummaryAppendsAggregateDurationOnlyWhenRecorded() {
        XCTAssertEqual(FootprintYearsView.summaryText(showCount: 3, durationMinutes: 0), "3 场")
        XCTAssertEqual(FootprintYearsView.summaryText(showCount: 1, durationMinutes: 45), "1 场 · 45 分钟")
        XCTAssertEqual(FootprintYearsView.summaryText(showCount: 2, durationMinutes: 5 * 60 + 20), "2 场 · 5 小时")
        XCTAssertEqual(FootprintYearsView.summaryText(showCount: 9, durationMinutes: 110 * 60), "9 场 · 4 天 14 小时")
    }

    func testSameVenueNameInDifferentCitiesAreSeparateIdentities() throws {
        let beijing = try makeShow("北馆", year: 2026, month: 1, durationHours: 2, venue: "体育馆")
        let shanghai = try makeShow("南馆", year: 2026, month: 3, durationHours: 2, venue: "体育馆")
        beijing.city = "北京"
        shanghai.city = "上海"
        beijing.markEnded(at: date(2026, 1, 10, 22))
        shanghai.markEnded(at: date(2026, 3, 10, 22))

        let archive = FootprintArchiveBuilder.make(
            shows: [beijing, shanghai],
            now: date(2026, 8, 1, 12),
            calendar: calendar
        )

        XCTAssertEqual(archive.venueArchiveItems.count, 2)
        XCTAssertEqual(Set(archive.venueArchiveItems.map(\.id)).count, 2)
        XCTAssertEqual(archive.venues.count, 2)
        XCTAssertTrue(archive.venueArchiveItems.allSatisfy { $0.count == 1 && $0.isRevisited == false })
    }

    func testSamePhysicalVenueAcrossShowsIsOneRevisitedIdentity() throws {
        let first = try makeShow("第一场", year: 2025, month: 6, durationHours: 2, venue: "MAO")
        let second = try makeShow("第二场", year: 2026, month: 6, durationHours: 2, venue: "MAO")
        first.markEnded(at: date(2025, 6, 10, 22))
        second.markEnded(at: date(2026, 6, 10, 22))

        let archive = FootprintArchiveBuilder.make(
            shows: [first, second],
            now: date(2026, 8, 1, 12),
            calendar: calendar
        )

        let venue = try XCTUnwrap(archive.venueArchiveItems.first)
        XCTAssertEqual(archive.venueArchiveItems.count, 1)
        XCTAssertEqual(venue.count, 2)
        XCTAssertTrue(venue.isRevisited)
        XCTAssertEqual(venue.cities, ["上海"])
        XCTAssertEqual(archive.venues.count, archive.venueArchiveItems.count)
    }

    func testArtistArchiveBreaksCountTiesByLatestShow() throws {
        let earlier = try makeShow("早看", year: 2025, month: 1, durationHours: 2, artist: "回声")
        let later = try makeShow("晚看", year: 2026, month: 6, durationHours: 2, artist: "极光")
        earlier.markEnded(at: date(2025, 1, 10, 22))
        later.markEnded(at: date(2026, 6, 10, 22))

        let archive = FootprintArchiveBuilder.make(
            shows: [earlier, later],
            now: date(2026, 8, 1, 12),
            calendar: calendar
        )

        XCTAssertEqual(archive.artists.map(\.name), ["极光", "回声"])
    }

    func testRankingCacheInvalidatesAfterArtistMutation() throws {
        let show = try makeShow("缓存现场", year: 2026, month: 6, durationHours: 2, artist: "旧艺人")
        show.markEnded(at: date(2026, 6, 10, 22))

        XCTAssertEqual(FootprintArchiveRankingBuilder.artists(in: [show]).map(\.name), ["旧艺人"])
        XCTAssertEqual(FootprintArchiveRankingBuilder.artists(in: [show]).map(\.name), ["旧艺人"])

        show.artists = [ArtistSlot(name: "新艺人", avatarURL: nil)]

        XCTAssertEqual(
            FootprintArchiveRankingBuilder.artists(in: [show]).map(\.name),
            ["新艺人"],
            "A cached ranking must invalidate when the underlying artist identity changes."
        )
    }

    func testCoverResolverPrefersOfficialCoverThenMemoryThenTicketThenArchive() throws {
        let memoryShow = try makeShow("有记忆", year: 2026, month: 1, durationHours: 2)
        let ticketShow = try makeShow("有票根", year: 2026, month: 2, durationHours: 2)
        let archiveShow = try makeShow("纯档案", year: 2026, month: 3, durationHours: 2)
        for show in [memoryShow, ticketShow, archiveShow] {
            show.markEnded(at: date(2026, 8, 1, 22))
        }
        archiveShow.coverImageURL = "https://example.com/cover.jpg"

        let fragment = try MemoryFragment(showID: memoryShow.id)
        try fragment.appendMedia(MemoryMediaItem(
            id: UUID(),
            kind: .photo,
            relativePath: "\(memoryShow.id.uuidString)/photo.jpg",
            thumbnailRelativePath: nil,
            contentTypeIdentifier: "public.jpeg",
            videoDuration: nil,
            sortOrder: 0
        ))
        let ticket = ShowAsset(
            showID: ticketShow.id,
            kind: .ticket,
            relativePath: "\(ticketShow.id.uuidString)/ticket/ticket.jpg"
        )

        let covers = FootprintCoverResolver.resolve(
            shows: [memoryShow, ticketShow, archiveShow],
            fragments: [fragment],
            assets: [ticket]
        )

        XCTAssertEqual(covers[memoryShow.id]?.badge, .memory)
        XCTAssertEqual(covers[ticketShow.id]?.badge, .keepsake)
        XCTAssertEqual(covers[archiveShow.id]?.badge, .archive)
        XCTAssertNotEqual(covers[memoryShow.id]?.ordinal, covers[archiveShow.id]?.ordinal)
        XCTAssertEqual(
            FootprintArchiveCoverLayout.variant(for: archiveShow.id),
            FootprintArchiveCoverLayout.variant(for: archiveShow.id)
        )
    }

    func testVenueArchiveBreaksCountTiesByLatestShow() throws {
        let earlier = try makeShow("早场", year: 2025, month: 4, durationHours: 2, venue: "滇池草坪")
        let later = try makeShow("晚场", year: 2026, month: 6, durationHours: 2, venue: "奥体中心体育馆")
        earlier.city = "昆明"
        later.city = "南京"
        earlier.markEnded(at: date(2025, 4, 10, 22))
        later.markEnded(at: date(2026, 6, 10, 22))

        let archive = FootprintArchiveBuilder.make(
            shows: [earlier, later],
            now: date(2026, 8, 1, 12),
            calendar: calendar
        )

        XCTAssertEqual(archive.venueArchiveItems.map(\.name), ["奥体中心体育馆", "滇池草坪"])
    }

    func testVenueRankItemIDsKeepCityIdentity() {
        let shanghai = FootprintVenueArchiveItem(
            name: "体育馆",
            count: 1,
            cities: ["上海"],
            showIDs: [UUID()],
            latestShowDate: date(2026, 6, 10)
        )
        let beijing = FootprintVenueArchiveItem(
            name: "体育馆",
            count: 1,
            cities: ["北京"],
            showIDs: [UUID()],
            latestShowDate: date(2026, 3, 10)
        )

        XCTAssertEqual(shanghai.rankItem.name, beijing.rankItem.name)
        XCTAssertNotEqual(shanghai.rankItem.id, beijing.rankItem.id)
    }

    func testDeletingJustEndedShowFromFootprintDoesNotCrashOnDetachedModel() async throws {
        let container = try ModelContainerFactory.make(isStoredInMemoryOnly: true)
        let context = container.mainContext
        let now = date(2026, 11, 16, 23)
        let show = try Show(
            name: "刚结束的演出",
            date: date(2026, 11, 16),
            startTime: date(2026, 11, 16, 19),
            endTime: date(2026, 11, 16, 22, 30),
            timeZoneIdentifier: calendar.timeZone.identifier,
            city: "上海",
            venueName: "Livehouse",
            artists: [ArtistSlot(name: "乐队")]
        )
        show.endedAt = date(2026, 11, 16, 22, 30)
        let selection = CurrentShowSelection(selectedShowID: show.id, isManual: false)
        context.insert(show)
        context.insert(selection)
        try context.save()

        let timeState = CurrentShowTimeState(show: show, calendar: calendar, now: now)
        XCTAssertEqual(timeState.kind, CurrentShowTimeKind.postShow)

        let initialArchive = FootprintArchiveBuilder.make(shows: [show], now: now, calendar: calendar)
        XCTAssertEqual(initialArchive.shows.count, 1)

        let session = CurrentShowSession(postShowRetentionDays: 3, calendar: calendar)
        XCTAssertEqual(session.selectCurrentShow(from: [show], manualSelection: selection, now: now)?.id, show.id)

        let effects = CurrentShowPostCommitEffects(
            reconcileNotifications: { _ in true },
            syncWidget: { _, _ in true }
        )
        let result = try await ShowDeletionCoordinator.delete(
            show,
            from: [show],
            selections: [selection],
            notificationStates: [],
            in: context,
            effects: effects
        )
        XCTAssertEqual(result, ShowDeletionResult.complete(didSync: true))
        XCTAssertFalse(show.isAttached)

        let staleViewShows = [show]
        let liveShows = staleViewShows.filter(\.isAttached)
        XCTAssertTrue(liveShows.isEmpty)

        let archiveAfterDelete = FootprintArchiveBuilder.make(shows: liveShows, now: now, calendar: calendar)
        XCTAssertEqual(archiveAfterDelete.shows.count, 0)

        let currentShowAfterDelete = session.selectCurrentShow(from: liveShows, manualSelection: selection, now: now)
        XCTAssertNil(currentShowAfterDelete)

        let upcoming = FootprintStagePolicy.upcoming(liveShows, archived: [], now: now)
        XCTAssertEqual(upcoming.count, 0)

        let marquee = FootprintStagePolicy.marquee(archived: [], allShows: liveShows, now: now, calendar: calendar)
        XCTAssertEqual(marquee.totalShows, 0)
        XCTAssertNil(marquee.nextShowID)
    }

    private func makeShow(_ name: String, year: Int, month: Int, durationHours: Int, artist: String = "艺人", venue: String = "MAO") throws -> Show {
        try Show(
            name: name,
            date: date(year, month, 10),
            startTime: date(year, month, 10, 20),
            endTime: date(year, month, 10, 20 + durationHours),
            timeZoneIdentifier: calendar.timeZone.identifier,
            city: "上海",
            venueName: venue,
            artists: [ArtistSlot(name: artist, avatarURL: nil)]
        )
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }
}

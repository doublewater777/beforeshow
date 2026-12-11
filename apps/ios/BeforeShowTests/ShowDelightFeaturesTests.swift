import Foundation
import XCTest
@testable import BeforeShow

final class ShowDelightFeaturesTests: XCTestCase {
    @MainActor
    func testShowExtrasStorePersistsSeatOnSaleFavoritesBuddyAndPhotos() {
        let suiteName = "ShowDelightFeaturesTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let showID = UUID()
        let onSale = Date(timeIntervalSince1970: 1_800_000_000)

        let store = ShowExtrasStore(defaults: defaults)
        store.setSeatNote("  内场 A区 3排 8座  ", for: showID)
        store.setOnSaleAt(onSale, for: showID)
        XCTAssertTrue(store.toggleFavoriteTrack("My Jinji", for: showID))
        store.setBuddyTimetable(
            BuddyTimetableSelection(buddyName: "小周", slotKeys: ["oasis@1000"]),
            for: showID
        )
        store.setDispersalPhotoAssetIDs(["a", "b", "c", "d"], for: showID)

        let reloaded = ShowExtrasStore(defaults: defaults)
        XCTAssertEqual(reloaded.seatNote(for: showID), "内场 A区 3排 8座")
        XCTAssertEqual(reloaded.onSaleAt(for: showID), onSale)
        XCTAssertEqual(reloaded.favoriteTrackTitles(for: showID), ["My Jinji"])
        XCTAssertEqual(reloaded.buddyTimetable(for: showID)?.buddyName, "小周")
        XCTAssertEqual(reloaded.dispersalPhotoAssetIDs(for: showID), ["a", "b", "c"])

        reloaded.markTicketSecured(for: showID)
        XCTAssertNil(reloaded.onSaleAt(for: showID))
        reloaded.removeExtras(for: showID)
        XCTAssertNil(reloaded.seatNote(for: showID))
    }

    func testShowWindowPhotoFinderSpansBeforeAndAfterShow() {
        let start = Date(timeIntervalSince1970: 1_780_000_000)
        let ended = start.addingTimeInterval(2 * 3_600)
        let window = ShowWindowPhotoFinder.timeWindow(start: start, end: nil, endedAt: ended)
        XCTAssertEqual(window.lowerBound, start.addingTimeInterval(-3_600))
        XCTAssertEqual(window.upperBound, ended.addingTimeInterval(3 * 3_600))
    }

    func testTourSetlistServiceDecodesSetlistFmAndFallbackPayloads() throws {
        let json = """
        {
          "ok": true,
          "source": "setlistfm",
          "tourName": "Infinity Sunset Tour",
          "sampleShowCount": 4,
          "songs": [
            {"title": "My Jinji", "playCount": 4},
            {"title": "Burgundy Red", "playCount": 3, "appleMusicSongID": "99123"}
          ]
        }
        """
        let result = try TourSetlistService.decode(from: Data(json.utf8))
        XCTAssertEqual(result.source, "setlistfm")
        XCTAssertEqual(result.tourName, "Infinity Sunset Tour")
        XCTAssertEqual(result.sampleShowCount, 4)
        XCTAssertEqual(result.songs.map(\.title), ["My Jinji", "Burgundy Red"])
        XCTAssertEqual(result.songs.last?.appleMusicSongID, "99123")
    }

    func testOnSaleCountdownFormatterHandlesDaysHoursMinutesAndPast() {
        let now = Date(timeIntervalSince1970: 1_780_000_000)
        let twoDays = ShowOnSaleCountdownFormatter.display(
            onSaleAt: now.addingTimeInterval(2 * 86_400 + 600),
            now: now
        )
        XCTAssertEqual(twoDays?.value, "02")
        XCTAssertEqual(twoDays?.isImminent, false)

        let thirtyMin = ShowOnSaleCountdownFormatter.display(
            onSaleAt: now.addingTimeInterval(30 * 60),
            now: now
        )
        XCTAssertEqual(thirtyMin?.value, "30")
        XCTAssertEqual(thirtyMin?.isImminent, true)

        XCTAssertNil(ShowOnSaleCountdownFormatter.display(onSaleAt: now.addingTimeInterval(-10), now: now))
    }

    func testTimetableBuddyAlignmentRoundTripsAndSummarizes() throws {
        let base = Date(timeIntervalSince1970: 1_780_000_000)
        let p1 = try TimetablePerformance(artistName: "落日飞车", startsAt: base, endsAt: base.addingTimeInterval(3_600))
        let p2 = try TimetablePerformance(artistName: "万能青年旅店", startsAt: base.addingTimeInterval(4_000), endsAt: base.addingTimeInterval(7_600))
        let p3 = try TimetablePerformance(artistName: "草东没有派对", startsAt: base.addingTimeInterval(8_000), endsAt: base.addingTimeInterval(11_600))
        p1.isInterested = true
        p2.isInterested = true
        p3.isInterested = false

        let code = TimetableBuddyAlignment.encode(buddyName: "阿林", performances: [p1, p2, p3])
        let decoded = TimetableBuddyAlignment.decode("快来看看我的音乐节排期：\(code)")
        XCTAssertEqual(decoded?.buddyName, "阿林")
        XCTAssertEqual(decoded?.slotKeys.count, 2)

        // Now flip local picks: p1 + p3 interested, p2 not
        p2.isInterested = false
        p3.isInterested = true
        let summary = TimetableBuddyAlignment.summarize(performances: [p1, p2, p3], buddy: decoded!)
        XCTAssertEqual(summary.together.map(\.artistName), ["落日飞车"])
        XCTAssertEqual(summary.mineOnly.map(\.artistName), ["草东没有派对"])
        XCTAssertEqual(summary.buddyOnly.map(\.artistName), ["万能青年旅店"])
    }
}

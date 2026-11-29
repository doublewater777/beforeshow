import XCTest
@testable import BeforeShow

final class ShowScreenshotEnglishTicketTests: XCTestCase {
    private var calendar: Calendar!

    override func setUp() {
        super.setUp()
        calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
    }

    func testUSTicketWithMonthNameAndPMTime() throws {
        let text = """
        9:41
        Phoebe Bridgers: The Reunion Tour
        Sat, Jun 14, 2026 · 8:00 PM
        Madison Square Garden
        Section 112 · Row 4
        """
        let draft = try XCTUnwrap(service("en_US").draft(fromRecognizedText: text))

        XCTAssertEqual(components(draft.date), [2026, 6, 14])
        XCTAssertEqual(hourMinute(draft.startTime), [20, 0])
        XCTAssertEqual(draft.venueName, "Madison Square Garden")
        XCTAssertEqual(draft.name, "Phoebe Bridgers: The Reunion Tour")
    }

    func testUKTicketWithDayFirstMonthNameAndLowercasePM() throws {
        let text = """
        Fontaines D.C.
        Friday 14th November 2026
        Doors 7:30pm
        O2 Academy Brixton
        """
        let draft = try XCTUnwrap(service("en_GB").draft(fromRecognizedText: text))

        XCTAssertEqual(components(draft.date), [2026, 11, 14])
        XCTAssertEqual(hourMinute(draft.startTime), [19, 30])
    }

    func testNumericDatesFollowTheReadersOrderUnlessUnambiguous() throws {
        XCTAssertEqual(components(try date("04/03/2026 20:00", locale: "en_US")), [2026, 4, 3])
        XCTAssertEqual(components(try date("04/03/2026 20:00", locale: "en_GB")), [2026, 3, 4])
        XCTAssertEqual(components(try date("14/06/2026 20:00", locale: "en_US")), [2026, 6, 14])
        XCTAssertEqual(components(try date("06/14/2026 20:00", locale: "en_GB")), [2026, 6, 14])
    }

    func testInvalidMonthNeverRollsIntoAnotherYear() {
        let draft = service("en_GB").draft(fromRecognizedText: "Gate 14/31\nThe Venue Hall")
        XCTAssertFalse(draft?.recognizedFields.contains(.date) ?? false)
    }

    func testTwelveOClockAMAndPM() throws {
        let midnight = try XCTUnwrap(service("en_US").draft(fromRecognizedText: "Night Set\nDec 31, 2026 12:00 AM"))
        XCTAssertEqual(hourMinute(midnight.startTime), [0, 0])
        let noon = try XCTUnwrap(service("en_US").draft(fromRecognizedText: "Day Set\nDec 31, 2026 12:30 PM"))
        XCTAssertEqual(hourMinute(noon.startTime), [12, 30])
    }

    func testChineseTicketDatesAreUnchanged() throws {
        let draft = try XCTUnwrap(service("zh_CN").draft(fromRecognizedText: "落日飞车巡回演唱会\n2026.07.03 19:30\n上海体育馆"))
        XCTAssertEqual(components(draft.date), [2026, 7, 3])
        XCTAssertEqual(hourMinute(draft.startTime), [19, 30])
    }

    private func service(_ locale: String) -> ShowScreenshotRecognitionService {
        ShowScreenshotRecognitionService(calendar: calendar, locale: Locale(identifier: locale))
    }

    private func date(_ text: String, locale: String) throws -> Date {
        let draft = try XCTUnwrap(service(locale).draft(fromRecognizedText: "Show\n\(text)"))
        XCTAssertTrue(draft.recognizedFields.contains(.date))
        return draft.date
    }

    private func components(_ date: Date) -> [Int] {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return [parts.year, parts.month, parts.day].compactMap { $0 }
    }

    private func hourMinute(_ date: Date?) -> [Int] {
        guard let date else { return [] }
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return [parts.hour, parts.minute].compactMap { $0 }
    }
}

final class ShowShareTextReaderTests: XCTestCase {
    func testSharedSentenceBecomesADraft() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let recognizer = ShowScreenshotRecognitionService(calendar: calendar, locale: Locale(identifier: "en_US"))
        let text = "Phoebe Bridgers at Madison Square Garden on Sat, Jun 14, 2026 8:00 PM https://www.bandsintown.com/e/1234567"

        let draft = try XCTUnwrap(ShowShareTextReader.draft(from: text, recognizer: recognizer))

        XCTAssertEqual(draft.name, "Phoebe Bridgers")
        XCTAssertEqual(draft.venueName, "Madison Square Garden")
        XCTAssertEqual(calendar.dateComponents([.month, .day], from: draft.date), DateComponents(month: 6, day: 14))
        XCTAssertEqual(draft.source, .link)
    }

    func testTextWithoutADateIsNotAShow() {
        XCTAssertNil(ShowShareTextReader.draft(from: "https://www.songkick.com/concerts/123"))
    }
}

final class ShareHandoffTests: XCTestCase {
    func testShareIsTakenOnceAndExpires() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "ShareHandoffTests"))
        defaults.removePersistentDomain(forName: "ShareHandoffTests")
        let now = Date(timeIntervalSince1970: 1_800_000_000)

        ShareHandoff.put("  https://dice.fm/event/abc  ", now: now, defaults: defaults)
        XCTAssertEqual(ShareHandoff.take(now: now.addingTimeInterval(60), defaults: defaults), "https://dice.fm/event/abc")
        XCTAssertNil(ShareHandoff.take(now: now.addingTimeInterval(60), defaults: defaults))

        ShareHandoff.put("https://dice.fm/event/old", now: now, defaults: defaults)
        XCTAssertNil(ShareHandoff.take(now: now.addingTimeInterval(ShareHandoff.lifetime + 1), defaults: defaults))
    }
}

final class CalendarShowCandidateTests: XCTestCase {
    private func candidate(_ title: String, location: String? = nil, url: URL? = nil, allDay: Bool = false) -> CalendarShowCandidate {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        return CalendarShowCandidate(id: title, title: title, start: start, end: start.addingTimeInterval(3 * 3600),
                                     isAllDay: allDay, location: location, timeZoneIdentifier: "America/New_York", url: url)
    }

    func testShowsAreToldApartFromEverydayEvents() {
        XCTAssertTrue(candidate("Phoebe Bridgers", location: "Madison Square Garden\n4 Pennsylvania Plaza, New York").isLikelyShow)
        XCTAssertTrue(candidate("Fontaines D.C.", url: URL(string: "https://www.ticketmaster.co.uk/event/1")).isLikelyShow)
        XCTAssertTrue(candidate("Glastonbury Festival").isLikelyShow)
        XCTAssertFalse(candidate("Dentist", location: "12 High St").isLikelyShow)
    }

    func testEventBecomesADraftInItsOwnZone() {
        let draft = candidate("Phoebe Bridgers", location: "Madison Square Garden\n4 Pennsylvania Plaza\nNew York").draft()

        XCTAssertEqual(draft.name, "Phoebe Bridgers")
        XCTAssertEqual(draft.venueName, "Madison Square Garden")
        XCTAssertEqual(draft.venueAddress, "4 Pennsylvania Plaza, New York")
        XCTAssertEqual(draft.timeZoneIdentifier, "America/New_York")
        XCTAssertNotNil(draft.startTime)
        XCTAssertTrue(draft.recognizedFields.contains(.venueName))
        XCTAssertNil(candidate("Festival Day", allDay: true).draft().startTime)
    }

    func testCalendarURLHelpsIdentifyShowsButStaysOutOfTheImportedDraft() throws {
        let event = candidate("Fontaines D.C.", url: try XCTUnwrap(URL(string: "https://www.ticketmaster.co.uk/event/1?private=example")))

        XCTAssertTrue(event.isLikelyShow)
        let draft = event.draft()
        XCTAssertEqual(draft.name, "Fontaines D.C.")
        XCTAssertNil(try draft.makeShow().sourceURL)
    }
}

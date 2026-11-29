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

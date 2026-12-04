import XCTest

@MainActor final class CurrentShowScrollTests: XCTestCase {
    func testLongPressReordersThePreShowSetlistAndSavesIt() {
        guard #available(iOS 27, *) else { return }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--seed-no-cover", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()

        let card = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "歌单")).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 20))
        let homeScroll = app.scrollViews.firstMatch
        for _ in 0..<6 where !card.isHittable { homeScroll.swipeUp() }
        card.tap()

        let suffix = UUID().uuidString.prefix(4)
        let titles = ["Opener \(suffix)", "Middle \(suffix)", "Closer \(suffix)"]
        let input = app.textFields["加一首"]
        XCTAssertTrue(input.waitForExistence(timeout: 5))
        for title in titles {
            input.tap()
            input.typeText(title + "\n")
        }
        let scroll = app.scrollViews["show.setlist.scroll"]
        let rows = scroll.staticTexts.matching(identifier: "show.setlist.song")
        let first = rows.matching(NSPredicate(format: "label == %@", titles[0])).firstMatch
        let last = rows.matching(NSPredicate(format: "label == %@", titles[2])).firstMatch
        for _ in 0..<6 where !last.isHittable { scroll.swipeUp() }
        XCTAssertTrue(first.isHittable && last.isHittable)
        let start = first.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let destination = last.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9))
        start.press(forDuration: 0.65, thenDragTo: destination, withVelocity: .slow, thenHoldForDuration: 0.3)
        XCTAssertGreaterThan(first.frame.midY, last.frame.midY)

        app.buttons["完成"].tap()
        XCTAssertTrue(scroll.waitForNonExistence(timeout: 5))
        card.tap()
        XCTAssertTrue(scroll.waitForExistence(timeout: 5))
        for _ in 0..<6 where !first.isHittable { scroll.swipeUp() }
        XCTAssertTrue(first.isHittable && last.isHittable)
        XCTAssertGreaterThan(first.frame.midY, last.frame.midY)
    }

    func testFollowUpRowAllowsVerticalScrollingAndHorizontalReveal() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--seed-app-store-screenshots", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()

        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "潮汐 Livehouse")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 20))
        let scroll = app.scrollViews.firstMatch
        for _ in 0..<5 {
            if row.isHittable && row.frame.midY < app.windows.firstMatch.frame.height - 130 { break }
            scroll.swipeUp()
        }
        XCTAssertTrue(row.isHittable)
        let before = row.frame.midY
        let start = row.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0, thenDragTo: start.withOffset(CGVector(dx: 0, dy: 180)))
        XCTAssertGreaterThan(row.frame.midY, before + 40, "Dragging down from a follow-up row must scroll the page")

        for _ in 0..<5 {
            if row.isHittable && row.frame.midY < app.windows.firstMatch.frame.height - 130 { break }
            scroll.swipeUp()
        }
        let pin = app.buttons["设为当前"]
        row.swipeLeft()
        XCTAssertTrue(pin.waitForExistence(timeout: 3), "Horizontal swipes must still reveal the pin action")
        // A tap on the open row closes it without navigating.
        row.tap()
        XCTAssertFalse(pin.isHittable)
        XCTAssertFalse(app.navigationBars["现场详情"].exists)

        // A plain tap still opens the show's detail.
        row.tap()
        XCTAssertTrue(app.navigationBars["现场详情"].waitForExistence(timeout: 5))
        app.navigationBars["现场详情"].buttons.firstMatch.tap()
        XCTAssertTrue(row.waitForExistence(timeout: 5))

        // Setting it current moves it out of the follow-up list.
        row.swipeLeft()
        XCTAssertTrue(pin.waitForExistence(timeout: 3))
        // Every follow-up row carries its own pin button; tap the revealed one.
        let pins = app.buttons.matching(NSPredicate(format: "label == %@", "设为当前")).allElementsBoundByIndex
        try XCTUnwrap(pins.first { abs($0.frame.midY - row.frame.midY) < row.frame.height / 2 }).tap()
        let followUpRow = app.buttons.matching(NSPredicate(
            format: "label CONTAINS %@ AND label CONTAINS %@", "潮汐 Livehouse · 杭州站", "天后"
        )).firstMatch
        XCTAssertTrue(followUpRow.waitForNonExistence(timeout: 5), "The new current show must leave the follow-up list")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "现场封面，潮汐 Livehouse · 杭州站")).firstMatch.exists)
    }
}

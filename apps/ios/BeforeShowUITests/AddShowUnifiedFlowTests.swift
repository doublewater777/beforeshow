import XCTest

@MainActor
final class AddShowUnifiedFlowTests: XCTestCase {
    func testAddShowKeepsCleanPasteEntryAndTicketingPlatformGuide() throws {
        continueAfterFailure = false
        executionTimeAllowance = 120

        let app = XCUIApplication()
        app.launchArguments = [
            "-has_completed_feature_onboarding_v1", "YES",
            "-addShow.hasSeenLinkGuide", "YES",
            "-AppleLanguages", "(zh-Hans)",
            "-AppleLocale", "zh_CN"
        ]
        app.launch()

        let addButton = app.buttons["添加现场"].firstMatch
        XCTAssertTrue(addButton.waitForExistence(timeout: 20), "Home Add Show button should exist")
        addButton.tap()

        // 1. Clean Add Show entry UI: paste ticket link card + screenshot/manual buttons
        XCTAssertTrue(app.staticTexts["粘贴购票链接"].waitForExistence(timeout: 10), "Original paste link card should exist")
        XCTAssertTrue(app.buttons["粘贴链接"].exists)
        XCTAssertTrue(app.buttons["手动填写"].exists)
        let openGuide = app.buttons["addShow.openGuide"]
        XCTAssertTrue(openGuide.exists, "Ticketing platforms guide entry should exist")
        attachScreenshot(app, name: "01-paste-link-entry")

        // 2. Ticketing platform sheet lists ticketing platforms without retired in-app catalog
        openGuide.tap()
        XCTAssertTrue(app.buttons["秀动"].waitForExistence(timeout: 10), "ShowStart card should appear")
        XCTAssertTrue(app.buttons["大麦"].exists, "Damai card should appear")
        XCTAssertFalse(app.buttons["addShow.guide.approvedCatalog"].exists, "Retired in-app catalog card should not appear")
        attachScreenshot(app, name: "02-ticketing-platforms")
    }

    private func attachScreenshot(_ app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

import XCTest

@MainActor
final class AddShowUnifiedFlowTests: XCTestCase {
    func testAddShowKeepsCleanPasteEntryAndPlacesCatalogBesideTicketingPlatforms() throws {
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

        // 1. Original clean Add Show entry UI: paste ticket link card + screenshot/manual buttons
        XCTAssertTrue(app.staticTexts["粘贴购票链接"].waitForExistence(timeout: 10), "Original paste link card should exist")
        XCTAssertTrue(app.buttons["粘贴链接"].exists)
        XCTAssertTrue(app.buttons["手动填写"].exists)
        let openGuide = app.buttons["addShow.openGuide"]
        XCTAssertTrue(openGuide.exists, "Ticketing platforms guide entry should exist")
        XCTAssertFalse(app.buttons["addShow.catalog.location"].exists, "Entry view should not embed catalog inline")
        attachScreenshot(app, name: "01-paste-link-entry")

        // 2. Ticketing platform sheet places BeforeShow Catalog alongside ShowStart / Damai
        openGuide.tap()
        let catalogCard = app.buttons["addShow.guide.approvedCatalog"]
        XCTAssertTrue(catalogCard.waitForExistence(timeout: 10), "Self-built catalog card should sit alongside ticketing platforms")
        XCTAssertTrue(app.buttons["秀动"].exists, "ShowStart card should appear alongside catalog")
        XCTAssertTrue(app.buttons["大麦"].exists, "Damai card should appear alongside catalog")
        attachScreenshot(app, name: "02-platforms-with-catalog")

        // 3. Tapping the catalog card pushes the native city-located catalog browser
        catalogCard.tap()
        let searchField = app.textFields["addShow.catalog.search"]
        XCTAssertTrue(searchField.waitForExistence(timeout: 10), "Native catalog search field should exist")
        XCTAssertTrue(app.buttons["addShow.catalog.location"].exists)
        XCTAssertTrue(app.buttons["addShow.catalog.cityMenu"].exists)
        XCTAssertTrue(app.buttons["addShow.catalog.setlistFilter"].exists)
        Thread.sleep(forTimeInterval: 3.0)
        attachScreenshot(app, name: "03-native-catalog")

        // 4. Search SHQT and select the double-bill show -> lands in unified confirmation form
        searchField.tap()
        searchField.typeText("SHQT")
        Thread.sleep(forTimeInterval: 2.0)

        let doubleBillRow = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "SHQT")).firstMatch
        XCTAssertTrue(doubleBillRow.waitForExistence(timeout: 10), "SHQT double-bill row should appear")
        doubleBillRow.tap()

        let backButton = app.navigationBars["添加现场"].buttons["返回"]
        XCTAssertTrue(backButton.waitForExistence(timeout: 10), "Confirmation screen should show back button")
        XCTAssertTrue(app.staticTexts["基本信息"].waitForExistence(timeout: 5), "Unified confirmation form should appear")
        Thread.sleep(forTimeInterval: 1.5)
        attachScreenshot(app, name: "04-unified-confirmation")

        // 5. Back returns to clean paste-link entry
        backButton.tap()
        XCTAssertTrue(app.staticTexts["粘贴购票链接"].waitForExistence(timeout: 5))
    }

    private func attachScreenshot(_ app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

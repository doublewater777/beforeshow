import XCTest

@MainActor
final class AddShowUnifiedFlowTests: XCTestCase {
    func testUnifiedAddShowFusesCatalogLocationAndConfirmationForm() throws {
        continueAfterFailure = false
        executionTimeAllowance = 120

        let app = XCUIApplication()
        app.launchArguments = [
            "-has_completed_feature_onboarding_v1", "YES",
            "-AppleLanguages", "(zh-Hans)",
            "-AppleLocale", "zh_CN"
        ]
        app.launch()

        let addButton = app.buttons["添加现场"].firstMatch
        XCTAssertTrue(addButton.waitForExistence(timeout: 20), "Home Add Show button should exist")
        addButton.tap()

        // 1. Unified entry screen: search/link input + quick actions + inline catalog on ONE sheet
        let searchOrLink = app.textFields["addShow.unifiedSearchOrLink"]
        XCTAssertTrue(searchOrLink.waitForExistence(timeout: 10), "Unified search/link input should exist")
        XCTAssertTrue(app.buttons["addShow.pasteLink"].exists)
        XCTAssertTrue(app.buttons["addShow.manual"].exists)
        XCTAssertTrue(app.buttons["addShow.catalog.location"].exists)
        XCTAssertTrue(app.buttons["addShow.catalog.cityMenu"].exists)
        XCTAssertTrue(app.buttons["addShow.catalog.setlistFilter"].exists)

        // Allow portraits and location resolution to settle
        Thread.sleep(forTimeInterval: 3.0)
        attachScreenshot(app, name: "01-unified-entry")

        // 2. Live search in the unified bar filters the inline catalog directly
        searchOrLink.tap()
        searchOrLink.typeText("SHQT")
        Thread.sleep(forTimeInterval: 2.0)

        let doubleBillRow = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "SHQT")).firstMatch
        XCTAssertTrue(doubleBillRow.waitForExistence(timeout: 10), "SHQT double-bill catalog row should appear")
        attachScreenshot(app, name: "02-search-double-bill")

        // 3. Tapping a catalog show lands directly on the unified ShowDraftFormFields confirmation screen
        doubleBillRow.tap()
        let backButton = app.navigationBars["添加现场"].buttons["返回"]
        XCTAssertTrue(backButton.waitForExistence(timeout: 10), "Confirmation screen should show back button")
        XCTAssertFalse(app.otherElements["addShow.catalogReview"].exists, "Legacy duplicate catalogReview wrapper must not exist")
        XCTAssertTrue(app.staticTexts["基本信息"].waitForExistence(timeout: 5), "Unified form card 基本信息 should be visible")
        Thread.sleep(forTimeInterval: 1.5)
        attachScreenshot(app, name: "03-unified-confirmation")

        // 4. Returning goes back to the unified entry screen with search state intact
        backButton.tap()
        XCTAssertTrue(searchOrLink.waitForExistence(timeout: 5))
    }

    private func attachScreenshot(_ app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

import XCTest

final class PrivacyUITests: XCTestCase {
    private func launch() -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication(); app.launchArguments = ["-goofy-ui-testing", UUID().uuidString]; app.launch()
        XCTAssertTrue(app.buttons["dashboardFAB"].waitForExistence(timeout: 20)); return app
    }
    private func openTool(_ app: XCUIApplication, _ title: String) {
        app.buttons["dashboardToolsButton"].tap(); app.buttons[title].tap()
    }
    private func reach(_ app: XCUIApplication, _ element: XCUIElement, up: Bool = true) {
        for _ in 0..<8 { if element.isHittable { return }; if up { app.swipeUp() } else { app.swipeDown() } }
        XCTAssertTrue(element.isHittable)
    }
    private func close(_ app: XCUIApplication) {
        for _ in 0..<6 {
            if app.buttons["dashboardFAB"].isHittable { return }
            let done = app.buttons["dashboardToolDone"]
            if done.isHittable { done.tap() }
            else { app.navigationBars.buttons.element(boundBy: 0).tap() }
        }
        XCTAssertTrue(app.buttons["dashboardFAB"].waitForExistence(timeout: 5))
    }

    func testWaterUndoLocalPolicyAndRestorePickerCancel() {
        let app = launch()
        app.buttons["dashboard-health"].press(forDuration: 0.8)
        let water = app.buttons["logWaterButton"]
        XCTAssertTrue(water.waitForExistence(timeout: 5)); water.tap()
        XCTAssertTrue(water.label.contains("0.15 L"))
        app.buttons["undoWaterButton"].tap()
        XCTAssertTrue(water.label.contains("0 L"))
        XCTAssertFalse(app.buttons["undoWaterButton"].isEnabled)
        close(app)
        openTool(app, "About, data and export")
        let policy = app.buttons["privacyPolicyLink"]; reach(app, policy); policy.tap()
        XCTAssertTrue(app.webViews.firstMatch.waitForExistence(timeout: 5))
        let heading = app.webViews.descendants(matching: .any)
            .matching(NSPredicate(format: "label == %@", "Goofy privacy policy")).firstMatch
        XCTAssertTrue(heading.waitForExistence(timeout: 5))
        app.navigationBars.buttons.element(boundBy: 0).tap()
        let restore = app.buttons["restoreBackupButton"]; reach(app, restore, up: false); restore.tap()
        let cancel = app.buttons["Cancel"]
        // The system document provider can launch separately on its first use.
        XCTAssertTrue(cancel.waitForExistence(timeout: 20))
        cancel.tap()
        XCTAssertTrue(restore.waitForExistence(timeout: 5))
    }

    func testReflectionDeletionRemovesTextFromJournalAndArchive() {
        let app = launch(); let secret = "Private UI reflection to erase"
        openTool(app, "Habits and reflection")
        app.buttons["dailyReflectionLink"].tap()
        let editor = app.textViews["reflectionTextEditor"]
        XCTAssertTrue(editor.waitForExistence(timeout: 5)); editor.tap(); editor.typeText(secret)
        app.buttons["saveReflectionButton"].tap()
        let saved = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'savedReflection-' ")).firstMatch
        XCTAssertTrue(saved.waitForExistence(timeout: 5)); saved.tap()
        app.buttons["deleteReflectionButton"].tap()
        app.alerts.buttons["Delete reflection"].tap()
        XCTAssertFalse(saved.exists)
        close(app)
        openTool(app, "Archive")
        XCTAssertFalse(app.staticTexts[secret].exists)
    }

    func testErasureRequiresConsentAndErasesLocalTracker() {
        let app = launch(); app.buttons["dashboard-health"].press(forDuration: 0.8); app.buttons["logWaterButton"].tap(); close(app)
        openTool(app, "About, data and export")
        let archive = app.buttons["eraseArchiveButton"]; reach(app, archive); archive.tap()
        XCTAssertTrue(app.alerts["Erase archive and workout records?"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.alerts.staticTexts.containing(NSPredicate(format: "label CONTAINS 'fitness progress'")).firstMatch.exists)
        app.alerts.buttons["Cancel"].tap()
        let erase = app.buttons["eraseAllDataButton"]; reach(app, erase); erase.tap()
        app.alerts.buttons["Cancel"].tap()
        erase.tap(); app.alerts.buttons.matching(identifier: "confirmEraseAllData").firstMatch.tap()
        close(app)
        app.buttons["dashboard-health"].press(forDuration: 0.8)
        XCTAssertTrue(app.buttons["logWaterButton"].label.contains("0 L"))
        XCTAssertFalse(app.buttons["undoWaterButton"].isEnabled)
    }
}

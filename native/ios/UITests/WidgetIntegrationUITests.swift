import XCTest

final class WidgetIntegrationUITests: XCTestCase {
    private func launch() -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication(); app.launchArguments = ["-goofy-ui-testing", UUID().uuidString]; app.launch()
        XCTAssertTrue(app.buttons["dashboardFAB"].waitForExistence(timeout: 20)); return app
    }
    private func openProgress(_ app: XCUIApplication) {
        let panel = app.descendants(matching: .any).matching(identifier: "dashboardProgressButton").firstMatch
        XCTAssertTrue(panel.waitForExistence(timeout: 5)); panel.tap()
        XCTAssertTrue(app.buttons["progressFitnessToggle"].waitForExistence(timeout: 5))
    }
    private func closeTool(_ app: XCUIApplication) {
        for _ in 0..<6 {
            if app.buttons["dashboardFAB"].isHittable { return }
            if app.buttons["dashboardToolDone"].isHittable { app.buttons["dashboardToolDone"].tap() }
            else { app.navigationBars.buttons.element(boundBy: 0).tap() }
        }
        XCTAssertTrue(app.buttons["dashboardFAB"].waitForExistence(timeout: 5))
    }
    private func balance(_ app: XCUIApplication) -> String {
        app.descendants(matching: .any).matching(identifier: "pointBalance").firstMatch.label
    }
    func testFitnessVisibilityPersistsWithoutChangingPoints() {
        let app = launch()
        openProgress(app)
        let toggle = app.buttons["progressFitnessToggle"]
        XCTAssertEqual(toggle.value as? String, "On")
        toggle.tap(); XCTAssertEqual(toggle.value as? String, "Off")
        XCTAssertFalse(app.descendants(matching: .any).matching(identifier: "fitnessProgress").firstMatch.exists)
        app.buttons["dashboardPopupClose"].tap()
        app.terminate(); app.launch() // Same explicit UUID sandbox arguments.
        openProgress(app)
        XCTAssertEqual(toggle.value as? String, "Off")
        toggle.tap(); XCTAssertEqual(toggle.value as? String, "On")
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "fitnessProgress").firstMatch.exists)
        XCTAssertEqual(balance(app), "0 points")
    }
    func testAboutFitnessSettingMatchesDetailsAndKeepsTasks() {
        let app = launch()
        app.buttons["dashboardFAB"].tap(); app.buttons["dashboardAddButton"].tap()
        let title = app.descendants(matching: .any)["taskTitleField"]
        XCTAssertTrue(title.waitForExistence(timeout: 5)); title.tap(); title.typeText("Keep my plan")
        app.buttons["saveTaskButton"].tap()
        app.buttons["dashboardToolsButton"].tap(); app.buttons["About, data and export"].tap()
        let setting = app.switches["fitnessVisibilityToggle"]
        for _ in 0..<5 { if setting.isHittable { break }; app.swipeUp() }
        XCTAssertTrue(setting.isHittable); XCTAssertEqual(setting.value as? String, "1")
        setting.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap(); XCTAssertEqual(setting.value as? String, "0")
        closeTool(app)
        openProgress(app); XCTAssertEqual(app.buttons["progressFitnessToggle"].value as? String, "Off")
        app.buttons["dashboardPopupClose"].tap()
        app.buttons["allTasksCard"].tap()
        XCTAssertTrue(app.staticTexts["Keep my plan"].waitForExistence(timeout: 5))
    }
}

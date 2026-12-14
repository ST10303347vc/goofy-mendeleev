import XCTest

final class WeightUITests: XCTestCase {
    private func launch(token: String = UUID().uuidString, fixture: Bool = false) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-goofy-ui-testing", token] + (fixture ? ["-goofy-weight-fixture"] : [])
        app.launch(); XCTAssertTrue(app.buttons["dashboardFAB"].waitForExistence(timeout: 20)); return app
    }
    private func capture(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot()); attachment.name = name; attachment.lifetime = .keepAlways; add(attachment)
    }
    func testLogWeightCancelUnitsRestartAndDelete() {
        let token = UUID().uuidString
        let app = launch(token: token)
        app.buttons["dashboardFAB"].tap(); capture(app, "Weight-plus-menu")
        XCTAssertFalse(app.buttons["dashboardLogWeight"].exists)
        app.buttons["dashboardFAB"].tap()
        app.buttons["dashboard-health"].press(forDuration: 0.8)
        app.buttons["bodyWeightRow"].tap()
        XCTAssertEqual(app.buttons["weightTarget"].label, "Set goal")
        app.buttons["weightTarget"].tap()
        app.textFields["weightAmount"].tap(); app.textFields["weightAmount"].typeText("82")
        app.buttons["weightSave"].tap()
        XCTAssertTrue(app.buttons["weightTarget"].label.contains("82"))
        app.buttons["trendLogWeight"].tap()
        XCTAssertTrue(app.textFields["weightAmount"].waitForExistence(timeout: 5)); capture(app, "Weight-log-editor")
        XCTAssertFalse(app.buttons["weightSave"].isEnabled)
        app.textFields["weightAmount"].tap(); app.textFields["weightAmount"].typeText("80")
        app.buttons["weightDate"].tap()
        XCTAssertTrue(app.datePickers["weightDatePicker"].waitForExistence(timeout: 5))
        let day = Calendar.current.component(.day, from: Date())
        let wheel = app.pickerWheels.matching(NSPredicate(format: "value == %@", String(day))).firstMatch
        if day > 1 { XCTAssertTrue(wheel.exists); wheel.adjust(toPickerWheelValue: String(day - 1)) }
        capture(app, "Weight-date-picker")
        XCTAssertTrue(app.buttons["weightDateDone"].isHittable)
        app.buttons["weightDateDone"].tap()
        XCTAssertEqual(app.textFields["weightAmount"].value as? String, "80")
        app.textFields["weightAmount"].tap()
        let visibleKey = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hittable == true"), object: app.keys["5"])
        XCTAssertEqual(XCTWaiter.wait(for: [visibleKey], timeout: 5), .completed)
        capture(app, "Weight-keyboard-clearance")
        app.buttons["weightUnit-lb"].tap()
        XCTAssertTrue(app.textFields["weightAmount"].value as? String == "176.37")
        app.buttons["weightSave"].tap()
        XCTAssertTrue(app.buttons["weightClose"].waitForExistence(timeout: 5))
        app.terminate(); app.launch()
        XCTAssertTrue(app.buttons["dashboardFAB"].waitForExistence(timeout: 20))
        app.buttons["dashboard-health"].press(forDuration: 0.8)
        XCTAssertTrue(app.buttons["bodyWeightRow"].waitForExistence(timeout: 5)); capture(app, "Weight-body-summary")
        app.buttons["bodyWeightRow"].tap()
        app.buttons["weightShowHistory"].tap()
        let history = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'weightHistory-' ")).firstMatch
        XCTAssertTrue(history.waitForExistence(timeout: 5))
        let formatter = DateFormatter(); formatter.locale = Locale(identifier: "en_US_POSIX"); formatter.dateFormat = "yyyy-MM-dd"
        let chosen = day > 1 ? Calendar.current.date(byAdding: .day, value: -1, to: Date())! : Date()
        XCTAssertEqual(history.identifier, "weightHistory-" + formatter.string(from: chosen))
        capture(app, "Weight-single-history")
        history.tap(); capture(app, "Weight-edit-history")
        let amount = app.textFields["weightAmount"]
        amount.tap()
        let count = (amount.value as? String)?.count ?? 0
        amount.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: count) + "180")
        app.buttons["weightSave"].tap()
        XCTAssertTrue(history.label.contains("180"))
        history.tap(); app.buttons["weightCancel"].tap()
        let delete = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'weightDelete-' ")).firstMatch
        delete.tap(); app.alerts.buttons["Delete weight"].tap()
        XCTAssertFalse(history.exists)
    }
    func testPopulatedTrendTargetAndHistoryWithFitnessHidden() {
        let app = launch(fixture: true)
        app.buttons["dashboard-health"].press(forDuration: 0.8)
        XCTAssertTrue(app.buttons["bodyWeightRow"].waitForExistence(timeout: 5)); capture(app, "Weight-populated-body")
        XCTAssertFalse(app.buttons["muscleListLink"].exists)
        app.buttons["bodyWorkoutsButton"].tap()
        XCTAssertTrue(app.buttons["muscleListLink"].waitForExistence(timeout: 5))
        let workoutsTitle = app.staticTexts["workoutsTitle"]
        XCTAssertTrue(workoutsTitle.exists)
        XCTAssertEqual(workoutsTitle.frame.midX, app.frame.midX, accuracy: 1)
        XCTAssertEqual(app.buttons["bodyWorkoutsDone"].label, "Body")
        capture(app, "Weight-workouts-muscles")
        let titleY = workoutsTitle.frame.minY
        app.swipeUp()
        XCTAssertEqual(workoutsTitle.frame.minY, titleY, accuracy: 1)
        XCTAssertTrue(app.buttons["bodyWorkoutsDone"].isHittable)
        capture(app, "Weight-workouts-header-scrolled")
        app.buttons["muscleListLink"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["accessibleMuscleList"].waitForExistence(timeout: 5)); capture(app, "Weight-muscle-estimates")
        app.navigationBars.buttons.firstMatch.tap()
        app.buttons["bodyWorkoutsDone"].tap()
        XCTAssertTrue(app.buttons["bodyWeightRow"].waitForExistence(timeout: 5))
        app.buttons["bodyWeightRow"].tap()
        XCTAssertTrue(app.buttons["weightTarget"].waitForExistence(timeout: 5)); capture(app, "Weight-month-target-trend")
        app.buttons["Week"].tap(); capture(app, "Weight-week-trend")
        app.buttons["Year"].tap(); capture(app, "Weight-year-trend")
        XCTAssertFalse(app.buttons["Edit goal"].exists)
        app.buttons["weightTarget"].tap(); capture(app, "Weight-target-editor")
        XCTAssertTrue(app.textFields["weightAmount"].exists)
        app.buttons["weightCancel"].tap()
        app.buttons["trendLogWeight"].tap()
        XCTAssertTrue(app.textFields["weightAmount"].waitForExistence(timeout: 5)); capture(app, "Weight-plus-log-editor")
        app.buttons["weightCancel"].tap()
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'weightHistory-' ")).firstMatch.exists)
        app.buttons["weightShowHistory"].tap()
        XCTAssertTrue(app.buttons["weightHistoryClose"].waitForExistence(timeout: 5)); capture(app, "Weight-dated-history")
        let row = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'weightHistory-' ")).firstMatch
        if !row.isHittable { app.swipeUp() }
        row.tap(); capture(app, "Weight-populated-edit")
        XCTAssertTrue(app.textFields["weightAmount"].exists)
        app.buttons["weightCancel"].tap()
        app.buttons["weightHistoryClose"].tap()
        app.buttons["weightClose"].tap()
        app.buttons["dashboardToolDone"].tap()
        XCTAssertTrue(app.buttons["dashboardFAB"].waitForExistence(timeout: 5))
        app.buttons["dashboardToolsButton"].tap()
        app.buttons["Body and recovery"].tap()
        XCTAssertTrue(app.buttons["bodyWeightRow"].waitForExistence(timeout: 5))
        app.buttons["dashboardToolDone"].tap()
        XCTAssertTrue(app.buttons["dashboardFAB"].waitForExistence(timeout: 5))
    }
}

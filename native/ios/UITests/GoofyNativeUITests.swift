import XCTest

final class GoofyNativeUITests: XCTestCase {
    func testManualWorkflowAndRestartPersistence() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-goofy-ui-testing", UUID().uuidString]
        app.launch()
        XCTAssertTrue(app.buttons["Add task"].waitForExistence(timeout: 10))
        app.buttons["Add task"].tap()
        let title = app.descendants(matching: .any)["taskTitleField"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        title.tap(); title.typeText("Write first draft")
        app.buttons["saveTaskButton"].tap()
        let complete = app.buttons["Complete Write first draft and its steps"]
        XCTAssertTrue(complete.waitForExistence(timeout: 5))
        complete.tap()
        XCTAssertEqual(app.otherElements["pointBalance"].label, "2 points")
        app.terminate(); app.launch()
        XCTAssertTrue(app.otherElements["pointBalance"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.otherElements["pointBalance"].label, "2 points")
        app.tabBars.buttons["Tasks"].tap()
        app.segmentedControls.buttons["Completed"].tap()
        app.buttons["Reopen Write first draft and its steps"].tap()
        app.tabBars.buttons["Today"].tap()
        XCTAssertEqual(app.otherElements["pointBalance"].label, "0 points")
        for _ in 0..<10 { app.buttons["logWaterButton"].tap() }
        XCTAssertEqual(app.otherElements["pointBalance"].label, "1 point")
        app.swipeUp()
        app.buttons["Add a daily habit"].tap()
        let habit = app.textFields["Habit name"]
        XCTAssertTrue(habit.waitForExistence(timeout: 5))
        habit.tap(); habit.typeText("Stretch")
        app.buttons["Save"].tap()
        let checkIn = app.buttons["Check in to Stretch today"]
        XCTAssertTrue(checkIn.waitForExistence(timeout: 5)); checkIn.tap()
        XCTAssertTrue(app.buttons["Undo today's Stretch check-in"].exists)
        app.buttons["Undo today's Stretch check-in"].tap()
        XCTAssertTrue(app.buttons["Check in to Stretch today"].exists)
        app.buttons["dailyReflectionLink"].tap()
        let reflection = app.textViews["Daily reflection"]
        XCTAssertTrue(reflection.waitForExistence(timeout: 5))
        reflection.tap(); reflection.typeText("A useful first step.")
        app.buttons["Save"].tap()
        app.tabBars.buttons["Archive"].tap()
        XCTAssertTrue(app.staticTexts["Daily reflection"].waitForExistence(timeout: 5))
        app.terminate(); app.launch()
        XCTAssertEqual(app.otherElements["pointBalance"].label, "1 point")
        app.swipeUp()
        XCTAssertTrue(app.staticTexts["A useful first step."].exists)
    }
}

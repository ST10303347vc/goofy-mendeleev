import XCTest

final class GoofyNativeUITests: XCTestCase {
    private func launch() -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-goofy-ui-testing", UUID().uuidString]
        app.launch()
        XCTAssertTrue(app.buttons["dashboardFAB"].waitForExistence(timeout: 20))
        return app
    }
    private func pointBalance(_ app: XCUIApplication) -> XCUIElement { app.descendants(matching: .any)["pointBalance"] }
    private func saveTask(_ app: XCUIApplication, title: String, priority: Bool = false, notes: String? = nil) {
        let field = app.descendants(matching: .any)["taskTitleField"]
        XCTAssertTrue(field.waitForExistence(timeout: 5)); field.tap(); field.typeText(title)
        if let notes { app.textFields["Notes"].tap(); app.textFields["Notes"].typeText(notes) }
        if priority {
            let toggle = app.switches["Priority"]
            for _ in 0..<4 { if toggle.isHittable { break }; app.swipeUp() }
            if toggle.value as? String != "1" { toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap() }
            XCTAssertEqual(toggle.value as? String, "1")
        }
        app.buttons["saveTaskButton"].tap()
    }
    private func closeTool(_ app: XCUIApplication) {
        for _ in 0..<4 {
            if app.buttons["dashboardToolDone"].isHittable { app.buttons["dashboardToolDone"].tap(); return }
            app.navigationBars.buttons.element(boundBy: 0).tap()
        }
        XCTFail("Missing tool close action")
    }
    private func openAdd(_ app: XCUIApplication) { app.buttons["dashboardFAB"].tap(); app.buttons["dashboardAddButton"].tap() }
    private func openAI(_ app: XCUIApplication) { app.buttons["dashboardFAB"].tap(); app.buttons["dashboardAIButton"].tap() }
    private func openTool(_ app: XCUIApplication, _ title: String) { app.buttons["dashboardToolsButton"].tap(); app.buttons[title].tap() }
    private func screenshot(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot()); attachment.name = name; attachment.lifetime = .keepAlways; add(attachment)
    }

    func testHomeSwipesOpenTasksAndBody() throws {
        let app = launch()
        let body = app.buttons["dashboard-health"]
        let card = app.buttons["allTasksCard"]
        let start = card.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 1))
            .withOffset(CGVector(dx: 0, dy: 30))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 40, dy: 0)),
                    withVelocity: .slow, thenHoldForDuration: 0.4)
        let settledHome = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hittable == true"), object: body)
        XCTAssertEqual(XCTWaiter.wait(for: [settledHome], timeout: 3), .completed)
        XCTAssertFalse(app.navigationBars["Tasks"].exists)
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: app.frame.width * 0.53, dy: 0)),
                    withVelocity: .slow, thenHoldForDuration: 0.6)
        XCTAssertTrue(app.navigationBars["Tasks"].waitForExistence(timeout: 5))
        closeTool(app)
        let leftSwipeStart = body.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3))
        leftSwipeStart.press(forDuration: 0.05, thenDragTo: leftSwipeStart.withOffset(CGVector(dx: -app.frame.width * 0.5, dy: 0)))
        XCTAssertTrue(app.otherElements["bodyFrontMap"].waitForExistence(timeout: 5))
        closeTool(app)
        XCTAssertTrue(body.isHittable)
        XCTAssertEqual(body.label, "Body, front view")
        screenshot(app, "Home-two-columns")
        body.press(forDuration: 0.8)
        XCTAssertTrue(app.otherElements["bodyFrontMap"].waitForExistence(timeout: 5))
    }

    func testHomeBodyAtAccessibilitySize() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-goofy-ui-testing", UUID().uuidString,
                               "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launch()
        let body = app.buttons["dashboard-health"]
        for _ in 0..<5 {
            if body.isHittable { break }
            app.swipeUp()
        }
        XCTAssertTrue(body.isHittable)
        screenshot(app, "Home-two-columns-accessibility")
        let leftSwipeStart = body.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3))
        leftSwipeStart.press(forDuration: 0.05, thenDragTo: leftSwipeStart.withOffset(CGVector(dx: -app.frame.width * 0.5, dy: 0)))
        XCTAssertTrue(app.otherElements["bodyFrontMap"].waitForExistence(timeout: 5))
    }

    func testMarkupGearHistoryProgressAndBodyGestures() throws {
        let app = launch()
        XCTAssertEqual(app.scrollViews.count, 0)
        screenshot(app, "Markup-home")
        let body = app.buttons["dashboard-health"]
        XCTAssertEqual(body.label, "Body, front view")
        body.tap()
        XCTAssertEqual(body.label, "Body, back view")
        screenshot(app, "Markup-body-back")
        body.press(forDuration: 0.8)
        XCTAssertTrue(app.otherElements["bodyFrontMap"].waitForExistence(timeout: 5))
        screenshot(app, "Markup-body-details")
        closeTool(app)
        app.buttons["dashboardToolsButton"].tap()
        XCTAssertTrue(app.buttons["progressFitnessToggle"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.scrollViews.count, 0)
        screenshot(app, "Markup-gear")
        app.buttons["dashboardPopupClose"].tap()
        app.buttons["dashboardWaterMeter"].tap()
        app.buttons["dashboardToolsButton"].tap()
        app.buttons["Archive"].tap()
        XCTAssertTrue(app.staticTexts["Point balance"].waitForExistence(timeout: 5))
        let row = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "archiveEntry-")).firstMatch
        let initialY = row.frame.minY
        app.swipeUp()
        XCTAssertEqual(row.frame.minY, initialY, accuracy: 1, "A short history must stay in place")
        screenshot(app, "Markup-points-history")
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "archiveEntry-")).firstMatch.tap()
        XCTAssertTrue(app.buttons["archiveActivityDone"].waitForExistence(timeout: 5))
        screenshot(app, "Markup-activity-receipt")
        app.buttons["archiveActivityDone"].tap()
        let search = app.textFields["archiveSearch"]
        search.tap(); search.typeText("water")
        XCTAssertEqual(search.value as? String, "water")
        XCTAssertTrue(row.exists, "Search must remain usable when the keyboard reduces popup space")
        closeTool(app)
        app.descendants(matching: .any)["dashboardProgressButton"].coordinate(withNormalizedOffset: CGVector(dx: 0.04, dy: 0.94)).tap()
        XCTAssertTrue(app.buttons["Points and history"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["progressFitnessToggle"].exists)
        XCTAssertEqual(app.scrollViews.count, 0)
        screenshot(app, "Markup-progress")
        app.buttons["dashboardPopupClose"].tap()
        XCTAssertEqual(pointBalance(app).label, "0 points")
    }

    func testManualWorkflowAndRestartPersistence() throws {
        let app = launch()
        XCTAssertEqual(app.navigationBars.count, 0)
        XCTAssertEqual(app.tabBars.count, 0)
        XCTAssertEqual(app.scrollViews.count, 0)
        XCTAssertTrue(app.buttons["dashboardFAB"].isHittable)
        app.buttons["dashboardFAB"].tap()
        XCTAssertTrue(app.buttons["dashboardAddButton"].isHittable)
        XCTAssertTrue(app.buttons["dashboardAIButton"].isHittable)
        screenshot(app, "Dashboard-action-fan-mini")
        app.buttons["dashboardFAB"].tap()
        XCTAssertTrue(app.buttons["allTasksCard"].isHittable)
        XCTAssertTrue(app.staticTexts["Your progress"].exists)
        XCTAssertEqual(pointBalance(app).label, "0 points")
        screenshot(app, "Dashboard-empty-mini")

        // Existing anatomy/recovery interaction is preserved behind Body.
        app.buttons["dashboard-health"].press(forDuration: 0.8)
        XCTAssertTrue(app.otherElements["bodyFrontMap"].waitForExistence(timeout: 5))
        app.otherElements["bodyFrontMap"].coordinate(withNormalizedOffset: CGVector(dx: 0.40, dy: 0.22)).tap()
        let logMuscle = app.buttons["logMuscleButton"]
        XCTAssertTrue(logMuscle.waitForExistence(timeout: 5)); logMuscle.tap()
        let undo = app.buttons["undoMuscleButton"]
        XCTAssertTrue(undo.waitForExistence(timeout: 5)); undo.tap()
        closeTool(app)
        XCTAssertEqual(pointBalance(app).label, "0 points")

        app.buttons["dashboard-health"].press(forDuration: 0.8)
        for _ in 0..<10 { app.buttons["logWaterButton"].tap() }
        closeTool(app)
        XCTAssertEqual(pointBalance(app).label, "1 point")

        openAdd(app)
        saveTask(app, title: "Write first draft")
        // The empty-priority card must expose nonpriority tasks too.
        app.buttons["allTasksCard"].tap()
        XCTAssertTrue(app.buttons["Complete Write first draft and its steps"].waitForExistence(timeout: 5))
        app.buttons["Complete Write first draft and its steps"].tap()
        closeTool(app)
        XCTAssertEqual(pointBalance(app).label, "3 points")
        app.terminate(); app.launch()
        XCTAssertTrue(app.buttons["dashboardFAB"].waitForExistence(timeout: 10))
        XCTAssertEqual(pointBalance(app).label, "3 points")
        app.buttons["allTasksCard"].tap()
        app.buttons["Reopen Write first draft and its steps"].tap()
        closeTool(app)
        XCTAssertEqual(pointBalance(app).label, "1 point")

        openTool(app, "Habits and reflection")
        app.buttons["Add a daily habit"].tap()
        app.textFields["Habit name"].tap(); app.textFields["Habit name"].typeText("Stretch")
        app.buttons["Save"].tap()
        let checkIn = app.buttons["Check in to Stretch today"]
        XCTAssertTrue(checkIn.waitForExistence(timeout: 5)); checkIn.tap()
        app.buttons["Undo today's Stretch check-in"].tap()
        app.buttons["dailyReflectionLink"].tap()
        let reflection = app.textViews["Daily reflection"]
        XCTAssertTrue(reflection.waitForExistence(timeout: 5)); reflection.tap(); reflection.typeText("A useful first step.")
        app.buttons["Save"].tap()
        closeTool(app)
        openTool(app, "Archive")
        XCTAssertTrue(app.staticTexts["Daily reflection"].waitForExistence(timeout: 5))
        closeTool(app)
        openAI(app)
        XCTAssertTrue(app.buttons["dashboardToolDone"].waitForExistence(timeout: 5)); closeTool(app)
        app.buttons["dashboardToolsButton"].tap()
        XCTAssertTrue(app.navigationBars["Tools"].exists)
        XCTAssertFalse(app.navigationBars["Progress"].exists)
        XCTAssertTrue(app.buttons["About, data and export"].exists)
        closeTool(app)
        app.terminate(); app.launch()
        XCTAssertTrue(app.buttons["dashboardFAB"].waitForExistence(timeout: 10))
        XCTAssertEqual(pointBalance(app).label, "1 point")
        openTool(app, "Habits and reflection")
        XCTAssertTrue(app.staticTexts["A useful first step."].waitForExistence(timeout: 5))
    }

    func testPriorityPagerIncludesNestedAndOpensAllTasks() throws {
        let app = launch()
        openAdd(app); saveTask(app, title: "Ordinary project")
        app.buttons["allTasksCard"].tap()
        app.buttons["Ordinary project"].tap()
        app.buttons["Add step"].tap(); saveTask(app, title: "Nested priority", priority: true)
        closeTool(app)
        let nested = app.buttons.matching(identifier: "priorityTaskCard").matching(NSPredicate(format: "label CONTAINS %@", "Nested priority")).firstMatch
        XCTAssertTrue(nested.waitForExistence(timeout: 5))
        XCTAssertTrue(nested.isHittable)
        screenshot(app, "Dashboard-nested-priority-mini")
        openAdd(app); saveTask(app, title: "Second priority", priority: true)
        nested.swipeUp()
        let second = app.buttons.matching(identifier: "priorityTaskCard").matching(NSPredicate(format: "label CONTAINS %@", "Second priority")).firstMatch
        XCTAssertTrue(second.isHittable)
        second.swipeDown()
        XCTAssertTrue(nested.isHittable)
        nested.swipeLeft()
        XCTAssertTrue(app.otherElements["bodyFrontMap"].waitForExistence(timeout: 5))
        closeTool(app)
        nested.tap()
        XCTAssertTrue(app.navigationBars["Tasks"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Ordinary project")).firstMatch.exists)
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Second priority")).firstMatch.exists)
        closeTool(app)
        XCTAssertEqual(app.navigationBars.count, 0)
        XCTAssertEqual(app.tabBars.count, 0)
        XCTAssertTrue(app.buttons["dashboardFAB"].isHittable)
        app.buttons["dashboardFAB"].tap()
        XCTAssertTrue(app.buttons["dashboardAddButton"].isHittable)
        XCTAssertTrue(app.buttons["dashboardAIButton"].isHittable)
        screenshot(app, "Dashboard-action-fan-mini")
        app.buttons["dashboardFAB"].tap()
        app.terminate()
        app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launch()
        for _ in 0..<5 {
            if nested.isHittable { break }
            app.swipeUp()
        }
        XCTAssertTrue(nested.isHittable)
        nested.swipeUp()
        XCTAssertTrue(second.waitForExistence(timeout: 5))
    }
    func testPrioritySurfaceShowsNotesAndCompletedSteps() throws {
        let app = launch()
        openAdd(app); saveTask(app, title: "Morning launch", priority: true, notes: "Review the brief before work.")
        let card = app.buttons["priorityTaskCard"]
        XCTAssertTrue(card.waitForExistence(timeout: 5)); card.tap()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Morning launch")).firstMatch.tap()
        app.buttons["Add step"].tap(); saveTask(app, title: "Prepare kit")
        app.buttons["Add step"].tap(); saveTask(app, title: "Review route")
        let complete = app.buttons["Complete Prepare kit and its steps"]
        for _ in 0..<4 { if complete.isHittable { break }; app.swipeUp() }
        complete.tap(); closeTool(app)
        XCTAssertTrue(card.label.contains("Review the brief before work."))
        XCTAssertTrue(card.label.contains("Complete: Prepare kit"))
        XCTAssertTrue(card.label.contains("Open: Review route"))
        XCTAssertEqual(app.staticTexts["priorityCurrentSubtask"].label, "Next step: Review route")
        XCTAssertEqual(app.scrollViews.count, 0)
        XCTAssertFalse(app.buttons["priorityDetailButton"].exists)
        screenshot(app, "Dashboard-priority-notes-steps-mini")
    }

    func testCenteredWaterPopupAndHomeActions() throws {
        let app = launch()
        let meter = app.buttons["dashboardWaterMeter"]
        XCTAssertTrue(meter.isHittable)
        XCTAssertGreaterThanOrEqual(meter.frame.width, 44)
        XCTAssertGreaterThanOrEqual(meter.frame.height, 44)
        let body = app.buttons["dashboard-health"]
        let card = app.buttons["allTasksCard"]
        XCTAssertLessThan(card.frame.maxX, body.frame.minX)
        XCTAssertEqual(card.frame.minY, body.frame.minY, accuracy: 1)
        XCTAssertLessThan(card.frame.height, body.frame.height)
        XCTAssertGreaterThan(meter.frame.minY, body.frame.maxY)
        XCTAssertEqual(meter.frame.midX, body.frame.midX, accuracy: 1)
        XCTAssertLessThan(meter.frame.maxY, app.buttons["dashboardFAB"].frame.minY)
        XCTAssertEqual(app.scrollViews.count, 0)
        meter.tap()
        XCTAssertEqual(meter.label.filter(\.isNumber), "150")
        Thread.sleep(forTimeInterval: 0.5)
        screenshot(app, "Dashboard-water-first-150-mini")
        meter.press(forDuration: 0.8)
        let close = app.buttons["dashboardPopupClose"]
        XCTAssertTrue(close.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["dashboardFAB"].isHittable)
        app.segmentedControls["waterHistoryRange"].buttons["Month"].tap()
        XCTAssertEqual(app.staticTexts["waterHistoryPeriod"].label, Date().formatted(.dateTime.month(.wide).year()))
        let calendar = Calendar.current
        let start = calendar.dateInterval(of: .month, for: Date())!.start
        let last = calendar.date(byAdding: .day, value: calendar.range(of: .day, in: .month, for: Date())!.count - 1, to: start)!
        let key = String(format: "%04d-%02d-%02d", calendar.component(.year, from: last), calendar.component(.month, from: last), calendar.component(.day, from: last))
        let lastBar = app.descendants(matching: .any)["waterHistoryDay-\(key)"]
        XCTAssertTrue(lastBar.exists)
        XCTAssertLessThanOrEqual(lastBar.frame.maxX, app.buttons["logWaterButton"].frame.minX)
        screenshot(app, "Dashboard-water-calendar-month-mini")
        close.tap()
        XCTAssertEqual(meter.label.filter(\.isNumber), "150", "Holding must never also log water")
        for _ in 0..<9 { meter.tap() }
        XCTAssertEqual(meter.label.filter(\.isNumber), "1500")
        XCTAssertEqual(meter.value as? String, "Bottle 2 of 3")
        Thread.sleep(forTimeInterval: 0.5)
        screenshot(app, "Dashboard-water-1500-mini")
        for _ in 0..<10 { meter.tap() }
        XCTAssertEqual(meter.label.filter(\.isNumber), "3000")
        XCTAssertEqual(meter.value as? String, "Bottle 3 of 3")
        Thread.sleep(forTimeInterval: 0.5)
        screenshot(app, "Dashboard-water-3000-mini")
        for _ in 0..<10 { meter.tap() }
        XCTAssertEqual(meter.label.filter(\.isNumber), "4500")
        XCTAssertEqual(pointBalance(app).label, "3 points")
        Thread.sleep(forTimeInterval: 0.5)
        screenshot(app, "Dashboard-water-full-mini")
        meter.tap()
        XCTAssertEqual(meter.label.filter(\.isNumber), "4500")
        meter.press(forDuration: 0.8)
        XCTAssertTrue(close.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["logWaterButton"].isEnabled)
        close.tap()
        XCTAssertEqual(pointBalance(app).label, "3 points")
        XCTAssertEqual(app.scrollViews.count, 0)
        app.buttons["dashboardFAB"].tap()
        XCTAssertTrue(app.buttons["dashboardAddButton"].isHittable)
        XCTAssertTrue(app.buttons["dashboardAIButton"].isHittable)
    }

    private func planWorkout(_ app: XCUIApplication, template: String, movements: String? = nil) {
        app.buttons["dashboard-health"].press(forDuration: 0.8)
        app.buttons["bodyWorkoutsButton"].tap()
        let plan = app.buttons["planWorkout"]
        for _ in 0..<5 { if plan.isHittable { break }; app.swipeUp() }
        plan.tap()
        if template == "Custom" {
            app.textFields["workoutPlanTitle"].tap(); app.textFields["workoutPlanTitle"].typeText("Long movement list")
            let input = app.descendants(matching: .any)["workoutPlanExercises"]
            input.tap(); input.typeText(movements ?? "")
        } else { app.segmentedControls["workoutTemplate"].buttons[template].tap() }
        let confirm = app.buttons["confirmWorkoutPlan"]
        for _ in 0..<8 {
            let keyboardTop = app.keyboards.firstMatch.exists ? app.keyboards.firstMatch.frame.minY : app.frame.maxY
            if confirm.exists && confirm.frame.maxY < keyboardTop && confirm.frame.minY > 106 { break }
            // Pan outside the nested TextEditor, so the outer form moves.
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.58)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.22)))
        }
        confirm.tap()
        app.buttons["bodyWorkoutsDone"].tap(); closeTool(app)
    }

    func testWorkoutSetTrackingRelaunchSwipeUndoAndBulkConfirmation() throws {
        let app = launch()
        planWorkout(app, template: "Workout A")
        app.buttons["workoutDetailsToggle"].tap()
        let counter = app.descendants(matching: .any)["workoutSets-db-split-squat"]
        XCTAssertTrue(counter.waitForExistence(timeout: 5))
        XCTAssertEqual(counter.value as? String, "0 of 2 sets completed")
        app.buttons["workoutSets-db-split-squat"].tap()
        XCTAssertEqual(counter.value as? String, "1 of 2 sets completed")
        app.terminate(); app.launch()
        XCTAssertTrue(app.buttons["dashboardFAB"].waitForExistence(timeout: 10))
        app.buttons["workoutDetailsToggle"].tap()
        XCTAssertTrue(counter.waitForExistence(timeout: 5))
        XCTAssertEqual(counter.value as? String, "1 of 2 sets completed")
        app.buttons["undoWorkoutExercise"].tap()
        XCTAssertEqual(counter.value as? String, "0 of 2 sets completed")
        app.buttons["workoutSets-db-split-squat"].tap()
        let firstCard = app.descendants(matching: .any)["workoutExercise-db-split-squat"]
        let pullupCard = app.descendants(matching: .any)["workoutExercise-pull-up"]
        firstCard.swipeRight()
        XCTAssertFalse(firstCard.exists)
        XCTAssertFalse(counter.exists)
        screenshot(app, "Dashboard-exercise-hidden-after-swipe-mini")
        app.buttons["undoWorkoutExercise"].tap()
        XCTAssertEqual(counter.value as? String, "1 of 2 sets completed")
        XCTAssertLessThan(firstCard.frame.minY, pullupCard.frame.minY)
        app.buttons["workoutSets-db-split-squat"].tap()
        XCTAssertFalse(firstCard.exists, "The final set tap must hide the exercise immediately")
        app.terminate(); app.launch()
        XCTAssertTrue(app.buttons["dashboardFAB"].waitForExistence(timeout: 10))
        app.buttons["workoutDetailsToggle"].tap()
        XCTAssertFalse(firstCard.exists, "Completion must remain hidden after relaunch")
        app.buttons["undoWorkoutExercise"].tap()
        XCTAssertEqual(counter.value as? String, "1 of 2 sets completed")
        XCTAssertLessThan(firstCard.frame.minY, pullupCard.frame.minY)
        app.buttons["completeAllWorkout"].tap()
        XCTAssertTrue(app.navigationBars["Review workout"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["reviewTracked-db-split-squat"].label.contains("2 of 2 sets tracked"))
        app.buttons["Cancel"].tap()
        XCTAssertEqual(counter.value as? String, "1 of 2 sets completed", "Cancelling Complete all must not change tracking")
        for id in ["db-split-squat", "pull-up", "db-bench-press", "band-hamstring-curl", "stable-dip", "db-calf-raise", "ab-wheel"] {
            app.descendants(matching: .any)["workoutExercise-\(id)"].swipeRight()
        }
        XCTAssertTrue(app.staticTexts["All exercises complete"].exists)
        XCTAssertTrue(app.buttons["undoWorkoutExercise"].isEnabled)
        XCTAssertEqual(app.buttons["completeAllWorkout"].label, "Review & log")
        screenshot(app, "Dashboard-all-exercises-complete-mini")
        app.buttons["workoutPrescriptionDone"].tap()
        XCTAssertEqual(pointBalance(app).label, "0 points")
        app.buttons["workoutDetailsToggle"].tap()
        XCTAssertTrue(app.staticTexts["All exercises complete"].exists)
        app.buttons["undoWorkoutExercise"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["workoutExercise-ab-wheel"].exists)
        XCTAssertEqual(app.descendants(matching: .any)["workoutSets-ab-wheel"].value as? String, "0 of 2 sets completed")
        app.buttons["completeAllWorkout"].tap()
        let confirm = app.buttons["confirmWorkoutLog"]
        for _ in 0..<12 {
            if confirm.exists && confirm.frame.minY > 106 && confirm.frame.maxY < app.frame.maxY - 34 { break }
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.72)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.22)))
        }
        XCTAssertTrue(confirm.isEnabled)
        confirm.tap()
        XCTAssertTrue(app.buttons["dashboardFAB"].waitForExistence(timeout: 5))
        XCTAssertEqual(pointBalance(app).label, "0 points")
        openTool(app, "Archive")
        let receipt = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "2 of 2 sets tracked"))
        XCTAssertEqual(receipt.count, 1)
        screenshot(app, "Dashboard-confirmed-set-receipt-mini")
        // Relaunch directly from the receipt screen to verify durability independently of navigation cleanup.
        app.terminate(); app.launch()
        XCTAssertTrue(app.buttons["dashboardFAB"].waitForExistence(timeout: 10))
        XCTAssertEqual(pointBalance(app).label, "0 points")
        openTool(app, "Archive")
        XCTAssertEqual(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "2 of 2 sets tracked")).count, 1)
    }

    func testGuidedWorkoutPausesRelaunchesSkipsAndReviewsWithoutCredit() throws {
        let app = launch()
        planWorkout(app, template: "Workout A")
        app.buttons["workoutDetailsToggle"].tap()
        app.buttons["workoutSets-db-split-squat"].tap()
        app.buttons["startGuidedWorkout"].tap()
        XCTAssertTrue(app.buttons["guidedStart"].waitForExistence(timeout: 5))
        for _ in 0..<3 { app.buttons["guidedSetDuration-Decrement"].tap() }
        for _ in 0..<5 { app.buttons["guidedBothDuration-Decrement"].tap() }
        screenshot(app, "Guided-setup-mini")
        app.buttons["guidedStart"].tap()
        XCTAssertTrue(app.buttons["guidedPause"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.scrollViews.count, 0)
        XCTAssertTrue(app.buttons["guidedSkip"].isHittable)
        screenshot(app, "Guided-active-work-mini")
        app.buttons["guidedPause"].tap()
        XCTAssertTrue(app.buttons["guidedResume"].waitForExistence(timeout: 5))
        let saved = app.staticTexts["guidedTimer"].label
        app.terminate(); app.launch()
        XCTAssertTrue(app.buttons["workoutDetailsToggle"].waitForExistence(timeout: 10))
        app.buttons["workoutDetailsToggle"].tap(); app.buttons["startGuidedWorkout"].tap()
        XCTAssertTrue(app.buttons["guidedResume"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["guidedTimer"].label, saved)
        screenshot(app, "Guided-restored-paused-mini")
        app.buttons["guidedResume"].tap()
        XCTAssertTrue(app.staticTexts["Rest"].waitForExistence(timeout: 20))
        screenshot(app, "Guided-active-rest-mini")
        app.buttons["guidedSkip"].tap()
        XCTAssertTrue(app.buttons["guidedPause"].exists)
        app.buttons["guidedPause"].tap(); app.buttons["guidedEnd"].tap()
        XCTAssertTrue(app.buttons["guidedSaveSets"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "1 interval skipped")).firstMatch.exists)
        screenshot(app, "Guided-review-mini")
        app.buttons["guidedSaveSets"].tap()
        XCTAssertTrue(app.buttons["dashboardFAB"].waitForExistence(timeout: 5))
        XCTAssertEqual(pointBalance(app).label, "0 points")
        app.buttons["workoutDetailsToggle"].tap()
        XCTAssertFalse(app.buttons["workoutSets-db-split-squat"].exists)
        XCTAssertEqual(app.buttons["workoutSets-pull-up"].value as? String, "0 of 3 sets completed")
        XCTAssertEqual(app.buttons["startGuidedWorkout"].label, "Start guided workout")
        app.buttons["workoutPrescriptionDone"].tap()
        openTool(app, "Archive")
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "sets tracked")).firstMatch.exists)
    }

    func testWorkoutPopupAndProgressDetails() throws {
        let app = launch()
        for template in ["Workout A", "Workout B"] {
            planWorkout(app, template: template)
            let disclosure = app.buttons["workoutDetailsToggle"]
            XCTAssertTrue(disclosure.waitForExistence(timeout: 5))
            XCTAssertEqual(app.scrollViews.count, 0)
            disclosure.tap()
            XCTAssertTrue(app.buttons["workoutPrescriptionDone"].waitForExistence(timeout: 5))
            XCTAssertFalse(app.buttons["dashboardFAB"].isHittable)
            XCTAssertEqual(app.scrollViews.count, 0, "All seven built-in exercises must fit the mini")
            XCTAssertEqual(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@ OR label CONTAINS %@ OR label CONTAINS %@", "reps", "reserve", "sec rest")).count, 0)
            let counter = app.buttons[template == "Workout A" ? "workoutSets-db-split-squat" : "workoutSets-goblet-squat"]
            XCTAssertGreaterThanOrEqual(counter.frame.width, 44)
            XCTAssertGreaterThanOrEqual(counter.frame.height, 44)
            let last = app.staticTexts[template == "Workout A" ? "Kneeling ab-wheel rollout" : "Standing dumbbell calf raise"]
            XCTAssertTrue(last.isHittable)
            XCTAssertLessThan(last.frame.maxY, app.frame.height - 34)
            screenshot(app, "Dashboard-\(template)-name-count-mini")
            app.buttons["workoutPrescriptionDone"].tap()
        }
        app.descendants(matching: .any)["dashboardProgressButton"].coordinate(withNormalizedOffset: CGVector(dx: 0.04, dy: 0.94)).tap()
        XCTAssertTrue(app.descendants(matching: .any)["fitnessProgress"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Year progress"].exists)
        XCTAssertTrue(app.staticTexts["Your progress"].exists)
        screenshot(app, "Dashboard-semantic-progress-mini")
        app.buttons["dashboardPopupClose"].tap()
        XCTAssertEqual(pointBalance(app).label, "0 points")
        planWorkout(app, template: "Custom", movements: (1...30).map { "Movement \($0)" }.joined(separator: "\n"))
        app.buttons["workoutDetailsToggle"].tap()
        XCTAssertTrue(app.buttons["workoutPrescriptionDone"].waitForExistence(timeout: 5))
        XCTAssertGreaterThan(app.scrollViews.count, 0)
        XCTAssertFalse(app.staticTexts["Your planned movement"].exists)
        XCTAssertFalse(app.staticTexts["No structured set target"].exists)
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "workoutSets-custom-")).count, 0)
        let custom = app.descendants(matching: .any)["workoutExercise-custom-0"]
        custom.swipeRight()
        XCTAssertFalse(custom.exists)
        app.buttons["undoWorkoutExercise"].tap()
        XCTAssertTrue(custom.exists)
        XCTAssertLessThan(custom.frame.minY, app.descendants(matching: .any)["workoutExercise-custom-1"].frame.minY)
        let last = app.staticTexts["Movement 30"]
        for _ in 0..<7 { if last.isHittable { break }; app.scrollViews.firstMatch.swipeUp() }
        XCTAssertTrue(last.isHittable)
        screenshot(app, "Dashboard-name-count-overflow-mini")
        app.buttons["workoutPrescriptionDone"].tap()
        XCTAssertEqual(app.scrollViews.count, 0)
    }

    func testLocalWorkoutAndTaskCaptureRequireConfirmation() throws {
        let app = launch()
        openAI(app)
        let capture = app.descendants(matching: .any)["taskCaptureInput"]
        for _ in 0..<4 { if capture.isHittable { break }; app.swipeUp() }
        XCTAssertTrue(capture.exists); capture.tap(); capture.typeText("Add renew passport")
        app.buttons["previewCapturedTask"].tap()
        XCTAssertTrue(app.buttons["confirmCapturedTask"].waitForExistence(timeout: 5))
        app.buttons["confirmCapturedTask"].tap()
        closeTool(app)
        XCTAssertEqual(pointBalance(app).label, "0 points")
        app.buttons["allTasksCard"].tap()
        XCTAssertTrue(app.staticTexts["renew passport"].exists)
        closeTool(app)
        app.buttons["dashboard-health"].press(forDuration: 0.8)
        app.buttons["bodyWorkoutsButton"].tap()
        let plan = app.buttons["planWorkout"]
        for _ in 0..<4 { if plan.isHittable { break }; app.swipeUp() }
        plan.tap()
        app.textFields["workoutPlanTitle"].tap(); app.textFields["workoutPlanTitle"].typeText("Walk outdoors")
        let confirmPlan = app.buttons["confirmWorkoutPlan"]
        for _ in 0..<4 { if confirmPlan.isHittable { break }; app.swipeUp() }
        confirmPlan.tap()
        app.buttons["bodyWorkoutsDone"].tap(); closeTool(app)
        XCTAssertTrue(app.descendants(matching: .any)["nextWorkoutStatic"].exists)
        XCTAssertFalse(app.buttons["workoutDetailsToggle"].exists)
        XCTAssertEqual(app.scrollViews.count, 0)
        screenshot(app, "Dashboard-summary-workout-mini")
        app.buttons["dashboard-health"].press(forDuration: 0.8); app.buttons["bodyWorkoutsButton"].tap()
        let custom = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Walk outdoors")).firstMatch
        for _ in 0..<4 { if custom.isHittable { break }; app.swipeUp() }
        XCTAssertTrue(custom.exists); custom.tap()
        XCTAssertTrue(app.navigationBars["Review workout"].waitForExistence(timeout: 5))
        let minutes = app.textFields["workoutMinutes"]
        for _ in 0..<4 { if minutes.isHittable { break }; app.swipeUp() }
        XCTAssertTrue(minutes.exists); minutes.tap(); minutes.typeText("12")
        let confirmLog = app.buttons["confirmWorkoutLog"]
        for _ in 0..<4 { if confirmLog.isHittable { break }; app.swipeUp() }
        confirmLog.tap()
        app.buttons["bodyWorkoutsDone"].tap()
        closeTool(app)
        XCTAssertEqual(pointBalance(app).label, "0 points")
        openTool(app, "Archive")
        XCTAssertTrue(app.staticTexts["Walk outdoors"].firstMatch.exists)
    }

}

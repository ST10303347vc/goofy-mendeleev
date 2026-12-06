import Foundation
import XCTest
@testable import GoofyCore

@MainActor final class WidgetPreferenceTests: XCTestCase {
    private var calendar: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(secondsFromGMT: 0)!; return c }
    private let now = ISO8601DateFormatter().date(from: "2026-12-08T23:59:30Z")!
    private func url() -> URL { FileManager.default.temporaryDirectory.appendingPathComponent("widget-prefs-\(UUID())/tracker.json") }

    func testFitnessDefaultsOnAndVisibilityNeverErasesWorkoutRecords() throws {
        let file = url(); defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let store = try GoofyStore(fileURL: file, now: now, calendar: calendar)
        XCTAssertTrue(store.state.fitnessVisible); XCTAssertFalse(store.state.liveActivityEnabled); XCTAssertFalse(store.state.restAlertsEnabled)
        try store.recordWorkout(WorkoutReceipt(session: GoofyTrainingPlan.workoutA, day: "2026-12-08", status: .completed, minutes: 20), now: now)
        let records = store.state.history
        try store.setFitnessVisible(false, now: now)
        XCTAssertEqual(store.state.history, records)
        XCTAssertEqual(GoofyTrainingPlan.yearlyCompletedSessions(state: store.state, now: now, calendar: calendar), 1)
        let reopened = try GoofyStore(fileURL: file, now: now, calendar: calendar)
        XCTAssertFalse(reopened.state.fitnessVisible)
        try reopened.restoreData(store.exportData(), now: now)
        XCTAssertFalse(reopened.state.fitnessVisible); XCTAssertEqual(reopened.state.history, records)
        try reopened.setFitnessVisible(true, now: now)
        XCTAssertEqual(reopened.state.history, records)
        try reopened.eraseAllData(now: now)
        XCTAssertTrue(reopened.state.fitnessVisible); XCTAssertFalse(reopened.state.liveActivityEnabled)
    }

    func testOldBackupDefaultsAndNullPrivacyFlagsRejected() throws {
        let file = url(); defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let store = try GoofyStore(fileURL: file, now: now, calendar: calendar)
        var raw = try XCTUnwrap(JSONSerialization.jsonObject(with: store.exportData()) as? [String: Any])
        raw.removeValue(forKey: "fitnessVisible"); raw.removeValue(forKey: "liveActivityEnabled")
        try store.restoreData(JSONSerialization.data(withJSONObject: raw), now: now)
        XCTAssertTrue(store.state.fitnessVisible); XCTAssertFalse(store.state.liveActivityEnabled)
        try store.setRestAlertsEnabled(true, now: now)
        XCTAssertTrue(try GoofyStore(fileURL: file, now: now, calendar: calendar).state.restAlertsEnabled)
        var invalidAlerts = raw; invalidAlerts["restAlertsEnabled"] = NSNull()
        XCTAssertThrowsError(try store.restoreData(JSONSerialization.data(withJSONObject: invalidAlerts), now: now))
        raw["fitnessVisible"] = NSNull()
        XCTAssertThrowsError(try store.restoreData(JSONSerialization.data(withJSONObject: raw), now: now))
    }

    func testRestDeadlineSurvivesMidnightButNeverRunsOrCreditsWork() throws {
        let file = url(); defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let store = try GoofyStore(fileURL: file, now: now, calendar: calendar)
        try store.setLiveActivityEnabled(true, now: now)
        var guided = GuidedWorkoutState(session: GoofyTrainingPlan.workoutA, scheduledDay: "2026-12-08", state: store.state)
        guided.isPaused = false
        for _ in 0..<guided.workDuration { guided.tick() }
        XCTAssertEqual(guided.phase, .rest)
        let proposed = guided.proposedSets, points = store.state.points
        guided.prepareForBackground(allowRest: true, now: now)
        XCTAssertNotNil(guided.restDeadline); XCTAssertFalse(guided.isPaused)
        try store.saveGuidedWorkout(guided, now: now)
        let nextDay = now.addingTimeInterval(180)
        let reopened = try GoofyStore(fileURL: file, now: nextDay, calendar: calendar)
        var restored = try XCTUnwrap(reopened.state.guidedWorkout)
        restored.reconcileBackgroundRest(now: nextDay)
        XCTAssertEqual(restored.phase, .work); XCTAssertTrue(restored.isPaused); XCTAssertNil(restored.restDeadline)
        XCTAssertEqual(restored.scheduledDay, "2026-12-08"); XCTAssertEqual(restored.proposedSets, proposed)
        let saved = restored
        restored.reconcileBackgroundRest(now: nextDay.addingTimeInterval(3_600))
        XCTAssertEqual(restored, saved)
        try reopened.saveGuidedWorkout(restored, now: nextDay)
        XCTAssertEqual(reopened.state.points, points); XCTAssertTrue(reopened.state.history.isEmpty)
        XCTAssertTrue(reopened.state.workoutExerciseProgress.isEmpty); XCTAssertTrue(reopened.state.muscleLogs.isEmpty)
    }

    func testRestPartialReconcileExtendDisableAndWorkInterruption() throws {
        let file = url(); defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let store = try GoofyStore(fileURL: file, now: now, calendar: calendar)
        var guided = GuidedWorkoutState(session: GoofyTrainingPlan.workoutA, scheduledDay: "2026-12-08", state: store.state)
        guided.isPaused = false
        let workRemaining = guided.remainingSeconds
        guided.prepareForBackground(allowRest: true, now: now)
        XCTAssertTrue(guided.isPaused); XCTAssertEqual(guided.remainingSeconds, workRemaining); XCTAssertNil(guided.restDeadline)
        guided.isPaused = false
        for _ in 0..<guided.workDuration { guided.tick() }
        let duration = guided.remainingSeconds
        guided.prepareForBackground(allowRest: true, now: now)
        guided.reconcileBackgroundRest(now: now.addingTimeInterval(10.2))
        XCTAssertEqual(guided.remainingSeconds, duration - 10)
        let deadline = try XCTUnwrap(guided.restDeadline)
        guided.extend(); XCTAssertEqual(guided.restDeadline, deadline.addingTimeInterval(30))
        try store.setLiveActivityEnabled(true, now: now)
        try store.saveGuidedWorkout(guided, now: now)
        try store.setLiveActivityEnabled(false, now: now)
        XCTAssertTrue(try XCTUnwrap(store.state.guidedWorkout).isPaused); XCTAssertNil(store.state.guidedWorkout?.restDeadline)
        var rollback = guided
        rollback.reconcileBackgroundRest(now: now.addingTimeInterval(-1_000))
        XCTAssertTrue(rollback.isPaused); XCTAssertNil(rollback.restDeadline)
    }
}

import Foundation
import XCTest
@testable import GoofyCore

final class TrainingPlanTests: XCTestCase {
    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(secondsFromGMT: 2 * 3_600)!; return c
    }
    private func date(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }
    private func url() -> URL { FileManager.default.temporaryDirectory.appendingPathComponent("workout-\(UUID().uuidString)").appendingPathComponent("tracker.json") }

    func testDesktopStartingWeekParityAndSundayNextActiveSession() {
        let monday = date("2026-12-07T10:00:00Z")
        let ids = (0..<7).map { offset in GoofyTrainingPlan.session(on: calendar.date(byAdding: .day, value: offset, to: monday)!, calendar: calendar).id }
        XCTAssertEqual(ids, ["boxing", "athlete-lift-a", "boxing", "athlete-run", "boxing", "athlete-lift-b", "athlete-recovery"])
        XCTAssertEqual(GoofyTrainingPlan.workoutA.exercises.count, 7)
        XCTAssertEqual(GoofyTrainingPlan.workoutB.exercises.count, 7)
        XCTAssertTrue(GoofyTrainingPlan.workoutA.exercises[1].prescription.hasPrefix("3 × 2–5"))
        let sunday = date("2026-12-06T10:00:00Z")
        let next = GoofyTrainingPlan.nextSession(state: TrackerState(), now: sunday, calendar: calendar)
        XCTAssertEqual(next.session.title, "Boxing · Full fitness")
        XCTAssertFalse(next.isToday)
        XCTAssertEqual(calendar.component(.weekday, from: next.date), 2)
        // Day selection follows the local calendar rather than UTC.
        XCTAssertEqual(GoofyTrainingPlan.session(on: date("2026-12-06T22:01:00Z"), calendar: calendar).id, "boxing")
    }

    @MainActor
    func testExplicitPlanAndCompletionPersistWithoutPointsAndDuplicateAwards() async throws {
        let file = url(); defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let now = date("2026-12-08T10:00:00Z")
        let store = try GoofyStore(fileURL: file, now: now, calendar: calendar)
        _ = try store.addTask(title: "Separate task", now: now)
        let before = store.state
        let custom = WorkoutSession(id: "custom-test", title: "My easy swim", summary: "Comfortable session")
        let planned = WorkoutReceipt(session: custom, day: "2026-12-08", status: .planned)
        try store.recordWorkout(planned, now: now)
        XCTAssertEqual(store.state.points, before.points)
        XCTAssertEqual(store.state.tasks, before.tasks)
        XCTAssertEqual(GoofyTrainingPlan.nextSession(state: store.state, now: now, calendar: calendar).session, custom)
        let logged = WorkoutReceipt(session: custom, day: "2026-12-08", status: .completed, minutes: 20, effort: 3, notes: "Easy pace")
        try store.recordWorkout(logged, now: now)
        let completed = store.state
        try store.recordWorkout(logged, now: now)
        XCTAssertEqual(store.state, completed)
        XCTAssertEqual(store.state.points, before.points)
        XCTAssertEqual(store.state.muscleLogs, before.muscleLogs)
        XCTAssertTrue(GoofyTrainingPlan.customPlans(state: store.state, on: "2026-12-08").isEmpty)
        let reopened = try GoofyStore(fileURL: file, now: now, calendar: calendar)
        XCTAssertEqual(reopened.state, completed)
        XCTAssertEqual(reopened.state.history.first?.workout?.minutes, 20)
        XCTAssertEqual(reopened.state.history.first?.kind, "workout")
        XCTAssertEqual(reopened.state.history.first?.points, 0)
    }

    @MainActor
    func testOnlyConfirmedMusclesLoggedAndTodayCompletionAdvancesNextDay() async throws {
        let file = url(); defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let now = date("2026-12-08T10:00:00Z")
        let store = try GoofyStore(fileURL: file, now: now, calendar: calendar)
        let receipt = WorkoutReceipt(session: GoofyTrainingPlan.workoutA, day: "2026-12-08", status: .completed, minutes: 45, marksMusclesTrained: true)
        try store.recordWorkout(receipt, now: now)
        XCTAssertEqual(store.state.muscleLogs["quads"], [now])
        XCTAssertEqual(store.state.points, 0)
        let next = GoofyTrainingPlan.nextSession(state: store.state, now: now, calendar: calendar)
        XCTAssertFalse(next.isToday)
        XCTAssertEqual(next.session.title, "Boxing · Technique")
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: now)!
        try store.refresh(now: tomorrow)
        XCTAssertEqual(store.state.history.filter { $0.workout?.status == .completed }.count, 1)
        XCTAssertTrue(GoofyTrainingPlan.nextSession(state: store.state, now: tomorrow, calendar: calendar).isToday)
    }

    @MainActor
    func testInvalidFutureLogsPastPlansAndFailedWritesLeaveStoreUnchanged() async throws {
        let file = url(); defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let now = date("2026-12-08T10:00:00Z")
        let store = try GoofyStore(fileURL: file, now: now, calendar: calendar)
        let before = store.state
        for receipt in [
            WorkoutReceipt(session: GoofyTrainingPlan.workoutA, day: "2026-12-09", status: .completed, minutes: 10),
            WorkoutReceipt(session: GoofyTrainingPlan.workoutA, day: "2026-12-07", status: .planned),
            WorkoutReceipt(session: GoofyTrainingPlan.workoutA, day: "2026-12-08", status: .completed),
            WorkoutReceipt(session: GoofyTrainingPlan.workoutA, day: "2026-12-08", status: .completed, minutes: 0),
            WorkoutReceipt(session: GoofyTrainingPlan.workoutA, day: "2026-12-08", status: .completed, minutes: 10, effort: 11),
            WorkoutReceipt(session: GoofyTrainingPlan.workoutA, day: "2026-02-30", status: .planned),
        ] { XCTAssertThrowsError(try store.recordWorkout(receipt, now: now)) }
        XCTAssertEqual(store.state, before)
        try FileManager.default.removeItem(at: file)
        try FileManager.default.createDirectory(at: file, withIntermediateDirectories: true)
        let valid = WorkoutReceipt(session: GoofyTrainingPlan.workoutA, day: "2026-12-08", status: .completed, minutes: 10, marksMusclesTrained: true)
        XCTAssertThrowsError(try store.recordWorkout(valid, now: now))
        XCTAssertEqual(store.state, before)
    }

    func testFitnessCountsOnlyUniqueCompletedSessionsInCurrentYear() {
        let now = date("2026-12-08T10:00:00Z")
        func activity(_ day: String, _ status: WorkoutReceiptStatus = .completed, _ session: WorkoutSession = GoofyTrainingPlan.workoutA) -> Activity {
            Activity(id: UUID(), date: now, title: "Workout", detail: "", points: 0, kind: "workout", workout: WorkoutReceipt(session: session, day: day, status: status, minutes: 30))
        }
        var state = TrackerState()
        let recovery = WorkoutSession(id: "rest", title: "Rest", summary: "", recovery: true)
        state.history = [activity("2026-12-08"), activity("2026-12-08"), activity("2025-12-08"), activity("2026-12-09"), activity("2026-12-08", .planned), activity("2026-12-06", .completed, recovery)]
        XCTAssertEqual(GoofyTrainingPlan.yearlyCompletedSessions(state: state, now: now, calendar: calendar), 1)
        XCTAssertEqual(GoofyTrainingPlan.fitnessProgress(state: state, now: now, calendar: calendar), 100.0 / 189, accuracy: 0.0001)
        state.history = (0..<200).map { index in
            activity("2026-12-08", .completed, WorkoutSession(id: "session-\(index)", title: "Local", summary: ""))
        }
        XCTAssertEqual(GoofyTrainingPlan.fitnessProgress(state: state, now: now, calendar: calendar), 100)
    }

    func testExistingActivityDecodesAndOfflineInsightNeverMutatesOrClaimsAI() throws {
        let legacy = """
        {"id":"\(UUID().uuidString)","date":0,"title":"Existing","detail":"Saved note","points":1,"kind":"completed"}
        """
        let activity = try JSONDecoder().decode(Activity.self, from: Data(legacy.utf8))
        XCTAssertNil(activity.workout)
        var state = TrackerState(); state.history = [activity]; state.points = 1
        let before = state
        let summaries = GoofyLocalInsights.summary(state: state, now: date("2026-12-06T10:00:00Z"), calendar: calendar)
        XCTAssertEqual(summaries.count, 3)
        XCTAssertEqual(state, before)
        XCTAssertEqual(GoofyLocalInsights.taskDraft(from: " Add renew my passport  "), "renew my passport")
        XCTAssertEqual(GoofyLocalInsights.taskDraft(from: "Add "), "Add")
        XCTAssertEqual(GoofyLocalInsights.taskDraft(from: " \n "), "")
        XCTAssertEqual(GoofyLocalInsights.taskDraft(from: String(repeating: "a", count: 200)).count, 160)
    }
}

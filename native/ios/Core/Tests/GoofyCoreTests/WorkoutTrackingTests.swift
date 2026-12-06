import Foundation
import XCTest
@testable import GoofyCore

final class WorkoutTrackingTests: XCTestCase {
    private var calendar: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(secondsFromGMT: 7_200)!; return c }
    private var now: Date { ISO8601DateFormatter().date(from: "2026-12-08T10:00:00Z")! }
    private func file() -> URL { FileManager.default.temporaryDirectory.appendingPathComponent("sets-\(UUID())").appendingPathComponent("tracker.json") }
    @MainActor private func progress(_ store: GoofyStore, _ session: WorkoutSession = GoofyTrainingPlan.workoutA, _ exercise: Int = 0, _ day: String = "2026-12-08") -> WorkoutExerciseProgress {
        WorkoutTracking.progress(state: store.state, session: session, day: day, exercise: session.exercises[exercise])
    }

    @MainActor func testSetTapSwipeUndoOrderAndRelaunchHaveNoSideEffects() throws {
        let url = file(); defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let store = try GoofyStore(fileURL: url, now: now, calendar: calendar)
        let a = GoofyTrainingPlan.workoutA
        try store.updateWorkoutExercise(session: a, day: "2026-12-08", exerciseID: a.exercises[0].id, action: .recordSet, now: now)
        try store.updateWorkoutExercise(session: a, day: "2026-12-08", exerciseID: a.exercises[1].id, action: .recordSet, now: now)
        try store.updateWorkoutExercise(session: a, day: "2026-12-08", exerciseID: a.exercises[0].id, action: .complete, now: now)
        XCTAssertEqual(progress(store).remainingSets, 0)
        try store.undoWorkoutExercise(session: a, day: "2026-12-08", now: now)
        XCTAssertEqual(progress(store).remainingSets, 1)
        let reopened = try GoofyStore(fileURL: url, now: now, calendar: calendar)
        try reopened.undoWorkoutExercise(session: a, day: "2026-12-08", now: now)
        XCTAssertEqual(progress(reopened, a, 1).remainingSets, 3)
        try reopened.undoWorkoutExercise(session: a, day: "2026-12-08", now: now)
        XCTAssertEqual(progress(reopened).remainingSets, 2)
        XCTAssertEqual(reopened.state.points, 0)
        XCTAssertTrue(reopened.state.history.isEmpty)
        XCTAssertTrue(reopened.state.muscleLogs.isEmpty)
        try reopened.updateWorkoutExercise(session: a, day: "2026-12-08", exerciseID: a.exercises[0].id, action: .complete, now: now)
        let completed = reopened.state
        try reopened.updateWorkoutExercise(session: a, day: "2026-12-08", exerciseID: a.exercises[0].id, action: .recordSet, now: now)
        try reopened.updateWorkoutExercise(session: a, day: "2026-12-08", exerciseID: a.exercises[0].id, action: .complete, now: now)
        XCTAssertEqual(reopened.state, completed)
        try reopened.undoWorkoutExercise(session: a, day: "2026-12-08", now: now)
        XCTAssertEqual(progress(reopened).remainingSets, 2)
    }

    @MainActor func testDatesSessionsAndRepeatedExercisesAreIsolated() throws {
        let url = file(); defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let store = try GoofyStore(fileURL: url, now: now, calendar: calendar)
        let a = GoofyTrainingPlan.workoutA
        try store.updateWorkoutExercise(session: a, day: "2026-12-08", exerciseID: a.exercises[0].id, action: .recordSet, now: now)
        let before = store.state
        XCTAssertThrowsError(try store.updateWorkoutExercise(session: a, day: "2026-12-15", exerciseID: a.exercises[0].id, action: .recordSet, now: now))
        XCTAssertEqual(store.state, before)
        let later = calendar.date(byAdding: .day, value: 7, to: now)!
        try store.updateWorkoutExercise(session: a, day: "2026-12-15", exerciseID: a.exercises[0].id, action: .recordSet, now: later)
        XCTAssertEqual(progress(store).remainingSets, 1)
        XCTAssertEqual(progress(store, a, 0, "2026-12-15").remainingSets, 1)
        let custom = WorkoutSession(id: "separate", title: "Separate occurrence", summary: "", exercises: [a.exercises[0]])
        try store.recordWorkout(WorkoutReceipt(session: custom, day: "2026-12-15", status: .planned), now: later)
        try store.updateWorkoutExercise(session: custom, day: "2026-12-15", exerciseID: custom.exercises[0].id, action: .recordSet, now: later)
        XCTAssertEqual(progress(store, custom, 0, "2026-12-15").remainingSets, 1)
        XCTAssertNotEqual(WorkoutTracking.key(day: "a", sessionID: "b:c", exerciseID: "d"), WorkoutTracking.key(day: "a", sessionID: "b", exerciseID: "c:d"))
        XCTAssertThrowsError(try store.updateWorkoutExercise(session: a, day: "2026-12-15", exerciseID: "missing", action: .recordSet, now: later))
    }

    @MainActor func testBulkDraftIsPureConfirmationIsAtomicTruthfulAndIdempotent() throws {
        let url = file(); defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let store = try GoofyStore(fileURL: url, now: now, calendar: calendar)
        let a = GoofyTrainingPlan.workoutA
        try store.updateWorkoutExercise(session: a, day: "2026-12-08", exerciseID: a.exercises[0].id, action: .recordSet, now: now)
        let before = store.state
        let draft = WorkoutTracking.summaries(state: before, session: a, day: "2026-12-08", completingAll: true)
        XCTAssertEqual(store.state, before, "Opening or cancelling a review cannot persist its bulk draft")
        let receipt = WorkoutReceipt(session: a, day: "2026-12-08", status: .completed, trackedExercises: draft)
        XCTAssertTrue(receipt.isValid)
        XCTAssertThrowsError(try store.recordWorkout(receipt, now: now), "A receipt cannot claim counts absent from persisted tracking")
        XCTAssertEqual(store.state, before)
        try store.recordWorkout(receipt, completeRemainingExercises: true, now: now)
        XCTAssertTrue(WorkoutTracking.isComplete(state: store.state, session: a, day: "2026-12-08"))
        XCTAssertEqual(store.state.history.first?.workout?.trackedExercises, draft)
        XCTAssertEqual(store.state.points, 0)
        XCTAssertTrue(store.state.muscleLogs.isEmpty)
        XCTAssertTrue(store.state.history.first?.detail.contains("2 of 2 sets tracked") == true)
        let saved = store.state
        try store.recordWorkout(receipt, completeRemainingExercises: true, now: now)
        XCTAssertEqual(store.state, saved)
        XCTAssertThrowsError(try store.updateWorkoutExercise(session: a, day: "2026-12-08", exerciseID: a.exercises[0].id, action: .undo, now: now))
        XCTAssertEqual(try GoofyStore(fileURL: url, now: now, calendar: calendar).state, saved)
    }

    @MainActor func testFreeTextNeverGuessesSetsAndCanBeExplicitlyCompleted() throws {
        let url = file(); defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let store = try GoofyStore(fileURL: url, now: now, calendar: calendar)
        let exercise = WorkoutExercise(id: "free", title: "My 5 x 5 idea", prescription: "5 × 5 · whatever works")
        let session = WorkoutSession(id: "custom-free", title: "My own plan", summary: "", exercises: [exercise])
        try store.recordWorkout(WorkoutReceipt(session: session, day: "2026-12-08", status: .planned), now: now)
        XCTAssertThrowsError(try store.updateWorkoutExercise(session: session, day: "2026-12-08", exerciseID: exercise.id, action: .recordSet, now: now))
        try store.updateWorkoutExercise(session: session, day: "2026-12-08", exerciseID: exercise.id, action: .complete, now: now)
        let row = WorkoutTracking.summaries(state: store.state, session: session, day: "2026-12-08")[0]
        XCTAssertNil(row.targetSets); XCTAssertNil(row.completedSets); XCTAssertTrue(row.isComplete)
        let receipt = WorkoutReceipt(session: session, day: "2026-12-08", status: .completed, trackedExercises: [row])
        try store.recordWorkout(receipt, now: now)
        XCTAssertTrue(store.state.history.first?.detail.contains("marked complete, no set count") == true)
        XCTAssertEqual(store.state.points, 0)
    }

    @MainActor func testExactLegacyBuiltInSnapshotRecoversTargetsButCustomAndModifiedDoNot() throws {
        let url = file(); defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let session = GoofyTrainingPlan.workoutA
        var state = TrackerState(); state.points = 7; state.lastRefreshDay = "2026-12-08"
        state.history = [Activity(id: UUID(), date: now, title: "Old plan", detail: "Preserved", points: 0, kind: "workout-plan", workout: WorkoutReceipt(session: session, day: "2026-12-08", status: .planned))]
        var raw = try JSONSerialization.jsonObject(with: JSONEncoder().encode(state)) as! [String: Any]
        raw["schemaVersion"] = 1
        raw.removeValue(forKey: "workoutExerciseProgress")
        var history = raw["history"] as! [[String: Any]]
        var receipt = history[0]["workout"] as! [String: Any]
        var oldSession = receipt["session"] as! [String: Any]
        var exercises = oldSession["exercises"] as! [[String: Any]]
        for i in exercises.indices { exercises[i].removeValue(forKey: "plannedSets"); exercises[i].removeValue(forKey: "repetitionDescription") }
        oldSession["exercises"] = exercises; receipt["session"] = oldSession; history[0]["workout"] = receipt; raw["history"] = history
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONSerialization.data(withJSONObject: raw).write(to: url)
        let store = try GoofyStore(fileURL: url, now: now, calendar: calendar)
        let recovered = store.state.history[0].workout!.session
        XCTAssertEqual(recovered.exercises[0].plannedSets, 2)
        XCTAssertEqual(recovered.exercises[0].repetitionDescription, "8–12 reps · each side")
        XCTAssertEqual(store.state.points, 7); XCTAssertTrue(store.state.workoutExerciseProgress.isEmpty)
        try store.updateWorkoutExercise(session: recovered, day: "2026-12-08", exerciseID: recovered.exercises[0].id, action: .recordSet, now: now)
        XCTAssertEqual(progress(store, recovered).remainingSets, 1)
        oldSession["id"] = "custom-copy"
        let custom = try JSONDecoder().decode(WorkoutSession.self, from: JSONSerialization.data(withJSONObject: oldSession))
        XCTAssertTrue(custom.exercises.allSatisfy { $0.plannedSets == nil })
        let legacyID = "custom-00000000-0000-4000-8000-000000000001"
        oldSession["id"] = legacyID
        let legacyTemplate = try JSONDecoder().decode(WorkoutSession.self, from: JSONSerialization.data(withJSONObject: oldSession))
        XCTAssertEqual(legacyTemplate.id, legacyID)
        XCTAssertEqual(legacyTemplate.exercises.map(\.plannedSets), session.exercises.map(\.plannedSets))
        exercises[0]["prescription"] = "4 × 20"; oldSession["exercises"] = exercises
        let changedCustom = try JSONDecoder().decode(WorkoutSession.self, from: JSONSerialization.data(withJSONObject: oldSession))
        XCTAssertTrue(changedCustom.exercises.allSatisfy { $0.plannedSets == nil }, "A modified custom workout must never infer set counts")
        oldSession["id"] = "athlete-lift-a"; exercises[0]["prescription"] = "4 × 20"; oldSession["exercises"] = exercises
        let modified = try JSONDecoder().decode(WorkoutSession.self, from: JSONSerialization.data(withJSONObject: oldSession))
        XCTAssertNil(modified.exercises[0].plannedSets)
    }

    @MainActor func testFailedWritesCannotPartiallyCommitSetsOrBulkReceipt() throws {
        let url = file(); defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let store = try GoofyStore(fileURL: url, now: now, calendar: calendar)
        let before = store.state
        try FileManager.default.removeItem(at: url)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        let a = GoofyTrainingPlan.workoutA
        XCTAssertThrowsError(try store.updateWorkoutExercise(session: a, day: "2026-12-08", exerciseID: a.exercises[0].id, action: .recordSet, now: now))
        let draft = WorkoutTracking.summaries(state: before, session: a, day: "2026-12-08", completingAll: true)
        XCTAssertThrowsError(try store.recordWorkout(WorkoutReceipt(session: a, day: "2026-12-08", status: .completed, trackedExercises: draft), completeRemainingExercises: true, now: now))
        XCTAssertEqual(store.state, before)
    }
}

import Foundation
import XCTest
@testable import GoofyCore

final class GuidedWorkoutTests: XCTestCase {
    private let day = "2026-12-08"
    func testManualCountsSeedTimerAndElapsedIntervalsOnlyProposeWork() throws {
        let session = GoofyTrainingPlan.workoutA
        var state = TrackerState()
        try WorkoutTracking.apply(&state, session: session, day: day, exerciseID: session.exercises[0].id, action: .recordSet)
        let before = state
        var guided = GuidedWorkoutState(session: session, scheduledDay: day, state: state, secondsPerSet: 15, secondsBothSides: 30)
        XCTAssertTrue(guided.isValid); XCTAssertEqual(guided.setNumber, 2); XCTAssertEqual(guided.durationSeconds, 30)
        guided.isPaused = false
        for _ in 0..<29 { guided.tick() }
        XCTAssertEqual(guided.proposedSets[session.exercises[0].id], 1)
        guided.tick()
        XCTAssertEqual(guided.phase, .rest)
        XCTAssertEqual(guided.proposedSets[session.exercises[0].id], 2)
        XCTAssertEqual(state, before, "Timer estimates cannot change shared actual sets, points or receipts")
        guided.skip()
        XCTAssertEqual(guided.exerciseIndex, 1); XCTAssertEqual(guided.setNumber, 1)
        guided.skip()
        XCTAssertEqual(guided.proposedSets[session.exercises[1].id], 0)
        XCTAssertEqual(guided.setNumber, 2)
        XCTAssertTrue(guided.isValid)
    }
    func testPausedTicksExtensionsAndCodableCheckpoint() throws {
        var value = GuidedWorkoutState(session: GoofyTrainingPlan.workoutB, scheduledDay: day, state: TrackerState())
        let initial = value
        value.tick(); XCTAssertEqual(value, initial)
        value.isPaused = false; value.tick(); value.isPaused = true
        XCTAssertEqual(value.remainingSeconds, 59)
        value.extend(); XCTAssertEqual(value.remainingSeconds, 89); XCTAssertEqual(value.durationSeconds, 90)
        let reopened = try JSONDecoder().decode(GuidedWorkoutState.self, from: JSONEncoder().encode(value))
        XCTAssertEqual(reopened, value); XCTAssertTrue(reopened.isPaused); XCTAssertTrue(reopened.isValid)
        for _ in 0..<200 { value.extend() }
        XCTAssertEqual(value.durationSeconds, 3_600); XCTAssertLessThanOrEqual(value.remainingSeconds, 3_600)
        XCTAssertTrue(value.isValid)
    }
    func testBothSevenExerciseSessionsReachReviewWithNoCredit() {
        for session in [GoofyTrainingPlan.workoutA, GoofyTrainingPlan.workoutB] {
            let state = TrackerState()
            var value = GuidedWorkoutState(session: session, scheduledDay: day, state: state, secondsPerSet: 15, secondsBothSides: 15)
            value.isPaused = false
            var ticks = 0
            while value.phase != .review && ticks < 10_000 {
                value.tick(); ticks += 1
                XCTAssertTrue(value.isValid)
            }
            XCTAssertEqual(value.phase, .review); XCTAssertTrue(value.isPaused)
            for exercise in session.exercises { XCTAssertEqual(value.proposedSets[exercise.id], exercise.plannedSets) }
            XCTAssertEqual(state.points, 0); XCTAssertTrue(state.history.isEmpty); XCTAssertTrue(state.workoutExerciseProgress.isEmpty)
        }
    }
    func testSkipAllCreatesZeroProposedSetsAndExplicitCorrectionIsUndoable() throws {
        let session = GoofyTrainingPlan.workoutA
        var state = TrackerState()
        var value = GuidedWorkoutState(session: session, scheduledDay: day, state: state)
        value.isPaused = false
        for _ in 0..<15 { value.skip() }
        XCTAssertEqual(value.phase, .review); XCTAssertEqual(value.skippedIntervals, 15)
        XCTAssertTrue(value.proposedSets.values.allSatisfy { $0 == 0 })
        value.proposedSets[session.exercises[0].id] = 1
        try WorkoutTracking.setCounts(&state, session: session, day: day, counts: value.proposedSets)
        XCTAssertEqual(WorkoutTracking.progress(state: state, session: session, day: day, exercise: session.exercises[0]).status.completedSets, 1)
        try WorkoutTracking.apply(&state, session: session, day: day, exerciseID: session.exercises[0].id, action: .undo)
        XCTAssertEqual(WorkoutTracking.progress(state: state, session: session, day: day, exercise: session.exercises[0]).status.completedSets, 0)
        XCTAssertTrue(state.history.isEmpty); XCTAssertEqual(state.points, 0)
        value.proposedSets[session.exercises[0].id] = 99
        XCTAssertThrowsError(try WorkoutTracking.setCounts(&state, session: session, day: day, counts: value.proposedSets))
    }
    func testDuplicateAndFreeTextSessionsAreRejectedWithoutTrap() {
        let exercise = GoofyTrainingPlan.workoutA.exercises[0]
        let duplicate = WorkoutSession(id: "duplicate", title: "Invalid", summary: "", exercises: [exercise, exercise])
        XCTAssertFalse(GuidedWorkoutState(session: duplicate, scheduledDay: day, state: TrackerState()).isValid)
        let free = WorkoutSession(id: "free", title: "My plan", summary: "", exercises: [WorkoutExercise(id: "free", title: "5x5 idea", prescription: "No structured target")])
        XCTAssertFalse(GuidedWorkoutState(session: free, scheduledDay: day, state: TrackerState()).isValid)
    }
    func testStrictGregorianDayValidation() {
        for day in ["2024-02-29", "2000-02-29", "2026-12-31", "0001-01-01", "9999-12-31"] { XCTAssertTrue(validWorkoutDay(day), day) }
        for day in ["2026-02-29", "1900-02-29", "2026-04-31", "2026-00-01", "2026-13-01", "2026-01-00", "0000-01-01", "2026-1-01", "２０２６-01-01", "2026-01-01x", "-001-01-01"] { XCTAssertFalse(validWorkoutDay(day), day) }
    }
    func testManualCompletionsSkipUpcomingRowsWithoutRedundantRest() throws {
        let session = GoofyTrainingPlan.workoutA
        var state = TrackerState()
        for exercise in session.exercises.dropFirst() { try WorkoutTracking.apply(&state, session: session, day: day, exerciseID: exercise.id, action: .complete) }
        var value = GuidedWorkoutState(session: session, scheduledDay: day, state: state, secondsPerSet: 15, secondsBothSides: 15)
        value.isPaused = false
        for _ in 0..<15 { value.tick() }
        XCTAssertEqual(value.phase, .rest); XCTAssertNil(value.upcomingExercise)
        value.skip()
        for _ in 0..<15 { value.tick() }
        XCTAssertEqual(value.phase, .review, "No rest is needed when all subsequent work is already confirmed")
        var paused = GuidedWorkoutState(session: session, scheduledDay: day, state: TrackerState())
        try WorkoutTracking.apply(&state, session: session, day: day, exerciseID: session.exercises[0].id, action: .complete)
        paused.mergeActualProgress(state)
        XCTAssertEqual(paused.phase, .review)
        XCTAssertEqual(paused.proposedSets[session.exercises[0].id], 2)
    }
    @MainActor func testPersistedGuidedOccurrenceSurvivesMidnightAndLogsOriginalDay() throws {
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let now = ISO8601DateFormatter().date(from: "2026-12-08T23:59:00Z")!
        let next = now.addingTimeInterval(180)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("guided-\(UUID())/tracker.json")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let store = try GoofyStore(fileURL: url, now: now, calendar: calendar)
        let originalDay = store.dayKey(now)
        let session = GoofyTrainingPlan.session(on: now, calendar: calendar)
        var value = GuidedWorkoutState(session: session, scheduledDay: originalDay, state: store.state)
        value.isPaused = false; value.tick(); value.isPaused = true
        try store.saveGuidedWorkout(value, now: now)
        let reopened = try GoofyStore(fileURL: url, now: next, calendar: calendar)
        XCTAssertEqual(reopened.state.guidedWorkout, value)
        let scheduled = GoofyTrainingPlan.nextSession(state: reopened.state, now: next, calendar: calendar)
        XCTAssertEqual(scheduled.session, session)
        XCTAssertEqual(GoofyStore.dayKey(scheduled.date, calendar: calendar), originalDay)
        value.proposedSets[session.exercises[0].id] = 1
        try reopened.replaceWorkoutExerciseCounts(session: session, day: originalDay, counts: value.proposedSets, now: next)
        let rows = WorkoutTracking.summaries(state: reopened.state, session: session, day: originalDay)
        XCTAssertTrue(reopened.state.history.isEmpty)
        try reopened.recordWorkout(WorkoutReceipt(session: session, day: originalDay, status: .completed, trackedExercises: rows), now: next)
        try reopened.saveGuidedWorkout(nil, now: next)
        XCTAssertEqual(reopened.state.history.first?.workout?.day, originalDay)
        XCTAssertEqual(reopened.state.points, 0); XCTAssertTrue(reopened.state.muscleLogs.isEmpty)
        XCTAssertNil(reopened.state.guidedWorkout)
        let future = GuidedWorkoutState(session: session, scheduledDay: "2099-12-08", state: reopened.state)
        XCTAssertThrowsError(try reopened.saveGuidedWorkout(future, now: next))
    }

    @MainActor func testPlanEditsCancellationAndManualResetOfTimerAreProtected() throws {
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let now = ISO8601DateFormatter().date(from: "2026-12-08T10:00:00Z")!
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("guided-plans-\(UUID())/tracker.json")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let store = try GoofyStore(fileURL: url, now: now, calendar: calendar)
        let a = GoofyTrainingPlan.workoutA, b = GoofyTrainingPlan.workoutB
        try store.recordWorkout(WorkoutReceipt(session: a, day: day, status: .planned), now: now)
        try store.recordWorkout(WorkoutReceipt(session: a, day: day, status: .planned), now: now)
        XCTAssertEqual(store.state.history.count, 1)
        let edited = WorkoutSession(id: a.id, title: "Adjusted A", summary: "Keep the original exercises", exercises: a.exercises, muscles: a.muscles)
        try store.updateWorkoutPlan(originalSessionID: a.id, originalDay: day, replacement: WorkoutReceipt(session: edited, day: day, status: .planned), now: now)
        XCTAssertEqual(store.state.history.first?.workout?.session, edited)
        try store.recordWorkout(WorkoutReceipt(session: b, day: day, status: .planned), now: now)
        XCTAssertThrowsError(try store.updateWorkoutPlan(originalSessionID: a.id, originalDay: day, replacement: WorkoutReceipt(session: b, day: day, status: .planned), now: now))
        try store.updateWorkoutPlan(originalSessionID: a.id, originalDay: day, replacement: nil, now: now)
        XCTAssertEqual(store.state.history.count, 1)
        var timer = GuidedWorkoutState(session: b, scheduledDay: day, state: store.state, secondsPerSet: 15)
        timer.isPaused = false
        for _ in 0..<15 { timer.tick() }
        XCTAssertEqual(timer.proposedSets[b.exercises[0].id], 1)
        try store.saveGuidedWorkout(timer, now: now)
        try store.updateWorkoutExercise(session: b, day: day, exerciseID: b.exercises[1].id, action: .recordSet, now: now)
        XCTAssertEqual(store.state.guidedWorkout?.phase, .review)
        XCTAssertEqual(store.state.guidedWorkout?.isPaused, true)
        XCTAssertEqual(store.state.guidedWorkout?.proposedSets[b.exercises[0].id], 0, "An unconfirmed timer estimate must not overwrite manual actuals")
        XCTAssertEqual(store.state.guidedWorkout?.proposedSets[b.exercises[1].id], 1)
        XCTAssertThrowsError(try store.updateWorkoutPlan(originalSessionID: b.id, originalDay: day, replacement: nil, now: now))
        try store.discardWorkoutProgress(session: b, day: day, now: now)
        XCTAssertNil(store.state.guidedWorkout); XCTAssertTrue(store.state.workoutExerciseProgress.isEmpty)
        try store.updateWorkoutPlan(originalSessionID: b.id, originalDay: day, replacement: nil, now: now)
        XCTAssertTrue(store.state.history.isEmpty); XCTAssertEqual(store.state.points, 0); XCTAssertTrue(store.state.muscleLogs.isEmpty)
    }

}

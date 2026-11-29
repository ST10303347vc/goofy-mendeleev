import Foundation
import XCTest
@testable import LimitBreakCore

final class OfflineWorkoutTests: XCTestCase {
    private func temporaryURL() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathComponent("workouts.json")
    }

    @MainActor
    func testBuilderEditsOrderAndSessionSnapshotSurviveRestart() async throws {
        let url = temporaryURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let store = try OfflineWorkoutStore(fileURL: url)
        let push = WorkoutExercise(name: "  Push-ups  ", sets: 2, reps: 12)
        let squat = WorkoutExercise(name: "Squats", sets: 1, reps: 15)
        let workout = try store.saveWorkout(name: "  Morning  ", exercises: [push, squat])
        XCTAssertEqual(workout.name, "Morning")
        XCTAssertEqual(workout.exercises[0].name, "Push-ups")
        let start = Date(timeIntervalSince1970: 1000)
        try store.start(workoutID: workout.id, now: start)
        let session = try XCTUnwrap(store.activeSession)
        try store.saveWorkout(id: workout.id, name: "Evening", exercises: [squat, push])
        try store.completeSet(sessionID: session.id, exerciseID: push.id, setNumber: 1)
        let restarted = try OfflineWorkoutStore(fileURL: url)
        XCTAssertEqual(restarted.workouts[0].exercises.map(\.id), [squat.id, push.id])
        XCTAssertEqual(restarted.activeSession?.workoutName, "Morning")
        XCTAssertEqual(restarted.activeSession?.exercises, workout.exercises)
        XCTAssertEqual(restarted.activeSession?.completedSets, [1, 0])
        try restarted.completeSet(sessionID: session.id, exerciseID: push.id, setNumber: 1)
        XCTAssertEqual(restarted.activeSession?.completedSets, [1, 0])
        try restarted.completeSet(sessionID: session.id, exerciseID: push.id, setNumber: 2)
        try restarted.completeSet(sessionID: session.id, exerciseID: squat.id, setNumber: 1)
        try restarted.finish(sessionID: session.id, now: start.addingTimeInterval(120))
        XCTAssertNil(restarted.activeSession)
        let finished = try OfflineWorkoutStore(fileURL: url)
        try finished.finish(sessionID: session.id)
        XCTAssertEqual(finished.sessions.count, 1)
        XCTAssertEqual(finished.sessions[0].exercises, workout.exercises)
        XCTAssertEqual(finished.sessions[0].completedAt, start.addingTimeInterval(120))
    }

    @MainActor
    func testValidationAndProgressGuards() async throws {
        let url = temporaryURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let store = try OfflineWorkoutStore(fileURL: url)
        let exercise = WorkoutExercise(name: "Rows", sets: 2, reps: 10)
        XCTAssertThrowsError(try store.saveWorkout(name: " \n", exercises: [exercise]))
        XCTAssertThrowsError(try store.saveWorkout(name: "Routine", exercises: []))
        XCTAssertThrowsError(try store.saveWorkout(name: "Routine", exercises: [exercise, exercise]))
        for invalid in [WorkoutExercise(name: ""), WorkoutExercise(name: "Rows", sets: 0),
                        WorkoutExercise(name: "Rows", sets: 11), WorkoutExercise(name: "Rows", reps: 101),
                        WorkoutExercise(name: String(repeating: "a", count: 101))] {
            XCTAssertThrowsError(try store.saveWorkout(name: "Routine", exercises: [invalid]))
        }
        XCTAssertThrowsError(try store.saveWorkout(name: "Routine", exercises: (0..<51).map { _ in WorkoutExercise(name: "Rows") }))
        let workout = try store.saveWorkout(name: "Routine", exercises: [exercise])
        let start = Date(timeIntervalSince1970: 2000)
        try store.start(workoutID: workout.id, now: start)
        let session = try XCTUnwrap(store.activeSession)
        XCTAssertThrowsError(try store.start(workoutID: workout.id))
        XCTAssertThrowsError(try store.finish(sessionID: session.id))
        XCTAssertThrowsError(try store.completeSet(sessionID: session.id, exerciseID: exercise.id, setNumber: 2))
        XCTAssertThrowsError(try store.completeSet(sessionID: UUID(), exerciseID: exercise.id, setNumber: 1))
        try store.completeSet(sessionID: session.id, exerciseID: exercise.id, setNumber: 1)
        try store.completeSet(sessionID: session.id, exerciseID: exercise.id, setNumber: 2)
        XCTAssertThrowsError(try store.finish(sessionID: session.id, now: start.addingTimeInterval(-1)))
        XCTAssertTrue(store.sessions.isEmpty)
        try store.discardSession(id: session.id)
        XCTAssertNil(try OfflineWorkoutStore(fileURL: url).activeSession)
        XCTAssertTrue(store.sessions.isEmpty)
    }

    @MainActor
    func testFailedEditsAndSetWritesKeepMemoryAndSnapshot() async throws {
        let url = temporaryURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let store = try OfflineWorkoutStore(fileURL: url)
        let exercise = WorkoutExercise(name: "Rows", sets: 1)
        let workout = try store.saveWorkout(name: "Routine", exercises: [exercise])
        try store.start(workoutID: workout.id)
        let active = try XCTUnwrap(store.activeSession)
        let original = try Data(contentsOf: url)
        try FileManager.default.removeItem(at: url)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
        XCTAssertThrowsError(try store.saveWorkout(id: workout.id, name: "Changed", exercises: [exercise]))
        XCTAssertThrowsError(try store.completeSet(sessionID: active.id, exerciseID: exercise.id, setNumber: 1))
        XCTAssertThrowsError(try store.discardSession(id: active.id))
        XCTAssertEqual(store.workouts, [workout])
        XCTAssertEqual(store.activeSession, active)
        try FileManager.default.removeItem(at: url)
        try original.write(to: url)
        XCTAssertEqual(try OfflineWorkoutStore(fileURL: url).activeSession, active)
    }

    @MainActor
    func testFailedFinishDoesNotLoseProgressOrLogSession() async throws {
        let url = temporaryURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let store = try OfflineWorkoutStore(fileURL: url)
        let exercise = WorkoutExercise(name: "Rows", sets: 1)
        let workout = try store.saveWorkout(name: "Routine", exercises: [exercise])
        try store.start(workoutID: workout.id)
        let id = try XCTUnwrap(store.activeSession).id
        try store.completeSet(sessionID: id, exerciseID: exercise.id, setNumber: 1)
        let active = store.activeSession
        let original = try Data(contentsOf: url)
        try FileManager.default.removeItem(at: url)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
        XCTAssertThrowsError(try store.finish(sessionID: id))
        XCTAssertEqual(store.activeSession, active)
        XCTAssertTrue(store.sessions.isEmpty)
        try FileManager.default.removeItem(at: url)
        try original.write(to: url)
        let restored = try OfflineWorkoutStore(fileURL: url)
        try restored.finish(sessionID: id)
        XCTAssertEqual(restored.sessions.count, 1)
    }

    @MainActor
    func testCorruptUnsupportedAndInvalidSnapshotsArePreserved() async throws {
        let url = temporaryURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let store = try OfflineWorkoutStore(fileURL: url)
        let exercise = WorkoutExercise(name: "Rows", sets: 1)
        let workout = try store.saveWorkout(name: "Routine", exercises: [exercise])
        try store.start(workoutID: workout.id)
        let original = try Data(contentsOf: url)
        var invalid = try XCTUnwrap(JSONSerialization.jsonObject(with: original) as? [String: Any])
        var active = try XCTUnwrap(invalid["activeSession"] as? [String: Any])
        active["completedSets"] = [2]
        invalid["activeSession"] = active
        let badProgress = try JSONSerialization.data(withJSONObject: invalid)
        invalid = try XCTUnwrap(JSONSerialization.jsonObject(with: original) as? [String: Any])
        let routines = try XCTUnwrap(invalid["workouts"] as? [Any])
        invalid["workouts"] = routines + routines
        let duplicateIDs = try JSONSerialization.data(withJSONObject: invalid)
        for data in [Data("broken json".utf8), Data("{\"schemaVersion\":99}".utf8), badProgress, duplicateIDs] {
            try data.write(to: url)
            XCTAssertThrowsError(try OfflineWorkoutStore(fileURL: url))
            XCTAssertEqual(try Data(contentsOf: url), data)
        }
    }

    @MainActor
    func testMissingDirectoryCreationFailureLeavesEmptyStore() async throws {
        let url = temporaryURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let blocked = url.deletingLastPathComponent().appendingPathComponent("blocked")
        try Data().write(to: blocked)
        let store = try OfflineWorkoutStore(fileURL: blocked.appendingPathComponent("workouts.json"))
        XCTAssertThrowsError(try store.saveWorkout(name: "Routine", exercises: [WorkoutExercise(name: "Rows")]))
        XCTAssertTrue(store.workouts.isEmpty)
        XCTAssertNil(store.activeSession)
    }
}

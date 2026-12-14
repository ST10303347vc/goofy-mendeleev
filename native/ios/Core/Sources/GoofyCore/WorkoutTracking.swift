import Foundation

public enum WorkoutExerciseAction: Sendable { case recordSet, complete, undo }
public struct WorkoutExerciseStatus: Codable, Equatable, Sendable {
    public var completedSets = 0
    public var isComplete = false
    public init() {}
}
public struct WorkoutExerciseUndo: Codable, Equatable, Sendable {
    public let previous: WorkoutExerciseStatus
    public let order: Int
}
public struct WorkoutExerciseProgress: Codable, Equatable, Sendable {
    public let day: String
    public let sessionID: String
    public let exerciseID: String
    public let targetSets: Int?
    public var status = WorkoutExerciseStatus()
    public var undo: [WorkoutExerciseUndo] = []
    public var remainingSets: Int? { targetSets.map { max(0, $0 - status.completedSets) } }
    var isValid: Bool {
        func valid(_ value: WorkoutExerciseStatus) -> Bool {
            value.completedSets >= 0 && value.completedSets <= (targetSets ?? 0)
                && (targetSets.map { value.isComplete == (value.completedSets == $0) } ?? true)
        }
        return validWorkoutDay(day) && !sessionID.isEmpty && sessionID.count <= 160
            && !exerciseID.isEmpty && exerciseID.count <= 160
            && (targetSets.map { (1...50).contains($0) } ?? true)
            && valid(status) && undo.count <= 50
            && undo.allSatisfy { $0.order > 0 && valid($0.previous) }
            && zip(undo, undo.dropFirst()).allSatisfy { $0.order < $1.order }
    }
}
public struct WorkoutTrackedExercise: Codable, Equatable, Sendable {
    public let exerciseID: String
    public let targetSets: Int?
    public let completedSets: Int?
    public let isComplete: Bool
    public var hasRecordedWork: Bool { isComplete || (completedSets ?? 0) > 0 }
}

/// Set counts are explicit input, independent of points, muscles and workout receipts.
public enum WorkoutTracking {
    public static func key(day: String, sessionID: String, exerciseID: String) -> String {
        "\(day.count)#\(day)\(sessionID.count)#\(sessionID)\(exerciseID.count)#\(exerciseID)"
    }
    public static func progress(state: TrackerState, session: WorkoutSession, day: String, exercise: WorkoutExercise) -> WorkoutExerciseProgress {
        state.workoutExerciseProgress[key(day: day, sessionID: session.id, exerciseID: exercise.id)]
            ?? WorkoutExerciseProgress(day: day, sessionID: session.id, exerciseID: exercise.id, targetSets: exercise.plannedSets)
    }
    public static func summaries(state: TrackerState, session: WorkoutSession, day: String, completingAll: Bool = false) -> [WorkoutTrackedExercise] {
        session.exercises.map { exercise in
            let value = progress(state: state, session: session, day: day, exercise: exercise)
            return WorkoutTrackedExercise(exerciseID: exercise.id, targetSets: exercise.plannedSets,
                completedSets: exercise.plannedSets.map { completingAll ? $0 : value.status.completedSets },
                isComplete: completingAll || value.status.isComplete)
        }
    }
    public static func hasProgress(state: TrackerState, session: WorkoutSession, day: String) -> Bool {
        state.workoutExerciseProgress.values.contains { $0.day == day && $0.sessionID == session.id }
    }
    public static func isComplete(state: TrackerState, session: WorkoutSession, day: String) -> Bool {
        !session.exercises.isEmpty && summaries(state: state, session: session, day: day).allSatisfy(\.isComplete)
    }
    public static func undoableExercise(state: TrackerState, session: WorkoutSession, day: String) -> String? {
        state.workoutExerciseProgress.values.filter { $0.day == day && $0.sessionID == session.id && !$0.undo.isEmpty }
            .max { ($0.undo.last?.order ?? 0) < ($1.undo.last?.order ?? 0) }?.exerciseID
    }
    /// Explicit review input, with one undo entry per changed exercise.
    static func setCounts(_ state: inout TrackerState, session: WorkoutSession, day: String, counts: [String: Int]) throws {
        guard Set(counts.keys) == Set(session.exercises.map(\.id)),
              session.exercises.allSatisfy({ exercise in
                  exercise.plannedSets.map { (0...$0).contains(counts[exercise.id] ?? -1) } == true
              }) else { throw TrackerError.invalidData }
        for exercise in session.exercises {
            let id = key(day: day, sessionID: session.id, exerciseID: exercise.id)
            var value = progress(state: state, session: session, day: day, exercise: exercise)
            guard value.targetSets == exercise.plannedSets else { throw TrackerError.invalidData }
            let count = counts[exercise.id]!
            guard value.status.completedSets != count else { continue }
            let order = state.workoutExerciseProgress.values.filter { $0.day == day && $0.sessionID == session.id }
                .compactMap { $0.undo.last?.order }.max() ?? 0
            guard order < Int.max else { throw TrackerError.numberTooLarge }
            value.undo.append(WorkoutExerciseUndo(previous: value.status, order: order + 1))
            if value.undo.count > 50 { value.undo.removeFirst(value.undo.count - 50) }
            value.status.completedSets = count
            value.status.isComplete = count == exercise.plannedSets
            state.workoutExerciseProgress[id] = value
        }
    }
    static func apply(_ state: inout TrackerState, session: WorkoutSession, day: String, exerciseID: String, action: WorkoutExerciseAction) throws {
        guard Set(session.exercises.map(\.id)).count == session.exercises.count,
              let exercise = session.exercises.first(where: { $0.id == exerciseID }),
              !exercise.id.isEmpty, exercise.id.count <= 160,
              exercise.plannedSets.map({ (1...50).contains($0) }) ?? true else { throw TrackerError.invalidData }
        let id = key(day: day, sessionID: session.id, exerciseID: exerciseID)
        var value = progress(state: state, session: session, day: day, exercise: exercise)
        guard value.targetSets == exercise.plannedSets else { throw TrackerError.invalidData }
        if case .undo = action {
            guard let previous = value.undo.popLast() else { return }
            value.status = previous.previous
        } else {
            guard !value.status.isComplete else { return }
            let old = value.status
            switch action {
            case .recordSet:
                guard let target = exercise.plannedSets else { throw TrackerError.invalidData }
                value.status.completedSets = min(target, old.completedSets + 1)
                value.status.isComplete = value.status.completedSets == target
            case .complete:
                value.status.completedSets = exercise.plannedSets ?? 0
                value.status.isComplete = true
            case .undo: break
            }
            let lastOrder = state.workoutExerciseProgress.values.filter { $0.day == day && $0.sessionID == session.id }
                .compactMap { $0.undo.last?.order }.max() ?? 0
            guard lastOrder < Int.max else { throw TrackerError.numberTooLarge }
            value.undo.append(WorkoutExerciseUndo(previous: old, order: lastOrder + 1))
        }
        state.workoutExerciseProgress[id] = value
    }
}

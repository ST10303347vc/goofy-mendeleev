import Foundation

public struct WorkoutExercise: Codable, Identifiable, Equatable {
    public let id: UUID
    public var name: String
    public var sets: Int
    public var reps: Int

    public init(id: UUID = UUID(), name: String, sets: Int = 3, reps: Int = 10) {
        self.id = id; self.name = name; self.sets = sets; self.reps = reps
    }
}

public struct OfflineWorkout: Codable, Identifiable, Equatable {
    public let id: UUID
    public let name: String
    /// Array order is exercise order. Edits never change a session snapshot.
    public let exercises: [WorkoutExercise]
    public let createdAt: Date
}

public struct OfflineWorkoutSession: Codable, Identifiable, Equatable {
    public let id: UUID
    public let workoutID: UUID
    public let workoutName: String
    public let exercises: [WorkoutExercise]
    public let startedAt: Date
    public fileprivate(set) var completedSets: [Int]
    public fileprivate(set) var completedAt: Date?
    public var isReadyToFinish: Bool {
        completedSets == exercises.map(\.sets)
    }
}

public enum OfflineWorkoutError: LocalizedError {
    case invalidRoutine, missingWorkout, activeSessionExists, missingSession
    case invalidProgress, incompleteSession, invalidDate, unsupportedVersion, invalidData

    public var errorDescription: String? {
        switch self {
        case .invalidRoutine: return "Use a workout name and 1–50 named exercises. Names may have up to 100 characters; sets must be 1–10 and reps 1–100."
        case .missingWorkout: return "This workout could not be found."
        case .activeSessionExists: return "Finish or discard your current session before starting another."
        case .missingSession: return "This active session could not be found."
        case .invalidProgress: return "This set is no longer the next set. Refresh and try again."
        case .incompleteSession: return "Complete every set before saving the session."
        case .invalidDate: return "The device time is earlier than the session start. Check your clock and try again."
        case .unsupportedVersion: return "This workout file needs a newer app. Your file has not been changed."
        case .invalidData: return "The workout file could not be validated. Your file has not been changed."
        }
    }
}

/// Preview-only single writer; no existing SQLite data, scoring, or sync is used.
/// Every operation replaces one snapshot atomically before publishing memory.
@MainActor
public final class OfflineWorkoutStore {
    private struct Snapshot: Codable {
        var schemaVersion = 1
        var workouts: [OfflineWorkout] = []
        var sessions: [OfflineWorkoutSession] = []
        var activeSession: OfflineWorkoutSession?
    }
    private struct Version: Decodable { let schemaVersion: Int }
    private var snapshot: Snapshot
    private let fileURL: URL
    public var workouts: [OfflineWorkout] { snapshot.workouts }
    public var sessions: [OfflineWorkoutSession] { snapshot.sessions }
    public var activeSession: OfflineWorkoutSession? { snapshot.activeSession }

    public init(fileURL: URL) throws {
        self.fileURL = fileURL
        if FileManager.default.fileExists(atPath: fileURL.path) {
            let data = try Data(contentsOf: fileURL)
            do {
                let decoder = JSONDecoder()
                guard try decoder.decode(Version.self, from: data).schemaVersion == 1 else {
                    throw OfflineWorkoutError.unsupportedVersion
                }
                let decoded = try decoder.decode(Snapshot.self, from: data)
                guard Self.valid(decoded) else { throw OfflineWorkoutError.invalidData }
                snapshot = decoded
            } catch let error as OfflineWorkoutError { throw error }
            catch { throw OfflineWorkoutError.invalidData }
        } else { snapshot = Snapshot() }
    }

    @discardableResult
    public func saveWorkout(id: UUID? = nil, name: String, exercises: [WorkoutExercise], now: Date = Date()) throws -> OfflineWorkout {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let exercises = exercises.map { item -> WorkoutExercise in
            var item = item; item.name = item.name.trimmingCharacters(in: .whitespacesAndNewlines); return item
        }
        guard Self.validRoutine(name: name, exercises: exercises), Self.validDate(now) else {
            throw OfflineWorkoutError.invalidRoutine
        }
        var next = snapshot
        let workout: OfflineWorkout
        if let id {
            guard let index = next.workouts.firstIndex(where: { $0.id == id }) else { throw OfflineWorkoutError.missingWorkout }
            workout = OfflineWorkout(id: id, name: name, exercises: exercises, createdAt: next.workouts[index].createdAt)
            next.workouts[index] = workout
        } else {
            workout = OfflineWorkout(id: UUID(), name: name, exercises: exercises, createdAt: now)
            next.workouts.insert(workout, at: 0)
        }
        try persist(next)
        return workout
    }

    public func start(workoutID: UUID, now: Date = Date()) throws {
        guard activeSession == nil else { throw OfflineWorkoutError.activeSessionExists }
        guard let workout = workouts.first(where: { $0.id == workoutID }) else { throw OfflineWorkoutError.missingWorkout }
        guard Self.validDate(now) else { throw OfflineWorkoutError.invalidDate }
        var next = snapshot
        next.activeSession = OfflineWorkoutSession(id: UUID(), workoutID: workout.id, workoutName: workout.name,
            exercises: workout.exercises, startedAt: now, completedSets: workout.exercises.map { _ in 0 }, completedAt: nil)
        try persist(next)
    }

    /// An explicit set number makes a repeated action idempotent, including after restart.
    public func completeSet(sessionID: UUID, exerciseID: UUID, setNumber: Int) throws {
        guard var session = activeSession, session.id == sessionID else { throw OfflineWorkoutError.missingSession }
        guard let index = session.exercises.firstIndex(where: { $0.id == exerciseID }),
              (1...session.exercises[index].sets).contains(setNumber) else { throw OfflineWorkoutError.invalidProgress }
        if setNumber <= session.completedSets[index] { return }
        guard setNumber == session.completedSets[index] + 1 else { throw OfflineWorkoutError.invalidProgress }
        session.completedSets[index] = setNumber
        var next = snapshot; next.activeSession = session
        try persist(next)
    }

    public func finish(sessionID: UUID, now: Date = Date()) throws {
        if sessions.contains(where: { $0.id == sessionID }) { return }
        guard var session = activeSession, session.id == sessionID else { throw OfflineWorkoutError.missingSession }
        guard session.isReadyToFinish else { throw OfflineWorkoutError.incompleteSession }
        guard Self.validDate(now), now >= session.startedAt else { throw OfflineWorkoutError.invalidDate }
        session.completedAt = now
        var next = snapshot; next.sessions.insert(session, at: 0); next.activeSession = nil
        try persist(next)
    }

    public func discardSession(id: UUID) throws {
        guard activeSession?.id == id else { throw OfflineWorkoutError.missingSession }
        var next = snapshot; next.activeSession = nil
        try persist(next)
    }

    private func persist(_ next: Snapshot) throws {
        let data = try JSONEncoder().encode(next)
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: fileURL, options: .atomic)
        snapshot = next
    }

    private static func validDate(_ date: Date) -> Bool { date.timeIntervalSinceReferenceDate.isFinite }
    private static func validName(_ name: String) -> Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && name.count <= 100
    }
    private static func validRoutine(name: String, exercises: [WorkoutExercise]) -> Bool {
        validName(name) && (1...50).contains(exercises.count) && Set(exercises.map(\.id)).count == exercises.count &&
        exercises.allSatisfy { validName($0.name) && (1...10).contains($0.sets) && (1...100).contains($0.reps) }
    }
    private static func validSession(_ session: OfflineWorkoutSession, completed: Bool) -> Bool {
        guard validRoutine(name: session.workoutName, exercises: session.exercises), validDate(session.startedAt),
              session.completedSets.count == session.exercises.count,
              zip(session.completedSets, session.exercises).allSatisfy({ (0...$0.1.sets).contains($0.0) }) else { return false }
        if completed {
            guard let end = session.completedAt else { return false }
            return validDate(end) && end >= session.startedAt && session.isReadyToFinish
        }
        return session.completedAt == nil
    }
    private static func valid(_ snapshot: Snapshot) -> Bool {
        Set(snapshot.workouts.map(\.id)).count == snapshot.workouts.count &&
        Set(snapshot.sessions.map(\.id)).count == snapshot.sessions.count &&
        snapshot.workouts.allSatisfy { validDate($0.createdAt) && validRoutine(name: $0.name, exercises: $0.exercises) } &&
        snapshot.sessions.allSatisfy { validSession($0, completed: true) } &&
        (snapshot.activeSession.map { active in validSession(active, completed: false) && !snapshot.sessions.contains(where: { $0.id == active.id }) } ?? true)
    }
}

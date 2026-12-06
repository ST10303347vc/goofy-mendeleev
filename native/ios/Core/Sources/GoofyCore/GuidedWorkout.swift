import Foundation

public enum GuidedWorkoutPhase: String, Codable, Sendable { case work, rest, review }

/// Work intervals require the foreground. An explicitly enabled background rest uses a durable deadline.
public struct GuidedWorkoutState: Codable, Equatable, Sendable {
    public let session: WorkoutSession
    public let scheduledDay: String
    public var phase: GuidedWorkoutPhase = .work
    public var exerciseIndex: Int = 0
    public var setNumber: Int = 1
    public var remainingSeconds: Int
    public var durationSeconds: Int
    public var secondsPerSet: Int
    public var secondsBothSides: Int
    public var soundEnabled: Bool
    public var voiceEnabled: Bool? = nil
    public var proposedSets: [String: Int]
    public var skippedIntervals: Int = 0
    public var elapsedSeconds: Int = 0
    public var isPaused = true
    public var restDeadline: Date? = nil

    public init(session: WorkoutSession, scheduledDay: String, state: TrackerState,
                secondsPerSet: Int = 60, secondsBothSides: Int = 90, soundEnabled: Bool = false, voiceEnabled: Bool = false) {
        self.session = session; self.scheduledDay = scheduledDay
        self.secondsPerSet = secondsPerSet; self.secondsBothSides = secondsBothSides; self.soundEnabled = soundEnabled; self.voiceEnabled = voiceEnabled
        proposedSets = [:]
        for exercise in session.exercises {
            proposedSets[exercise.id] = WorkoutTracking.progress(state: state, session: session, day: scheduledDay, exercise: exercise).status.completedSets
        }
        remainingSeconds = secondsPerSet; durationSeconds = secondsPerSet
        if let index = session.exercises.firstIndex(where: { (proposedSets[$0.id] ?? 0) < ($0.plannedSets ?? 0) }) {
            exerciseIndex = index
            setNumber = (proposedSets[session.exercises[index].id] ?? 0) + 1
            remainingSeconds = workDuration; durationSeconds = remainingSeconds
        } else { phase = .review }
    }
    public var exercise: WorkoutExercise? { session.exercises.indices.contains(exerciseIndex) ? session.exercises[exerciseIndex] : nil }
    public var workDuration: Int { exercise?.repetitionDescription?.contains("each side") == true ? secondsBothSides : secondsPerSet }
    public var isValid: Bool {
        WorkoutReceipt(session: session, day: scheduledDay, status: .planned).isValid
        && !session.exercises.isEmpty && session.exercises.allSatisfy { $0.plannedSets != nil }
        && Set(session.exercises.map(\.id)).count == session.exercises.count
        && session.exercises.indices.contains(exerciseIndex)
        && (1...(exercise?.plannedSets ?? 1)).contains(setNumber)
        && (15...600).contains(secondsPerSet) && (15...600).contains(secondsBothSides)
        && (0...3_600).contains(remainingSeconds) && (15...3_600).contains(durationSeconds)
        && (restDeadline.map { $0.timeIntervalSince1970.isFinite && (-2_208_988_800...253_402_300_799).contains($0.timeIntervalSince1970) && phase == .rest && !isPaused } ?? true)
        && remainingSeconds <= durationSeconds && skippedIntervals >= 0 && skippedIntervals <= 3_000
        && elapsedSeconds >= 0 && elapsedSeconds <= 10_000_000
        && Set(proposedSets.keys) == Set(session.exercises.map(\.id))
        && session.exercises.allSatisfy { (0...($0.plannedSets ?? 0)).contains(proposedSets[$0.id] ?? -1) }
    }
    public mutating func prepareForBackground(allowRest: Bool, now: Date) {
        if phase == .rest, !isPaused, allowRest, remainingSeconds > 0 {
            if restDeadline == nil { restDeadline = now.addingTimeInterval(Double(remainingSeconds)) }
            reconcileBackgroundRest(now: now)
        } else { isPaused = true; restDeadline = nil }
    }
    public mutating func reconcileBackgroundRest(now: Date) {
        guard let deadline = restDeadline else { return }
        guard phase == .rest, !isPaused, now.timeIntervalSince1970.isFinite else { isPaused = true; restDeadline = nil; return }
        let left = deadline.timeIntervalSince(now)
        guard left <= Double(durationSeconds) + 1 else { isPaused = true; restDeadline = nil; return }
        let nextRemaining = left <= 0 ? 0 : Int(min(Double(durationSeconds), ceil(left)))
        elapsedSeconds = min(10_000_000, elapsedSeconds + max(0, remainingSeconds - nextRemaining))
        remainingSeconds = nextRemaining
        if nextRemaining == 0 {
            restDeadline = nil
            advance(completedInterval: false)
            isPaused = true
        }
    }
    public mutating func tick() {
        guard !isPaused, phase != .review else { return }
        remainingSeconds = max(0, remainingSeconds - 1)
        elapsedSeconds += 1
        if remainingSeconds == 0 { advance(completedInterval: true) }
    }
    public mutating func extend() {
        guard phase != .review else { return }
        let addition = min(30, 3_600 - durationSeconds)
        remainingSeconds += addition; durationSeconds += addition
        if let deadline = restDeadline { restDeadline = deadline.addingTimeInterval(Double(addition)) }
    }
    public mutating func skip() {
        guard phase != .review else { return }
        skippedIntervals += 1
        advance(completedInterval: false)
    }
    public mutating func review() { phase = .review; isPaused = true; restDeadline = nil }
    /// Refresh estimates against explicit manual work before resuming a saved timer.
    public mutating func mergeActualProgress(_ state: TrackerState) {
        for exercise in session.exercises {
            let actual = WorkoutTracking.progress(state: state, session: session, day: scheduledDay, exercise: exercise).status.completedSets
            proposedSets[exercise.id] = max(proposedSets[exercise.id] ?? 0, actual)
        }
        if phase == .work, let exercise, (proposedSets[exercise.id] ?? 0) >= setNumber {
            advance(completedInterval: false)
        } else if phase == .rest, nextPosition == nil { review() }
    }
    private var nextPosition: (index: Int, set: Int)? {
        for index in exerciseIndex..<session.exercises.count {
            let exercise = session.exercises[index]
            let number = max(index == exerciseIndex ? setNumber + 1 : 1, (proposedSets[exercise.id] ?? 0) + 1)
            if number <= (exercise.plannedSets ?? 0) { return (index, number) }
        }
        return nil
    }
    public var upcomingExercise: WorkoutExercise? {
        guard let position = nextPosition, position.index != exerciseIndex else { return nil }
        return session.exercises[position.index]
    }
    private mutating func advance(completedInterval: Bool) {
        restDeadline = nil
        guard let exercise else { review(); return }
        if phase == .work && completedInterval {
            proposedSets[exercise.id] = min(exercise.plannedSets ?? 0, (proposedSets[exercise.id] ?? 0) + 1)
            guard nextPosition != nil else { review(); return }
            phase = .rest
            durationSeconds = Self.restSeconds(exercise)
        } else {
            guard let next = nextPosition else { review(); return }
            exerciseIndex = next.index; setNumber = next.set
            phase = .work; durationSeconds = workDuration
        }
        remainingSeconds = durationSeconds
    }
    public static func restSeconds(_ exercise: WorkoutExercise) -> Int {
        // Structured metadata is catalogue-owned. Only exact catalogue prescriptions qualify.
        let canonical = (GoofyTrainingPlan.workoutA.exercises + GoofyTrainingPlan.workoutB.exercises)
            .first { $0.id == exercise.id && $0.prescription == exercise.prescription }
        guard canonical != nil else { return 90 }
        if exercise.prescription.contains("60–90 sec") { return 60 }
        if exercise.prescription.contains("90") { return 90 }
        return 120
    }
}

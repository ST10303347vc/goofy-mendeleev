import Foundation

private func trainingDayKey(_ date: Date, calendar: Calendar) -> String {
    let c = calendar.dateComponents([.year, .month, .day], from: date)
    return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
}
func validWorkoutDay(_ key: String) -> Bool {
    let bytes = Array(key.utf8)
    guard bytes.count == 10, bytes[4] == 45, bytes[7] == 45,
          [0, 1, 2, 3, 5, 6, 8, 9].allSatisfy({ (48...57).contains(bytes[$0]) }) else { return false }
    let year = Int(bytes[0] - 48) * 1000 + Int(bytes[1] - 48) * 100 + Int(bytes[2] - 48) * 10 + Int(bytes[3] - 48)
    let month = Int(bytes[5] - 48) * 10 + Int(bytes[6] - 48)
    let day = Int(bytes[8] - 48) * 10 + Int(bytes[9] - 48)
    guard (1...9999).contains(year), (1...12).contains(month) else { return false }
    let leap = year % 4 == 0 && (year % 100 != 0 || year % 400 == 0)
    let days = [31, leap ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
    return (1...days[month - 1]).contains(day)
}

public struct WorkoutExercise: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let prescription: String
    public let plannedSets: Int?
    public let repetitionDescription: String?
    public init(id: String, title: String, prescription: String, plannedSets: Int? = nil, repetitionDescription: String? = nil) {
        self.id = id; self.title = title; self.prescription = prescription
        self.plannedSets = plannedSets; self.repetitionDescription = repetitionDescription
    }
}
public struct WorkoutSession: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let summary: String
    public let exercises: [WorkoutExercise]
    public let muscles: [MuscleGroup]
    public let optional: Bool
    public let recovery: Bool
    public init(id: String, title: String, summary: String, exercises: [WorkoutExercise] = [], muscles: [MuscleGroup] = [], optional: Bool = false, recovery: Bool = false) {
        self.id = id; self.title = title; self.summary = summary; self.exercises = exercises
        self.muscles = muscles; self.optional = optional; self.recovery = recovery
    }
    enum CodingKeys: String, CodingKey { case id, title, summary, exercises, muscles, optional, recovery }
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(String.self, forKey: .id)
        title = try values.decode(String.self, forKey: .title)
        summary = try values.decodeIfPresent(String.self, forKey: .summary) ?? ""
        muscles = try values.decodeIfPresent([MuscleGroup].self, forKey: .muscles) ?? []
        optional = try values.decodeIfPresent(Bool.self, forKey: .optional) ?? false
        recovery = try values.decodeIfPresent(Bool.self, forKey: .recovery) ?? false
        let decoded = try values.decodeIfPresent([WorkoutExercise].self, forKey: .exercises) ?? []
        // Only exact saved built-in prescriptions can recover structured catalogue metadata.
        // In particular, a custom session with familiar-looking text is never inferred.
        let builtIn = id == "athlete-lift-a" ? GoofyTrainingPlan.workoutA : id == "athlete-lift-b" ? GoofyTrainingPlan.workoutB : nil
        // Older native template plans used a fresh custom UUID. Recover metadata only
        // from the entire untouched catalogue snapshot, never free-text prescriptions.
        let legacyUUID = id.hasPrefix("custom-") && UUID(uuidString: String(id.dropFirst(7))) != nil
        let savedTitle = title
        let legacyTemplate = legacyUUID ? [GoofyTrainingPlan.workoutA, GoofyTrainingPlan.workoutB].first { template in
            savedTitle == template.title && decoded.count == template.exercises.count
                && zip(decoded, template.exercises).allSatisfy { saved, original in
                    saved.id == original.id && saved.title == original.title && saved.prescription == original.prescription
                        && ((saved.plannedSets == nil && saved.repetitionDescription == nil)
                            || (saved.plannedSets == original.plannedSets && saved.repetitionDescription == original.repetitionDescription))
                }
        } : nil
        let canonical = (builtIn ?? legacyTemplate)?.exercises ?? []
        exercises = decoded.map { exercise in
            guard exercise.plannedSets == nil, exercise.repetitionDescription == nil,
                  let match = canonical.first(where: { $0.id == exercise.id && $0.prescription == exercise.prescription }) else { return exercise }
            return WorkoutExercise(id: exercise.id, title: exercise.title, prescription: exercise.prescription,
                plannedSets: match.plannedSets, repetitionDescription: match.repetitionDescription)
        }
    }

}
public enum WorkoutReceiptStatus: String, Codable, Sendable { case planned, completed }
public struct WorkoutReceipt: Codable, Equatable, Sendable {
    public let session: WorkoutSession
    public let day: String
    public let status: WorkoutReceiptStatus
    public let minutes: Int?
    public let effort: Int?
    public let notes: String
    public let marksMusclesTrained: Bool
    public let trackedExercises: [WorkoutTrackedExercise]?
    public init(session: WorkoutSession, day: String, status: WorkoutReceiptStatus, minutes: Int? = nil, effort: Int? = nil, notes: String = "", marksMusclesTrained: Bool = false, trackedExercises: [WorkoutTrackedExercise]? = nil) {
        self.session = session; self.day = day; self.status = status; self.minutes = minutes
        self.effort = effort; self.notes = notes; self.marksMusclesTrained = marksMusclesTrained
        self.trackedExercises = trackedExercises
    }
    public var isValid: Bool {
        let validTracking = trackedExercises.map { rows in
            rows.map(\.exerciseID) == session.exercises.map(\.id)
                && Set(rows.map(\.exerciseID)).count == rows.count
                && zip(rows, session.exercises).allSatisfy { row, exercise in
                    row.targetSets == exercise.plannedSets && (row.targetSets.map { target in
                        (1...50).contains(target) && row.completedSets.map { (0...target).contains($0) && row.isComplete == ($0 == target) } == true
                    } ?? (row.completedSets == nil))
                }
        } ?? true
        return validTracking && Set(session.exercises.map(\.id)).count == session.exercises.count && validWorkoutDay(day) && !session.id.isEmpty && session.id.count <= 160 && !session.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && session.title.count <= 160 && session.summary.count <= 2_000 && session.exercises.count <= 30
            && session.exercises.allSatisfy { !$0.id.isEmpty && $0.id.count <= 160 && !$0.title.isEmpty && $0.title.count <= 160 && $0.prescription.count <= 500 && ($0.plannedSets.map { (1...50).contains($0) } ?? true) && ($0.repetitionDescription?.count ?? 0) <= 500 }
            && notes.count <= 2_000 && (minutes == nil || (1...1_440).contains(minutes!))
            && (effort == nil || (0...10).contains(effort!))
            && (status == .planned || minutes != nil || !notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || trackedExercises?.contains(where: \.hasRecordedWork) == true)
    }
}
public struct ScheduledWorkout: Equatable, Sendable {
    public let date: Date
    public let session: WorkoutSession
    public let isToday: Bool
    public let isCustom: Bool
}

/// Starting-volume templates from packages/core/src/scoring/training.ts, eight-week plan week 1.
/// This independent iPhone plan does not infer a desktop user's selected week or advance loads.
public enum GoofyTrainingPlan {
    public static func date(forDay day: String, calendar: Calendar = .current) -> Date? {
        guard validWorkoutDay(day) else { return nil }
        let fields = day.split(separator: "-").compactMap { Int($0) }
        return calendar.date(from: DateComponents(year: fields[0], month: fields[1], day: fields[2], hour: 12))
    }
    /// Desktop's 189-session annual fitness target, using only unique local completions.
    public static func yearlyCompletedSessions(state: TrackerState, now: Date, calendar: Calendar = .current) -> Int {
        let year = calendar.component(.year, from: now)
        let today = trainingDayKey(now, calendar: calendar)
        let prefix = String(format: "%04d-", year)
        return Set(state.history.compactMap { activity -> String? in
            guard let receipt = activity.workout, receipt.status == .completed, !receipt.session.recovery,
                  receipt.day.hasPrefix(prefix), receipt.day <= today else { return nil }
            return receipt.day + ":" + receipt.session.id
        }).count
    }

    public static func fitnessProgress(state: TrackerState, now: Date, calendar: Calendar = .current) -> Double {
        min(100, Double(yearlyCompletedSessions(state: state, now: now, calendar: calendar)) * 100 / 189)
    }

    private static func exercise(_ id: String, _ title: String, _ dose: String, sets: Int? = nil, repetitions: String? = nil) -> WorkoutExercise {
        WorkoutExercise(id: id, title: title, prescription: dose, plannedSets: sets, repetitionDescription: repetitions)
    }
    public static let workoutA = WorkoutSession(id: "athlete-lift-a", title: "Workout A", summary: "Split squat · pull-up · press", exercises: [
        exercise("db-split-squat", "Dumbbell split squat", "2 × 8–12 each side · 3 reps in reserve · 90–120 sec rest", sets: 2, repetitions: "8–12 reps · each side"),
        exercise("pull-up", "Pull-up", "3 × 2–5 · 3 reps in reserve · 2–3 min rest", sets: 3, repetitions: "2–5 reps"),
        exercise("db-bench-press", "Dumbbell bench press", "2 × 8–12 · 3 reps in reserve · 2–3 min rest", sets: 2, repetitions: "8–12 reps"),
        exercise("band-hamstring-curl", "Band hamstring curl", "2 × 12–20 · 3 reps in reserve · 60–90 sec rest", sets: 2, repetitions: "12–20 reps"),
        exercise("stable-dip", "Dip on stable supports", "2 × 6–10 · 3 reps in reserve · 2–3 min rest", sets: 2, repetitions: "6–10 reps"),
        exercise("db-calf-raise", "Standing dumbbell calf raise", "2 × 12–20 · 3 reps in reserve · 60–90 sec rest", sets: 2, repetitions: "12–20 reps"),
        exercise("ab-wheel", "Kneeling ab-wheel rollout", "2 × 4–6 · 3 reps in reserve · 90–120 sec rest", sets: 2, repetitions: "4–6 reps"),
    ], muscles: [.quads, .glutes, .back, .biceps, .forearms, .chest, .triceps, .shoulders, .hamstrings, .calves, .core])
    public static let workoutB = WorkoutSession(id: "athlete-lift-b", title: "Workout B", summary: "Goblet squat · pull-up · hip thrust", exercises: [
        exercise("goblet-squat", "Goblet squat", "2 × 10–15 · 3 reps in reserve · 2 min rest", sets: 2, repetitions: "10–15 reps"),
        exercise("pull-up", "Pull-up", "3 × 2–5 · 3 reps in reserve · 2–3 min rest", sets: 3, repetitions: "2–5 reps"),
        exercise("db-hip-thrust", "Dumbbell hip thrust", "2 × 10–15 · 3 reps in reserve · 90–120 sec rest", sets: 2, repetitions: "10–15 reps"),
        exercise("one-arm-db-row", "Bench-supported one-arm dumbbell row", "2 × 10–15 each side · 3 reps in reserve · 90 sec rest", sets: 2, repetitions: "10–15 reps · each side"),
        exercise("stable-dip", "Dip on stable supports", "2 × 6–10 · 3 reps in reserve · 2–3 min rest", sets: 2, repetitions: "6–10 reps"),
        exercise("band-hamstring-curl", "Band hamstring curl", "2 × 12–20 · 3 reps in reserve · 60–90 sec rest", sets: 2, repetitions: "12–20 reps"),
        exercise("db-calf-raise", "Standing dumbbell calf raise", "2 × 12–20 · 3 reps in reserve · 60–90 sec rest", sets: 2, repetitions: "12–20 reps"),
    ], muscles: [.quads, .glutes, .core, .back, .biceps, .forearms, .hamstrings, .chest, .triceps, .shoulders, .calves])

    public static func session(on date: Date, calendar: Calendar = .current) -> WorkoutSession {
        switch calendar.component(.weekday, from: date) {
        case 2: return boxing("Boxing · Full fitness")
        case 3: return workoutA
        case 4: return boxing("Boxing · Technique")
        case 5: return WorkoutSession(id: "athlete-run", title: "Thursday easy run", summary: "Up to 2.5 km at conversational effort", exercises: [exercise("easy-run", "Easy run or walk", "Full-sentence pace · walk if tired · hold distance if boxing suffers")], muscles: [.quads, .hamstrings, .glutes, .calves])
        case 6: return boxing("Boxing · Sparring")
        case 7: return workoutB
        default: return WorkoutSession(id: "athlete-recovery", title: "Rest or easy walk", summary: "Recovery day · comfortable movement or rest", optional: true, recovery: true)
        }
    }
    private static func boxing(_ title: String) -> WorkoutSession {
        WorkoutSession(id: "boxing", title: title, summary: "Coach-led session · record time and effort", exercises: [exercise("boxing", "Boxing", "Work with your coach. Record minutes, effort and a footwork or stamina note.")], muscles: [.shoulders, .triceps, .core, .quads, .calves])
    }
    public static func completed(_ session: WorkoutSession, day: String, state: TrackerState) -> Bool {
        state.history.contains { $0.workout?.session.id == session.id && $0.workout?.day == day && $0.workout?.status == .completed }
    }
    public static func customPlans(state: TrackerState, on day: String) -> [WorkoutSession] {
        state.history.compactMap { item in
            guard let receipt = item.workout, receipt.status == .planned, receipt.day == day,
                  !completed(receipt.session, day: day, state: state) else { return nil }
            return receipt.session
        }
    }
    public static func nextSession(state: TrackerState, now: Date, calendar: Calendar = .current) -> ScheduledWorkout {
        if let guided = state.guidedWorkout, guided.isValid,
           !completed(guided.session, day: guided.scheduledDay, state: state) {
            if let date = date(forDay: guided.scheduledDay, calendar: calendar) {
                return ScheduledWorkout(date: date, session: guided.session, isToday: guided.scheduledDay == trainingDayKey(now, calendar: calendar), isCustom: guided.session.id.hasPrefix("custom-"))
            }
        }
        // Keep an explicitly tracked occurrence reachable after midnight until it is logged.
        let trackedDays = Set(state.workoutExerciseProgress.values.map(\.day)).filter { $0 <= trainingDayKey(now, calendar: calendar) }.sorted(by: >)
        for day in trackedDays {
            let ids = Set(state.workoutExerciseProgress.values.filter { $0.day == day && ($0.status.completedSets > 0 || $0.status.isComplete) }.map(\.sessionID))
            let candidates = customPlans(state: state, on: day) + [workoutA, workoutB]
            if let session = candidates.first(where: { ids.contains($0.id) && !completed($0, day: day, state: state) }) {
                if let date = date(forDay: day, calendar: calendar) { return ScheduledWorkout(date: date, session: session, isToday: day == trainingDayKey(now, calendar: calendar), isCustom: session.id.hasPrefix("custom-")) }
            }
        }
        for offset in 0...14 {
            let date = calendar.date(byAdding: .day, value: offset, to: now) ?? now
            let day = trainingDayKey(date, calendar: calendar)
            if let custom = customPlans(state: state, on: day).first {
                return ScheduledWorkout(date: date, session: custom, isToday: offset == 0, isCustom: true)
            }
            let session = session(on: date, calendar: calendar)
            if !session.recovery && !completed(session, day: day, state: state) {
                return ScheduledWorkout(date: date, session: session, isToday: offset == 0, isCustom: false)
            }
        }
        // A future scheduled day remains useful even with unusually extensive pre-existing history.
        let date = calendar.date(byAdding: .day, value: 15, to: now) ?? now
        return ScheduledWorkout(date: date, session: session(on: date, calendar: calendar), isToday: false, isCustom: false)
    }
}

public struct LocalTrackerInsight: Identifiable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let detail: String
}
public enum GoofyLocalInsights {
    public static func summary(state: TrackerState, now: Date, calendar: Calendar = .current) -> [LocalTrackerInsight] {
        let tasks = state.tasks.filter { $0.parentID == nil && !$0.completed }
        let priority = tasks.filter(\.priority).count
        let day = trainingDayKey(now, calendar: calendar)
        let habits = state.habits.filter { $0.checkIns.contains(day) }.count
        let next = GoofyTrainingPlan.nextSession(state: state, now: now, calendar: calendar)
        return [
            LocalTrackerInsight(id: "focus", title: "One next step", detail: "\(tasks.count) open tasks, including \(priority) priority. Choose one small next step."),
            LocalTrackerInsight(id: "habits", title: "Today's rhythm", detail: "\(habits) of \(state.habits.count) Build habits checked in. \(state.waterML[day] ?? 0) ml water logged."),
            LocalTrackerInsight(id: "training", title: "Next workout", detail: "\(next.session.title) · \(next.isToday ? "today" : next.date.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, calendar: calendar, timeZone: calendar.timeZone))). Your local plan is separate from desktop."),
        ]
    }
    public static func taskDraft(from text: String) -> String {
        var title = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if title.lowercased().hasPrefix("add ") { title = String(title.dropFirst(4)).trimmingCharacters(in: .whitespacesAndNewlines) }
        return String(title.prefix(160))
    }
}

import Foundation

public enum TaskRepeat: String, Codable, CaseIterable, Sendable { case never, daily, weekly }
public struct TrackerTask: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var title: String
    public var notes: String
    public let parentID: UUID?
    public var repeatInterval: TaskRepeat
    public var priority: Bool
    public var completed: Bool
    public var completedAt: Date?
    public var completionPoints: Int?
}
public struct BuildHabit: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var title: String
    public var checkIns: Set<String>
}
public struct Activity: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public let date: Date
    public let title: String
    public let detail: String
    public let points: Int
    public let kind: String
    public var subjectID: UUID? = nil
    public var journalDay: String? = nil
    public var workout: WorkoutReceipt? = nil
}
/// Measurements remain separate from rewarded activity and widget snapshots.
public struct WeightEntry: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var day: String
    public var kilograms: Double
    public init(id: UUID = UUID(), day: String, kilograms: Double) { self.id = id; self.day = day; self.kilograms = kilograms }
}
public enum WeightUnit: String, Codable, CaseIterable, Sendable {
    case kg, lb
    public func display(_ kilograms: Double) -> Double { self == .kg ? kilograms : kilograms * 2.2046226218 }
    public func kilograms(_ value: Double) -> Double { self == .kg ? value : value / 2.2046226218 }
}

public struct TrackerState: Codable, Equatable, Sendable {
    public var schemaVersion = 2
    public var tasks: [TrackerTask] = []
    public var habits: [BuildHabit] = []
    public var waterML: [String: Int] = [:]
    public var reflections: [String: String] = [:]
    public var history: [Activity] = []
    public var workoutExerciseProgress: [String: WorkoutExerciseProgress] = [:]
    public var muscleLogs: [String: [Date]] = [:]
    public var weightEntries: [WeightEntry] = []
    public var weightTargetKG: Double?
    public var weightUnit: WeightUnit = .kg
    public var points = 0
    public var lastRefreshDay: String?
    public var calendarTimeZoneIdentifier: String?
    public var privacyMigrationNotice = false
    public var fitnessVisible = true
    public var liveActivityEnabled = false
    public var restAlertsEnabled = false
    public var guidedWorkout: GuidedWorkoutState?
    public init() {}

    enum CodingKeys: String, CodingKey {
        case weightEntries, weightTargetKG, weightUnit, schemaVersion, tasks, habits, waterML, reflections, history, workoutExerciseProgress, muscleLogs, points, lastRefreshDay, calendarTimeZoneIdentifier, privacyMigrationNotice, guidedWorkout, fitnessVisible, liveActivityEnabled, restAlertsEnabled
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        weightEntries = try c.decodeIfPresent([WeightEntry].self, forKey: .weightEntries) ?? []
        weightTargetKG = try c.decodeIfPresent(Double.self, forKey: .weightTargetKG)
        weightUnit = try c.decodeIfPresent(WeightUnit.self, forKey: .weightUnit) ?? .kg
        schemaVersion = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1
        tasks = try c.decodeIfPresent([TrackerTask].self, forKey: .tasks) ?? []
        habits = try c.decodeIfPresent([BuildHabit].self, forKey: .habits) ?? []
        waterML = try c.decodeIfPresent([String: Int].self, forKey: .waterML) ?? [:]
        reflections = try c.decodeIfPresent([String: String].self, forKey: .reflections) ?? [:]
        history = try c.decodeIfPresent([Activity].self, forKey: .history) ?? []
        workoutExerciseProgress = try c.decodeIfPresent([String: WorkoutExerciseProgress].self, forKey: .workoutExerciseProgress) ?? [:]
        muscleLogs = try c.decodeIfPresent([String: [Date]].self, forKey: .muscleLogs) ?? [:]
        points = try c.decodeIfPresent(Int.self, forKey: .points) ?? 0
        lastRefreshDay = try c.decodeIfPresent(String.self, forKey: .lastRefreshDay)
        calendarTimeZoneIdentifier = try c.decodeIfPresent(String.self, forKey: .calendarTimeZoneIdentifier)
        privacyMigrationNotice = try c.decodeIfPresent(Bool.self, forKey: .privacyMigrationNotice) ?? false
        fitnessVisible = try c.decodeIfPresent(Bool.self, forKey: .fitnessVisible) ?? true
        liveActivityEnabled = try c.decodeIfPresent(Bool.self, forKey: .liveActivityEnabled) ?? false
        restAlertsEnabled = try c.decodeIfPresent(Bool.self, forKey: .restAlertsEnabled) ?? false
        guidedWorkout = try c.decodeIfPresent(GuidedWorkoutState.self, forKey: .guidedWorkout)
    }
}
public enum TrackerError: LocalizedError {
    case invalidData, newerVersion, emptyTitle, missingItem, invalidParent, clockMovedBack, noteTooLong, numberTooLarge, storeChanged, backupTooLarge
    public var errorDescription: String? {
        switch self {
        case .backupTooLarge: return "This backup exceeds the 64 MB limit. Your saved data has not been changed."
        case .storeChanged: return "The saved data changed outside this session. Reopen the tracker before making changes. Your file has been preserved."
        case .invalidData: return "The saved tracker could not be validated. Its file has been preserved."
        case .newerVersion: return "This tracker was saved by a newer app. Update before opening it."
        case .emptyTitle: return "Enter a title."
        case .missingItem: return "This item no longer exists."
        case .invalidParent: return "The parent task no longer exists."
        case .clockMovedBack: return "The device date is before your last saved tracker day. Check the date before continuing."
        case .noteTooLong: return "Keep reflections to 2,000 characters."
        case .numberTooLarge: return "This point balance is too large for this version. Your saved file has been preserved."
        }
    }
}

/// Independent iPhone store. All mutations, rewards and receipts commit together.
@MainActor public final class GoofyStore {
    public private(set) var state: TrackerState
    public let fileURL: URL
    private var calendar: Calendar
    private let storage: TrackerStorage
    public private(set) var lastPersistenceMetrics = PersistenceMetrics(bytesWritten: 0, elapsedMilliseconds: 0)
    public var cleanupWarning: String? { storage.cleanupWarning }
    public var hasRecoveryCopies: Bool { storage.hasRecoveryCopies }
    public var trackerTimeZone: String { calendar.timeZone.identifier }

    public init(fileURL: URL, now: Date = Date(), calendar: Calendar = .autoupdatingCurrent) throws {
        self.fileURL = fileURL
        let storage = TrackerStorage(url: fileURL); self.storage = storage
        let loaded = try storage.load()
        var normalized = Calendar(identifier: .gregorian)
        normalized.timeZone = loaded?.0.calendarTimeZoneIdentifier.flatMap(TimeZone.init(identifier:)) ?? calendar.timeZone
        self.calendar = normalized
        var initial = loaded?.0 ?? TrackerState()
        guard [1, 2].contains(initial.schemaVersion) else { throw TrackerError.newerVersion }
        initial = Self.migrated(initial, timeZone: normalized.timeZone.identifier)
        try Self.validate(initial)
        state = initial
        storage.cleanupOrphans()
        if loaded?.1 == true { lastPersistenceMetrics = try storage.save(initial) }
        // Read access remains available during a clock rollback. Mutations remain guarded.
        if !isClockBehind(now: now) { try refresh(now: now) }
    }
    public func isClockBehind(now: Date = Date()) -> Bool {
        state.lastRefreshDay.map { dayKey(now) < $0 } ?? false
    }
    public func date(forDayKey key: String) -> Date? {
        guard validWorkoutDay(key) else { return nil }
        let parts = key.split(separator: "-").compactMap { Int($0) }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12))
    }

    nonisolated public static func dayKey(_ date: Date, calendar: Calendar = .current) -> String {
        var gregorian = Calendar(identifier: .gregorian); gregorian.timeZone = calendar.timeZone
        let c = gregorian.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }
    public func dayKey(_ date: Date = Date()) -> String { Self.dayKey(date, calendar: calendar) }
    public func children(of id: UUID?) -> [TrackerTask] { state.tasks.filter { $0.parentID == id } }
    public func progress(for task: TrackerTask) -> Int {
        let steps = children(of: task.id)
        guard !steps.isEmpty else { return task.completed ? 100 : 0 }
        let count = steps.filter(\.completed).count
        return count == steps.count ? 100 : min(99, Int((100 * Double(count) / Double(steps.count)).rounded(.toNearestOrEven)))
    }
    public func habitStreak(_ habit: BuildHabit, now: Date = Date()) -> Int {
        var date = habit.checkIns.contains(dayKey(now)) ? now : calendar.date(byAdding: .day, value: -1, to: now)!
        var result = 0
        while habit.checkIns.contains(dayKey(date)) {
            result += 1
            guard let previous = calendar.date(byAdding: .day, value: -1, to: date) else { break }
            date = previous
        }
        return result
    }
    public func water(now: Date = Date()) -> Int { state.waterML[dayKey(now)] ?? 0 }

    nonisolated public static func yearProgress(now: Date, calendar: Calendar = .current) -> Double {
        var gregorian = Calendar(identifier: .gregorian); gregorian.timeZone = calendar.timeZone
        let calendar = gregorian
        let year = calendar.component(.year, from: now)
        guard let startOfYear = calendar.date(from: DateComponents(year: year, month: 1, day: 1)),
              let startOfNextYear = calendar.date(from: DateComponents(year: year + 1, month: 1, day: 1)) else { return 0 }
        let total = startOfNextYear.timeIntervalSince(startOfYear)
        guard total > 0 else { return 0 }
        let raw = now.timeIntervalSince(startOfYear) / total * 100.0
        return min(100.0, max(0.0, raw))
    }

    nonisolated public static func dayProgress(now: Date, calendar: Calendar = .current) -> Double {
        let startOfDay = calendar.startOfDay(for: now)
        guard let startOfNextDay = calendar.date(byAdding: .day, value: 1, to: startOfDay) else { return 0 }
        let total = startOfNextDay.timeIntervalSince(startOfDay)
        guard total > 0 else { return 0 }
        let raw = now.timeIntervalSince(startOfDay) / total
        return min(1.0, max(0.0, raw))
    }

    nonisolated public static func personalProgress(points: Int, target: Int = 1_000) -> Double {
        min(100.0, max(0.0, Double(points) * 100.0 / Double(max(1, target))))
    }

    nonisolated public static func formatWaterLiters(_ ml: Int) -> String {
        let liters = Double(ml) / 1000.0
        let roundedHundredths = (liters * 100.0).rounded() / 100.0
        let formatted = String(format: "%.2f", roundedHundredths)
        var trimmed = formatted
        while trimmed.contains(".") && (trimmed.hasSuffix("0") || trimmed.hasSuffix(".")) {
            trimmed.removeLast()
        }
        return "\(trimmed) L"
    }

    @discardableResult public func addTask(title: String, notes: String = "", parentID: UUID? = nil, repeatInterval: TaskRepeat = .never, priority: Bool = false, now: Date = Date()) throws -> UUID {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw TrackerError.emptyTitle }
        let id = UUID()
        try transact(now) { next in
            if let parentID, !next.tasks.contains(where: { $0.id == parentID }) { throw TrackerError.invalidParent }
            next.tasks.append(TrackerTask(id: id, title: trimmed, notes: notes, parentID: parentID, repeatInterval: repeatInterval, priority: priority, completed: false))
            record(&next, now, trimmed, "Task created", kind: "created", subjectID: id)
            try ancestors(&next, from: parentID, now: now)
        }
        return id
    }
    public func editTask(id: UUID, title: String, notes: String, repeatInterval: TaskRepeat, priority: Bool, now: Date = Date()) throws {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { throw TrackerError.emptyTitle }
        try transact(now) { next in
            guard let i = next.tasks.firstIndex(where: { $0.id == id }) else { throw TrackerError.missingItem }
            next.tasks[i].title = title; next.tasks[i].notes = notes
            next.tasks[i].repeatInterval = repeatInterval; next.tasks[i].priority = priority
            record(&next, now, title, "Task details updated", kind: "edited", subjectID: id)
        }
    }
    public func setCompleted(id: UUID, completed: Bool, now: Date = Date()) throws {
        try transact(now) { next in
            guard let root = next.tasks.first(where: { $0.id == id }) else { throw TrackerError.missingItem }
            let ids = [id] + descendants(next, of: id)
            for item in ids { try completion(&next, id: item, completed: completed, now: now) }
            try ancestors(&next, from: root.parentID, now: now)
        }
    }
    public func deleteTask(id: UUID, now: Date = Date()) throws {
        try transact(now) { next in
            guard let task = next.tasks.first(where: { $0.id == id }) else { throw TrackerError.missingItem }
            let ids = Set([id] + descendants(next, of: id))
            next.tasks.removeAll { ids.contains($0.id) }
            // Desktop deletion retains earned points. Only surviving ancestors recompute.
            next.history = next.history.map { item in
                guard item.subjectID.map(ids.contains) == true else { return item }
                return Activity(id: item.id, date: item.date, title: "Deleted task activity", detail: "Identifying details removed. Earned points retained.", points: item.points, kind: item.kind)
            }
            record(&next, now, "Task deleted", "Task and steps removed. Earned points retained.", kind: "deleted")
            try ancestors(&next, from: task.parentID, now: now)
        }
    }
    @discardableResult public func addHabit(title: String, now: Date = Date()) throws -> UUID {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { throw TrackerError.emptyTitle }
        let id = UUID()
        try transact(now) { next in
            next.habits.append(BuildHabit(id: id, title: title, checkIns: []))
            record(&next, now, title, "Build habit created", kind: "habit", subjectID: id)
        }
        return id
    }
    public func setHabitChecked(id: UUID, checked: Bool, now: Date = Date()) throws {
        try transact(now) { next in
            guard let i = next.habits.firstIndex(where: { $0.id == id }) else { throw TrackerError.missingItem }
            let key = dayKey(now)
            guard next.habits[i].checkIns.contains(key) != checked else { return }
            if checked { next.habits[i].checkIns.insert(key) } else { next.habits[i].checkIns.remove(key) }
            record(&next, now, next.habits[i].title, checked ? "Checked in today" : "Today's check-in undone", kind: "check-in", subjectID: id)
        }
    }
    public func deleteHabit(id: UUID, now: Date = Date()) throws {
        try transact(now) { next in
            guard let habit = next.habits.first(where: { $0.id == id }) else { throw TrackerError.missingItem }
            next.habits.removeAll { $0.id == id }
            next.history = next.history.map { item in
                guard item.subjectID == habit.id else { return item }
                return Activity(id: item.id, date: item.date, title: "Deleted habit activity", detail: "Identifying details removed.", points: item.points, kind: item.kind)
            }
            record(&next, now, "Build habit deleted", "Related activity removed.", kind: "deleted")
        }
    }
    /// Desktop /api/water/tap: 150ml, stops at Best, +1 per full 1,500ml bottle.
    public func logWater(now: Date = Date()) throws {
        try transact(now) { next in
            let key = dayKey(now), old = next.waterML[key] ?? 0
            guard old < 4_500 else { return }
            let total = old + 150
            next.waterML[key] = total
            let award = total / 1_500 - old / 1_500
            try addPoints(&next, award)
            record(&next, now, "150 ml water", "\(total) ml logged today", points: award, kind: "water")
        }
    }
    public func undoWater(now: Date = Date()) throws {
        try transact(now) { next in
            let key = dayKey(now), old = next.waterML[key] ?? 0
            guard old >= 150 else { return }
            let total = old - 150
            if total == 0 { next.waterML.removeValue(forKey: key) } else { next.waterML[key] = total }
            let refund = old / 1_500 - total / 1_500
            try addPoints(&next, -refund)
            record(&next, now, "Water corrected", "Removed 150 ml · \(total) ml recorded today", points: -refund, kind: "water-undo")
        }
    }
    public func saveReflection(_ text: String, now: Date = Date()) throws {
        guard text.count <= 2_000 else { throw TrackerError.noteTooLong }
        try transact(now) { next in
            let text = text.trimmingCharacters(in: .whitespacesAndNewlines), key = dayKey(now)
            next.history.removeAll { $0.kind == "reflection" && ($0.journalDay == key || dayKey($0.date) == key) }
            if text.isEmpty { next.reflections.removeValue(forKey: key) }
            else {
                next.reflections[key] = text
                record(&next, now, "Daily reflection", "Reflection saved. Text is kept only in the journal.", kind: "reflection", journalDay: key)
            }
        }
    }
    public func deleteReflection(day: String, now: Date = Date()) throws {
        guard validWorkoutDay(day) else { throw TrackerError.invalidData }
        try transact(now) { next in
            next.reflections.removeValue(forKey: day)
            next.history.removeAll { $0.kind == "reflection" && ($0.journalDay == day || dayKey($0.date) == day) }
        }
    }
    public func saveWeight(id: UUID? = nil, day: String, value: Double, unit: WeightUnit, now: Date = Date()) throws {
        guard validWorkoutDay(day), day <= dayKey(now), Self.validWeight(unit.kilograms(value)) else { throw TrackerError.invalidData }
        try transact(now) { next in
            if let id {
                guard let index = next.weightEntries.firstIndex(where: { $0.id == id }) else { throw TrackerError.missingItem }
                next.weightEntries[index] = WeightEntry(id: id, day: day, kilograms: unit.kilograms(value))
            } else { next.weightEntries.append(WeightEntry(day: day, kilograms: unit.kilograms(value))) }
            next.weightUnit = unit
        }
    }
    public func deleteWeight(id: UUID, now: Date = Date()) throws {
        try transact(now) { next in
            guard next.weightEntries.contains(where: { $0.id == id }) else { throw TrackerError.missingItem }
            next.weightEntries.removeAll { $0.id == id }
        }
    }
    public func setWeightTarget(_ value: Double?, unit: WeightUnit, now: Date = Date()) throws {
        let kg = value.map(unit.kilograms)
        guard kg.map(Self.validWeight) ?? true else { throw TrackerError.invalidData }
        try transact(now) { $0.weightTargetKG = kg; $0.weightUnit = unit }
    }
    private static func validWeight(_ kg: Double) -> Bool { kg.isFinite && (1...1_000).contains(kg) }

    public func setFitnessVisible(_ visible: Bool, now: Date = Date()) throws { try transact(now) { $0.fitnessVisible = visible } }
    public func setRestAlertsEnabled(_ enabled: Bool, now: Date = Date()) throws { try transact(now) { $0.restAlertsEnabled = enabled } }
    public func setLiveActivityEnabled(_ enabled: Bool, now: Date = Date()) throws {
        try transact(now) { next in
            next.liveActivityEnabled = enabled
            if !enabled, var guided = next.guidedWorkout { guided.isPaused = true; guided.restDeadline = nil; next.guidedWorkout = guided }
        }
    }
    public func acknowledgePrivacyMigration(now: Date = Date()) throws { try transact(now) { $0.privacyMigrationNotice = false } }
    public func refresh(now: Date = Date()) throws { try transact(now) { _ in } }
    public func exportData() throws -> Data {
        let data = try Self.encode(state)
        guard data.count <= 64 * 1_024 * 1_024 else { throw TrackerError.backupTooLarge }
        return data
    }
    public func eraseActivityHistory(now: Date = Date()) throws {
        try transact(now) { next in next.history = []; next.workoutExerciseProgress = [:]; next.guidedWorkout = nil }
    }
    public func eraseRecoveryCopies() { storage.eraseRemnants() }
    public func eraseAllData(now: Date = Date()) throws {
        var empty = TrackerState(); empty.calendarTimeZoneIdentifier = calendar.timeZone.identifier; empty.lastRefreshDay = dayKey(now)
        lastPersistenceMetrics = try storage.replace(empty, preserveOriginal: false, allowExternalChange: true); state = empty; storage.eraseRemnants()
    }
    public func restoreData(_ data: Data, now: Date = Date()) throws {
        var restored = try Self.validatedBackup(data, timeZone: calendar.timeZone.identifier)
        let previousCalendar = calendar
        var restoredCalendar = Calendar(identifier: .gregorian)
        restoredCalendar.timeZone = TimeZone(identifier: restored.calendarTimeZoneIdentifier!)!
        calendar = restoredCalendar
        do {
            if restored.lastRefreshDay.map({ $0 <= dayKey(now) }) ?? true { try refreshState(&restored, now: now) }
            lastPersistenceMetrics = try storage.replace(restored, preserveOriginal: true); state = restored
        } catch { calendar = previousCalendar; throw error }
    }
    public static func recoverData(_ data: Data, at url: URL, now: Date = Date()) throws {
        let restored = try validatedBackup(data, timeZone: TimeZone.current.identifier)
        let storage = TrackerStorage(url: url)
        _ = try storage.replace(restored, preserveOriginal: true, allowExternalChange: true)
    }
    public static func eraseUnreadableData(at url: URL, now: Date = Date()) throws {
        var state = TrackerState(); state.calendarTimeZoneIdentifier = TimeZone.current.identifier; state.lastRefreshDay = dayKey(now)
        let storage = TrackerStorage(url: url); _ = try storage.replace(state, preserveOriginal: false, allowExternalChange: true); storage.eraseRemnants()
    }
    private static func validatedBackup(_ data: Data, timeZone: String) throws -> TrackerState {
        try BackupValidation.checkState(data)
        let decoded = try JSONDecoder().decode(TrackerState.self, from: data)
        let value = migrated(decoded, timeZone: timeZone)
        try validate(value); return value
    }

    public func logMuscleTrained(_ muscle: MuscleGroup, now: Date = Date()) throws {
        try transact(now) { next in
            let today = dayKey(now)
            var logs = next.muscleLogs[muscle.rawValue] ?? []
            if logs.contains(where: { dayKey($0) == today }) { return }
            logs.append(now)
            logs.sort()
            next.muscleLogs[muscle.rawValue] = logs
            record(&next, now, muscle.label, "Trained today", kind: "muscle")
        }
    }

    public func undoMuscleTrainedToday(_ muscle: MuscleGroup, now: Date = Date()) throws {
        try transact(now) { next in
            let today = dayKey(now)
            guard var logs = next.muscleLogs[muscle.rawValue] else { return }
            let originalCount = logs.count
            logs.removeAll { dayKey($0) == today }
            guard logs.count != originalCount else { return }
            if logs.isEmpty {
                next.muscleLogs.removeValue(forKey: muscle.rawValue)
            } else {
                next.muscleLogs[muscle.rawValue] = logs
            }
            record(&next, now, muscle.label, "Today's muscle log undone", kind: "muscle")
        }
    }

    public func muscleRecovery(for muscle: MuscleGroup, now: Date = Date()) -> MuscleRecovery {
        let targetHours = muscle.baseRecoveryHours
        let logs = state.muscleLogs[muscle.rawValue] ?? []
        let today = dayKey(now)
        let trainedToday = logs.contains { dayKey($0) == today }
        guard let latest = logs.filter({ $0 <= now }).max() else {
            return MuscleRecovery(
                muscle: muscle,
                state: .ready,
                stateLabel: "No training log",
                percent: 0,
                hoursSince: nil,
                hoursRemaining: 0,
                targetHours: targetHours,
                etaLabel: "No estimate yet",
                trainedToday: trainedToday
            )
        }
        let hoursSince = max(0.0, now.timeIntervalSince(latest) / 3600.0)
        let hoursRemaining = max(0, Int(ceil(Double(targetHours) - hoursSince)))
        let percent = min(100, max(0, Int((hoursSince / Double(targetHours) * 100.0).rounded())))

        let recoveryState: MuscleRecoveryState
        let stateLabel: String
        if hoursSince < Double(targetHours) * 0.5 {
            recoveryState = .fatigued
            stateLabel = "Early estimate"
        } else if hoursSince < Double(targetHours) {
            recoveryState = .recovering
            stateLabel = "Recovery estimate"
        } else {
            recoveryState = .ready
            stateLabel = "Baseline elapsed"
        }

        let etaLabel: String
        if recoveryState == .ready {
            etaLabel = "Estimated window elapsed"
        } else if hoursRemaining < 24 {
            etaLabel = "~\(hoursRemaining)h left"
        } else {
            let halfDays = (Double(hoursRemaining) / 12.0).rounded() / 2.0
            let daysText = halfDays.truncatingRemainder(dividingBy: 1) == 0
                ? String(Int(halfDays))
                : String(format: "%.1f", halfDays)
            etaLabel = "~\(daysText)d left"
        }

        return MuscleRecovery(
            muscle: muscle,
            state: recoveryState,
            stateLabel: stateLabel,
            percent: percent,
            hoursSince: Int(hoursSince.rounded()),
            hoursRemaining: hoursRemaining,
            targetHours: targetHours,
            etaLabel: etaLabel,
            trainedToday: trainedToday
        )
    }

    public func allMuscleRecoveries(now: Date = Date()) -> [MuscleGroup: MuscleRecovery] {
        var map: [MuscleGroup: MuscleRecovery] = [:]
        for muscle in MuscleGroup.allCases {
            map[muscle] = muscleRecovery(for: muscle, now: now)
        }
        return map
    }

    private func isWorkoutOccurrence(_ session: WorkoutSession, day: String, now: Date, state: TrackerState) -> Bool {
        guard let scheduled = date(forDayKey: day), day <= dayKey(now) else { return false }
        let known = session == GoofyTrainingPlan.session(on: scheduled, calendar: calendar)
            || state.history.contains { $0.workout?.status == .planned && $0.workout?.day == day && $0.workout?.session == session }
        let ongoing = state.guidedWorkout.map { $0.session == session && $0.scheduledDay == day } ?? false
        return ongoing || (known && (day == dayKey(now) || WorkoutTracking.hasProgress(state: state, session: session, day: day)))
    }
    public func saveGuidedWorkout(_ guided: GuidedWorkoutState?, now: Date = Date()) throws {
        if let guided {
            if let existing = state.guidedWorkout { guard existing.session == guided.session, existing.scheduledDay == guided.scheduledDay else { throw TrackerError.invalidData } }
            guard guided.isValid, (guided.restDeadline == nil || state.liveActivityEnabled), isWorkoutOccurrence(guided.session, day: guided.scheduledDay, now: now, state: state),
                  !GoofyTrainingPlan.completed(guided.session, day: guided.scheduledDay, state: state) else { throw TrackerError.invalidData }
        }
        try transact(now) { $0.guidedWorkout = guided }
    }
    public func discardWorkoutProgress(session: WorkoutSession, day: String, now: Date = Date()) throws {
        guard !GoofyTrainingPlan.completed(session, day: day, state: state) else { throw TrackerError.invalidData }
        try transact(now) { next in
            next.workoutExerciseProgress = next.workoutExerciseProgress.filter { $0.value.sessionID != session.id || $0.value.day != day }
            if next.guidedWorkout?.session == session && next.guidedWorkout?.scheduledDay == day { next.guidedWorkout = nil }
        }
    }
    public func replaceWorkoutExerciseCounts(session: WorkoutSession, day: String, counts: [String: Int], now: Date = Date()) throws {
        guard isWorkoutOccurrence(session, day: day, now: now, state: state), !GoofyTrainingPlan.completed(session, day: day, state: state) else { throw TrackerError.invalidData }
        try transact(now) { try WorkoutTracking.setCounts(&$0, session: session, day: day, counts: counts) }
    }
    public func updateWorkoutPlan(originalSessionID: String, originalDay: String, replacement: WorkoutReceipt?, now: Date = Date()) throws {
        guard !WorkoutTracking.hasProgress(state: state, session: WorkoutSession(id: originalSessionID, title: "", summary: ""), day: originalDay),
              state.guidedWorkout.map({ $0.session.id == originalSessionID && $0.scheduledDay == originalDay }) != true,
              !state.history.contains(where: { $0.workout?.session.id == originalSessionID && $0.workout?.day == originalDay && $0.workout?.status == .completed }),
              state.history.contains(where: { $0.workout?.session.id == originalSessionID && $0.workout?.day == originalDay && $0.workout?.status == .planned }) else { throw TrackerError.invalidData }
        if let replacement {
            guard replacement.isValid, replacement.status == .planned, replacement.day >= dayKey(now),
                  !GoofyTrainingPlan.completed(replacement.session, day: replacement.day, state: state) else { throw TrackerError.invalidData }
        }
        try transact(now) { next in
            next.history.removeAll { $0.workout?.session.id == originalSessionID && $0.workout?.day == originalDay && $0.workout?.status == .planned }
            if let replacement {
                guard !next.history.contains(where: { $0.workout?.day == replacement.day && $0.workout?.status == .planned && ($0.workout?.session.id == replacement.session.id || ($0.workout?.session.title == replacement.session.title && $0.workout?.session.exercises == replacement.session.exercises)) }) else { throw TrackerError.invalidData }
                var activity = Activity(id: UUID(), date: now, title: replacement.session.title, detail: "Planned for \(replacement.day)", points: 0, kind: "workout-plan")
                activity.workout = replacement; next.history.insert(activity, at: 0)
            }
        }
    }

    public func updateWorkoutExercise(session: WorkoutSession, day: String, exerciseID: String, action: WorkoutExerciseAction, now: Date = Date()) throws {
        guard isWorkoutOccurrence(session, day: day, now: now, state: state),
              !GoofyTrainingPlan.completed(session, day: day, state: state) else { throw TrackerError.invalidData }
        try transact(now) { next in
            try WorkoutTracking.apply(&next, session: session, day: day, exerciseID: exerciseID, action: action)
            if var guided = next.guidedWorkout, guided.session == session, guided.scheduledDay == day {
                guided.phase = .review; guided.isPaused = true; guided.restDeadline = nil
                guided.proposedSets = Dictionary(uniqueKeysWithValues: session.exercises.map { exercise in
                    (exercise.id, WorkoutTracking.progress(state: next, session: session, day: day, exercise: exercise).status.completedSets)
                })
                next.guidedWorkout = guided
            }
        }
    }

    public func undoWorkoutExercise(session: WorkoutSession, day: String, now: Date = Date()) throws {
        guard let id = WorkoutTracking.undoableExercise(state: state, session: session, day: day) else { return }
        try updateWorkoutExercise(session: session, day: day, exerciseID: id, action: .undo, now: now)
    }

    /// Explicitly reviewed local workout receipt. It never changes task points or desktop data.
    public func recordWorkout(_ receipt: WorkoutReceipt, completeRemainingExercises: Bool = false, now: Date = Date()) throws {
        guard receipt.isValid else { throw TrackerError.invalidData }
        let today = dayKey(now)
        if receipt.status == .completed && receipt.day != today {
            guard receipt.day < today, let date = date(forDayKey: receipt.day), receipt.session == GoofyTrainingPlan.session(on: date, calendar: calendar)
                || state.history.contains(where: { $0.workout?.status == .planned && $0.workout?.session == receipt.session && $0.workout?.day == receipt.day }) else { throw TrackerError.invalidData }
        }
        if receipt.status == .planned && receipt.day < today { throw TrackerError.invalidData }
        try transact(now) { next in
            if next.history.contains(where: { $0.workout?.session.id == receipt.session.id && $0.workout?.day == receipt.day && $0.workout?.status == receipt.status }) { return }
            if completeRemainingExercises {
                guard receipt.status == .completed, receipt.trackedExercises != nil, isWorkoutOccurrence(receipt.session, day: receipt.day, now: now, state: next) else { throw TrackerError.invalidData }
                for exercise in receipt.session.exercises {
                    try WorkoutTracking.apply(&next, session: receipt.session, day: receipt.day, exerciseID: exercise.id, action: .complete)
                }
            }
            if let tracked = receipt.trackedExercises {
                guard tracked == WorkoutTracking.summaries(state: next, session: receipt.session, day: receipt.day) else { throw TrackerError.invalidData }
            }
            if receipt.status == .completed && next.guidedWorkout?.session == receipt.session && next.guidedWorkout?.scheduledDay == receipt.day { next.guidedWorkout = nil }
            let action = receipt.status == .planned ? "Planned" : "Logged"
            var detail = "\(action) for \(receipt.day)"
            if let minutes = receipt.minutes { detail += " · \(minutes) min" }
            if let effort = receipt.effort { detail += " · effort \(effort)/10" }
            if !receipt.notes.isEmpty { detail += "\n" + receipt.notes }
            if let tracked = receipt.trackedExercises {
                for row in tracked {
                    let name = receipt.session.exercises.first { $0.id == row.exerciseID }?.title ?? row.exerciseID
                    detail += "\n\(name): "
                    if let target = row.targetSets, let count = row.completedSets { detail += "\(count) of \(target) sets tracked" }
                    else { detail += row.isComplete ? "marked complete, no set count" : "not marked complete" }
                }
            }
            var activity = Activity(id: UUID(), date: now, title: receipt.session.title, detail: detail, points: 0, kind: receipt.status == .planned ? "workout-plan" : "workout")
            activity.workout = receipt
            next.history.insert(activity, at: 0)
            if receipt.status == .completed && receipt.marksMusclesTrained {
                for muscle in Set(receipt.session.muscles) {
                    var logs = next.muscleLogs[muscle.rawValue] ?? []
                    if !logs.contains(where: { dayKey($0) == receipt.day }) { logs.append(receipt.day == today ? now : date(forDayKey: receipt.day)!); logs.sort() }
                    next.muscleLogs[muscle.rawValue] = logs
                }
            }
        }
    }

    private func transact(_ now: Date, _ change: (inout TrackerState) throws -> Void) throws {
        var next = state
        try refreshState(&next, now: now)
        try change(&next)
        guard next != state else { return }
        try Self.validate(next)
        lastPersistenceMetrics = try storage.save(next)
        state = next
    }
    private static func encode(_ state: TrackerState) throws -> Data {
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(state)
    }
    private func refreshState(_ next: inout TrackerState, now: Date) throws {
        let today = dayKey(now)
        if let last = next.lastRefreshDay, today < last { throw TrackerError.clockMovedBack }
        guard next.lastRefreshDay != today else { return }
        var iso = Calendar(identifier: .iso8601); iso.timeZone = calendar.timeZone
        for task in next.tasks where task.completed && task.repeatInterval != .never {
            guard let completedAt = task.completedAt, dayKey(completedAt) < today,
                  next.tasks.first(where: { $0.id == task.id })?.completed == true else { continue }
            let differentWeek = iso.component(.weekOfYear, from: completedAt) != iso.component(.weekOfYear, from: now) || iso.component(.yearForWeekOfYear, from: completedAt) != iso.component(.yearForWeekOfYear, from: now)
            guard task.repeatInterval == .daily || differentWeek else { continue }
            let ids = Set([task.id] + descendants(next, of: task.id))
            for i in next.tasks.indices where ids.contains(next.tasks[i].id) {
                next.tasks[i].completed = false; next.tasks[i].completedAt = nil; next.tasks[i].completionPoints = nil
            }
            try ancestors(&next, from: task.parentID, now: now, score: false)
            record(&next, now, task.title, "Repeat reset. Earned points retained.", kind: "repeat", subjectID: task.id)
        }
        next.lastRefreshDay = today
    }
    private func completion(_ next: inout TrackerState, id: UUID, completed: Bool, now: Date, score: Bool = true) throws {
        guard let i = next.tasks.firstIndex(where: { $0.id == id }) else { throw TrackerError.missingItem }
        guard next.tasks[i].completed != completed else { return }
        let task = next.tasks[i]
        let award = completed ? (task.parentID != nil || next.tasks.contains(where: { $0.parentID == id }) ? 1 : 2) : (task.completionPoints ?? 0)
        let oldBalance = next.points
        if score { try addPoints(&next, completed ? award : -award) }
        next.tasks[i].completed = completed
        next.tasks[i].completedAt = completed ? now : nil
        next.tasks[i].completionPoints = completed ? award : nil
        if score { record(&next, now, task.title, completed ? "Completed" : "Reopened", points: next.points - oldBalance, kind: completed ? "completed" : "reopened", subjectID: task.id) }
    }
    private func ancestors(_ next: inout TrackerState, from parent: UUID?, now: Date, score: Bool = true) throws {
        var parent = parent
        while let id = parent {
            guard let task = next.tasks.first(where: { $0.id == id }) else { throw TrackerError.invalidParent }
            let steps = next.tasks.filter { $0.parentID == id }
            guard !steps.isEmpty else { return }
            try completion(&next, id: id, completed: steps.allSatisfy(\.completed), now: now, score: score)
            parent = task.parentID
        }
    }
    private func descendants(_ next: TrackerState, of id: UUID) -> [UUID] {
        let children = next.tasks.filter { $0.parentID == id }.map(\.id)
        return children + children.flatMap { descendants(next, of: $0) }
    }
    private func addPoints(_ next: inout TrackerState, _ delta: Int) throws {
        let (sum, overflow) = next.points.addingReportingOverflow(delta)
        guard !overflow else { throw TrackerError.numberTooLarge }
        next.points = max(0, sum)
    }
    private func record(_ next: inout TrackerState, _ now: Date, _ title: String, _ detail: String, points: Int = 0, kind: String, subjectID: UUID? = nil, journalDay: String? = nil) {
        var activity = Activity(id: UUID(), date: now, title: title, detail: detail, points: points, kind: kind)
        activity.subjectID = subjectID; activity.journalDay = journalDay; next.history.insert(activity, at: 0)
    }
    private static func migrated(_ original: TrackerState, timeZone: String) -> TrackerState {
        var value = original
        value.calendarTimeZoneIdentifier = value.calendarTimeZoneIdentifier ?? timeZone
        if value.schemaVersion == 1 {
            let taskKinds: Set<String> = ["created", "edited", "completed", "reopened", "repeat"]
            let habitKinds: Set<String> = ["habit", "check-in"]
            value.history = value.history.filter { $0.kind != "reflection" }.map { old in
                if old.subjectID != nil { return old }
                let ids = taskKinds.contains(old.kind) ? value.tasks.filter { $0.title == old.title }.map(\.id) : habitKinds.contains(old.kind) ? value.habits.filter { $0.title == old.title }.map(\.id) : []
                if ids.count == 1 { var linked = old; linked.subjectID = ids[0]; return linked }
                if taskKinds.contains(old.kind) || habitKinds.contains(old.kind) || old.kind == "deleted" {
                    return Activity(id: old.id, date: old.date, title: "Earlier tracker activity", detail: "Legacy identifying text removed for privacy.", points: old.points, kind: old.kind)
                }
                return old
            }
            value.schemaVersion = 2; value.privacyMigrationNotice = true
        }
        return value
    }
    private static func validate(_ value: TrackerState) throws {
        func finite(_ date: Date) -> Bool { date.timeIntervalSince1970.isFinite && (-2_208_988_800...253_402_300_799).contains(date.timeIntervalSince1970) }
        guard value.weightEntries.count <= 20_000,
              Set(value.weightEntries.map(\.id)).count == value.weightEntries.count,
              value.weightEntries.allSatisfy({ validWorkoutDay($0.day) && $0.day <= (value.lastRefreshDay ?? "9999-12-31") && validWeight($0.kilograms) }),
              value.weightTargetKG.map(validWeight) ?? true else { throw TrackerError.invalidData }
        guard value.schemaVersion == 2, value.points >= 0,
              value.tasks.count <= 20_000, value.history.count <= 100_000, value.habits.count <= 5_000,
              value.calendarTimeZoneIdentifier.flatMap(TimeZone.init(identifier:)) != nil,
              value.lastRefreshDay.map(validWorkoutDay) ?? true,
              value.waterML.keys.allSatisfy(validWorkoutDay), value.reflections.keys.allSatisfy(validWorkoutDay),
              value.habits.allSatisfy({ $0.checkIns.allSatisfy(validWorkoutDay) }),
              value.history.allSatisfy({ finite($0.date) && $0.title.count <= 1_000 && $0.detail.count <= 20_000 && ($0.journalDay.map(validWorkoutDay) ?? true) }),
              value.tasks.allSatisfy({ ($0.completedAt.map(finite) ?? true) && $0.title.count <= 1_000 && $0.notes.count <= 20_000 }),
              value.muscleLogs.values.allSatisfy({ $0.count <= 20_000 && $0.allSatisfy(finite) }),
              value.guidedWorkout?.isValid ?? true,
              value.guidedWorkout?.restDeadline == nil || value.liveActivityEnabled, Set(value.tasks.map(\.id)).count == value.tasks.count,
              Set(value.habits.map(\.id)).count == value.habits.count,
              Set(value.history.map(\.id)).count == value.history.count,
              value.waterML.values.allSatisfy({ $0 >= 0 && $0 <= 4_500 && $0 % 150 == 0 }),
              value.reflections.values.allSatisfy({ $0.count <= 2_000 }) else { throw TrackerError.invalidData }
        guard value.history.allSatisfy({ item in item.workout.map { $0.isValid && Set($0.session.exercises.map(\.id)).count == $0.session.exercises.count } ?? true }) else { throw TrackerError.invalidData }
        var undoOrders: Set<String> = []
        for (key, entry) in value.workoutExerciseProgress {
            guard entry.isValid, key == WorkoutTracking.key(day: entry.day, sessionID: entry.sessionID, exerciseID: entry.exerciseID) else { throw TrackerError.invalidData }
            for undo in entry.undo {
                guard undoOrders.insert(WorkoutTracking.key(day: entry.day, sessionID: entry.sessionID, exerciseID: "\(undo.order)")).inserted else { throw TrackerError.invalidData }
            }
        }
        let tasks = Dictionary(uniqueKeysWithValues: value.tasks.map { ($0.id, $0) })
        for task in value.tasks {
            guard !task.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  task.completed == (task.completedAt != nil), task.completed == (task.completionPoints != nil),
                  task.completionPoints == nil || (1...2).contains(task.completionPoints!) else { throw TrackerError.invalidData }
            var ancestors: Set<UUID> = [task.id], parent = task.parentID
            while let id = parent {
                guard ancestors.count <= 64, ancestors.insert(id).inserted, let found = tasks[id] else { throw TrackerError.invalidData }
                parent = found.parentID
            }
        }
        guard value.habits.allSatisfy({ !$0.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }),
              value.muscleLogs.keys.allSatisfy({ MuscleGroup(rawValue: $0) != nil }) else { throw TrackerError.invalidData }
    }
}

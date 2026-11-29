import Foundation

public struct HabitCheckIn: Codable, Equatable {
    public let day: Date
    public let completedAt: Date
    public let streak: Int
    public let earnedXP: Int
}

public struct OfflineHabit: Codable, Identifiable, Equatable {
    public let id: UUID
    public let title: String
    public let difficulty: Int
    public let createdAt: Date
    public fileprivate(set) var checkIns: [HabitCheckIn]
    public var baseXP: Int { TaskXP.reward(difficulty: difficulty) }
    public var earnedXP: Int { checkIns.reduce(0) { $0 + $1.earnedXP } }
    public var streak: Int { checkIns.last?.streak ?? 0 }

    public func checkedIn(on date: Date) -> Bool {
        checkIns.last?.day == HabitRules.day(containing: date)
    }

    public func nextStreak(on date: Date) -> Int {
        guard let previous = checkIns.last else { return 1 }
        let day = HabitRules.day(containing: date)
        if previous.day == day { return previous.streak }
        return HabitRules.isNextDay(day, after: previous.day) ? previous.streak + 1 : 1
    }
}

public enum HabitRules {
    private static var calendar: Calendar {
        var value = Calendar(identifier: .gregorian)
        value.timeZone = TimeZone(secondsFromGMT: 0)!
        return value
    }

    /// Matches the mobile app's ISO/UTC check-in date rather than device midnight.
    public static func day(containing date: Date) -> Date { calendar.startOfDay(for: date) }

    static func isNextDay(_ day: Date, after previous: Date) -> Bool {
        calendar.date(byAdding: .day, value: 1, to: previous) == day
    }

    /// Existing mobile rule: linear 35% bonus per consecutive day, with no cap.
    public static func reward(difficulty: Int, streak: Int) -> Int {
        Int(floor(Double(TaskXP.reward(difficulty: difficulty)) *
                  (1 + Double(max(1, streak) - 1) * 0.35)))
    }
}

public enum OfflineHabitError: LocalizedError {
    case emptyTitle, missingHabit, unsupportedVersion, invalidData, clockMovedBack

    public var errorDescription: String? {
        switch self {
        case .emptyTitle: return "Enter a habit title."
        case .missingHabit: return "This habit could not be found."
        case .unsupportedVersion: return "This habit file needs a newer app version. Your file has not been changed."
        case .invalidData: return "The habit file could not be validated. Your file has not been changed."
        case .clockMovedBack: return "This habit already has a check-in on a later UTC date. Check your device date and try again."
        }
    }
}

/// Separate preview data, with check-in, streak and XP committed atomically.
@MainActor
public final class OfflineHabitStore {
    private struct Snapshot: Codable {
        var schemaVersion = 1
        var habits: [OfflineHabit] = []
    }

    public private(set) var habits: [OfflineHabit]
    public var earnedXP: Int { habits.reduce(0) { $0 + $1.earnedXP } }
    private let fileURL: URL

    public init(fileURL: URL) throws {
        self.fileURL = fileURL
        if FileManager.default.fileExists(atPath: fileURL.path) {
            let snapshot = try JSONDecoder().decode(Snapshot.self, from: Data(contentsOf: fileURL))
            guard snapshot.schemaVersion == 1 else { throw OfflineHabitError.unsupportedVersion }
            guard Set(snapshot.habits.map(\.id)).count == snapshot.habits.count,
                  snapshot.habits.allSatisfy(Self.isValid) else { throw OfflineHabitError.invalidData }
            habits = snapshot.habits
        } else { habits = [] }
    }

    @discardableResult
    public func create(title: String, difficulty: Int, now: Date = Date()) throws -> OfflineHabit {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { throw OfflineHabitError.emptyTitle }
        guard now.timeIntervalSinceReferenceDate.isFinite else { throw OfflineHabitError.invalidData }
        let habit = OfflineHabit(id: UUID(), title: title, difficulty: min(10, max(1, difficulty)),
                                 createdAt: now, checkIns: [])
        try persist(habits + [habit])
        return habit
    }

    /// Returns false for a repeated check-in today, including after restart.
    @discardableResult
    public func checkIn(id: UUID, now: Date = Date()) throws -> Bool {
        guard let index = habits.firstIndex(where: { $0.id == id }) else {
            throw OfflineHabitError.missingHabit
        }
        guard now.timeIntervalSinceReferenceDate.isFinite else { throw OfflineHabitError.invalidData }
        let habit = habits[index]
        let day = HabitRules.day(containing: now)
        if let last = habit.checkIns.last {
            if last.day == day { return false }
            guard day > last.day else { throw OfflineHabitError.clockMovedBack }
        }
        let streak = habit.nextStreak(on: now)
        let checkIn = HabitCheckIn(day: day, completedAt: now, streak: streak,
                                  earnedXP: HabitRules.reward(difficulty: habit.difficulty, streak: streak))
        var updated = habits
        updated[index].checkIns.append(checkIn)
        try persist(updated)
        return true
    }

    private static func isValid(_ habit: OfflineHabit) -> Bool {
        guard !habit.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              (1...10).contains(habit.difficulty), habit.createdAt.timeIntervalSinceReferenceDate.isFinite else { return false }
        var previous: HabitCheckIn?
        for checkIn in habit.checkIns {
            guard checkIn.completedAt.timeIntervalSinceReferenceDate.isFinite,
                  checkIn.day == HabitRules.day(containing: checkIn.completedAt) else { return false }
            let expectedStreak: Int
            if let last = previous {
                guard checkIn.day > last.day else { return false }
                expectedStreak = HabitRules.isNextDay(checkIn.day, after: last.day) ? last.streak + 1 : 1
            } else { expectedStreak = 1 }
            guard checkIn.streak == expectedStreak,
                  checkIn.earnedXP == HabitRules.reward(difficulty: habit.difficulty, streak: expectedStreak) else { return false }
            previous = checkIn
        }
        return true
    }

    private func persist(_ updated: [OfflineHabit]) throws {
        let data = try JSONEncoder().encode(Snapshot(habits: updated))
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: fileURL, options: .atomic)
        habits = updated
    }
}

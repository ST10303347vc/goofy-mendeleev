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
}
public struct TrackerState: Codable, Equatable, Sendable {
    public var schemaVersion = 1
    public var tasks: [TrackerTask] = []
    public var habits: [BuildHabit] = []
    public var waterML: [String: Int] = [:]
    public var reflections: [String: String] = [:]
    public var history: [Activity] = []
    public var points = 0
    public var lastRefreshDay: String?
    public init() {}
}
public enum TrackerError: LocalizedError {
    case invalidData, newerVersion, emptyTitle, missingItem, invalidParent, clockMovedBack, noteTooLong, numberTooLarge
    public var errorDescription: String? {
        switch self {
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
    private let calendar: Calendar

    public init(fileURL: URL, now: Date = Date(), calendar: Calendar = .autoupdatingCurrent) throws {
        self.fileURL = fileURL
        self.calendar = calendar
        if FileManager.default.fileExists(atPath: fileURL.path) {
            let decoded = try JSONDecoder().decode(TrackerState.self, from: Data(contentsOf: fileURL))
            guard decoded.schemaVersion == 1 else { throw TrackerError.newerVersion }
            try Self.validate(decoded)
            state = decoded
        } else { state = TrackerState() }
        try refresh(now: now)
    }

    public static func dayKey(_ date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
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

    @discardableResult public func addTask(title: String, notes: String = "", parentID: UUID? = nil, repeatInterval: TaskRepeat = .never, priority: Bool = false, now: Date = Date()) throws -> UUID {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw TrackerError.emptyTitle }
        let id = UUID()
        try transact(now) { next in
            if let parentID, !next.tasks.contains(where: { $0.id == parentID }) { throw TrackerError.invalidParent }
            next.tasks.append(TrackerTask(id: id, title: trimmed, notes: notes, parentID: parentID, repeatInterval: repeatInterval, priority: priority, completed: false))
            record(&next, now, trimmed, "Task created", kind: "created")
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
            record(&next, now, title, "Task details updated", kind: "edited")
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
            record(&next, now, task.title, "Task and its steps deleted. Earned points retained.", kind: "deleted")
            try ancestors(&next, from: task.parentID, now: now)
        }
    }
    @discardableResult public func addHabit(title: String, now: Date = Date()) throws -> UUID {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { throw TrackerError.emptyTitle }
        let id = UUID()
        try transact(now) { next in
            next.habits.append(BuildHabit(id: id, title: title, checkIns: []))
            record(&next, now, title, "Build habit created", kind: "habit")
        }
        return id
    }
    public func setHabitChecked(id: UUID, checked: Bool, now: Date = Date()) throws {
        try transact(now) { next in
            guard let i = next.habits.firstIndex(where: { $0.id == id }) else { throw TrackerError.missingItem }
            let key = dayKey(now)
            guard next.habits[i].checkIns.contains(key) != checked else { return }
            if checked { next.habits[i].checkIns.insert(key) } else { next.habits[i].checkIns.remove(key) }
            record(&next, now, next.habits[i].title, checked ? "Checked in today" : "Today's check-in undone", kind: "check-in")
        }
    }
    public func deleteHabit(id: UUID, now: Date = Date()) throws {
        try transact(now) { next in
            guard let habit = next.habits.first(where: { $0.id == id }) else { throw TrackerError.missingItem }
            next.habits.removeAll { $0.id == id }
            record(&next, now, habit.title, "Build habit deleted. Activity receipts retained.", kind: "deleted")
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
    public func saveReflection(_ text: String, now: Date = Date()) throws {
        guard text.count <= 2_000 else { throw TrackerError.noteTooLong }
        try transact(now) { next in
            let text = text.trimmingCharacters(in: .whitespacesAndNewlines), key = dayKey(now)
            guard (next.reflections[key] ?? "") != text else { return }
            next.reflections[key] = text
            record(&next, now, "Daily reflection", text.isEmpty ? "Reflection cleared" : text, kind: "reflection")
        }
    }
    public func refresh(now: Date = Date()) throws { try transact(now) { _ in } }
    public func exportData() throws -> Data { try Self.encode(state) }

    private func transact(_ now: Date, _ change: (inout TrackerState) throws -> Void) throws {
        var next = state
        try refreshState(&next, now: now)
        try change(&next)
        guard next != state else { return }
        try Self.validate(next)
        let data = try Self.encode(next)
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: fileURL, options: .atomic)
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
            record(&next, now, task.title, "Repeat reset. Earned points retained.", kind: "repeat")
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
        if score { record(&next, now, task.title, completed ? "Completed" : "Reopened", points: next.points - oldBalance, kind: completed ? "completed" : "reopened") }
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
    private func record(_ next: inout TrackerState, _ now: Date, _ title: String, _ detail: String, points: Int = 0, kind: String) {
        next.history.insert(Activity(id: UUID(), date: now, title: title, detail: detail, points: points, kind: kind), at: 0)
    }
    private static func validate(_ value: TrackerState) throws {
        guard value.points >= 0, Set(value.tasks.map(\.id)).count == value.tasks.count,
              Set(value.habits.map(\.id)).count == value.habits.count,
              Set(value.history.map(\.id)).count == value.history.count,
              value.waterML.values.allSatisfy({ $0 >= 0 && $0 <= 4_500 && $0 % 150 == 0 }),
              value.reflections.values.allSatisfy({ $0.count <= 2_000 }) else { throw TrackerError.invalidData }
        let tasks = Dictionary(uniqueKeysWithValues: value.tasks.map { ($0.id, $0) })
        for task in value.tasks {
            guard !task.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  task.completed == (task.completedAt != nil), task.completed == (task.completionPoints != nil),
                  task.completionPoints == nil || (1...2).contains(task.completionPoints!) else { throw TrackerError.invalidData }
            var ancestors: Set<UUID> = [task.id], parent = task.parentID
            while let id = parent {
                guard ancestors.insert(id).inserted, let found = tasks[id] else { throw TrackerError.invalidData }
                parent = found.parentID
            }
        }
        guard value.habits.allSatisfy({ !$0.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else { throw TrackerError.invalidData }
    }
}

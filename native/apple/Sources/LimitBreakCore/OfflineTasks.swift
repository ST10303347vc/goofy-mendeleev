import Foundation

public struct OfflineTask: Codable, Identifiable, Equatable {
    public let id: UUID
    public fileprivate(set) var title: String
    public fileprivate(set) var difficulty: Int
    public fileprivate(set) var rewardXP: Int
    public let createdAt: Date
    public fileprivate(set) var completedAt: Date?
    public fileprivate(set) var earnedXP: Int
}

public enum OfflineTaskError: LocalizedError {
    case emptyTitle, missingTask, completedTask, unsupportedVersion, invalidData

    public var errorDescription: String? {
        switch self {
        case .emptyTitle: return "Enter a task title."
        case .missingTask: return "This task could not be found."
        case .completedTask: return "Reopen this task before editing or deleting it."
        case .unsupportedVersion: return "This task file needs a newer version of the app. Your file has not been changed."
        case .invalidData: return "The task file could not be validated. Your file has not been changed."
        }
    }
}

/// Single-writer local prototype store. Completion and its reward are one atomic
/// snapshot; memory changes only after the file replacement succeeds.
/// This schema is independent of the existing SQLite apps and is not an importer.
@MainActor
public final class OfflineTaskStore {
    private struct Snapshot: Codable {
        var schemaVersion = 1
        var tasks: [OfflineTask] = []
    }

    public private(set) var tasks: [OfflineTask]
    public var earnedXP: Int { tasks.reduce(0) { $0 + $1.earnedXP } }
    private let fileURL: URL

    public init(fileURL: URL) throws {
        self.fileURL = fileURL
        if FileManager.default.fileExists(atPath: fileURL.path) {
            let snapshot = try JSONDecoder().decode(Snapshot.self, from: Data(contentsOf: fileURL))
            guard snapshot.schemaVersion == 1 else { throw OfflineTaskError.unsupportedVersion }
            guard Set(snapshot.tasks.map(\.id)).count == snapshot.tasks.count,
                  snapshot.tasks.allSatisfy({ task in
                      !task.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
                      (1...10).contains(task.difficulty) &&
                      task.rewardXP == TaskXP.reward(difficulty: task.difficulty) &&
                      task.earnedXP == (task.completedAt == nil ? 0 : task.rewardXP)
                  }) else { throw OfflineTaskError.invalidData }
            tasks = snapshot.tasks
        } else {
            tasks = []
        }
    }

    @discardableResult
    public func create(title: String, difficulty: Int, now: Date = Date()) throws -> OfflineTask {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { throw OfflineTaskError.emptyTitle }
        let difficulty = min(10, max(1, difficulty))
        let task = OfflineTask(id: UUID(), title: title, difficulty: difficulty,
                               rewardXP: TaskXP.reward(difficulty: difficulty),
                               createdAt: now, completedAt: nil, earnedXP: 0)
        try persist([task] + tasks)
        return task
    }

    /// Repeated completion is a no-op, including after relaunch.
    public func complete(id: UUID, now: Date = Date()) throws {
        guard let index = tasks.firstIndex(where: { $0.id == id }) else {
            throw OfflineTaskError.missingTask
        }
        guard tasks[index].completedAt == nil else { return }
        var updated = tasks
        updated[index].completedAt = now
        updated[index].earnedXP = updated[index].rewardXP
        try persist(updated)
    }

    /// Reopening reverses this task's recorded reward exactly once.
    public func reopen(id: UUID) throws {
        guard let index = tasks.firstIndex(where: { $0.id == id }) else {
            throw OfflineTaskError.missingTask
        }
        guard tasks[index].completedAt != nil else { return }
        var updated = tasks
        updated[index].completedAt = nil
        updated[index].earnedXP = 0
        try persist(updated)
    }

    public func update(id: UUID, title: String, difficulty: Int) throws {
        guard let index = tasks.firstIndex(where: { $0.id == id }) else {
            throw OfflineTaskError.missingTask
        }
        guard tasks[index].completedAt == nil else { throw OfflineTaskError.completedTask }
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { throw OfflineTaskError.emptyTitle }
        let difficulty = min(10, max(1, difficulty))
        var updated = tasks
        updated[index].title = title
        updated[index].difficulty = difficulty
        updated[index].rewardXP = TaskXP.reward(difficulty: difficulty)
        try persist(updated)
    }

    public func delete(id: UUID) throws {
        guard let index = tasks.firstIndex(where: { $0.id == id }) else {
            throw OfflineTaskError.missingTask
        }
        guard tasks[index].completedAt == nil else { throw OfflineTaskError.completedTask }
        var updated = tasks
        updated.remove(at: index)
        try persist(updated)
    }

    private func persist(_ updated: [OfflineTask]) throws {
        let data = try JSONEncoder().encode(Snapshot(tasks: updated))
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        try data.write(to: fileURL, options: .atomic)
        tasks = updated
    }
}

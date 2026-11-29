import Foundation

public struct ChallengeQuest: Identifiable, Equatable {
    public let id: String
    public let title: String
    public let reward: Int
}

public enum ChallengeRules {
    public static let duration = 15
    // Existing mobile core quests, from packages/core/src/data/mockData.ts.
    public static let quests = [
        ChallengeQuest(id: "q_1", title: "30 Pushups, 30 Squats, 30 Situps", reward: 50),
        ChallengeQuest(id: "q_2", title: "Drink 1.5L of Water", reward: 30),
        ChallengeQuest(id: "q_3", title: "Learn 1 new concept about a topic you're passionate about", reward: 50),
        ChallengeQuest(id: "q_4", title: "1 Hour of Focused Work", reward: 80)
    ]

    /// Consistent UTC calendar days, intentionally independent of device timezone/DST.
    public static func day(startedAt: Date, now: Date) -> Int {
        let elapsed = HabitRules.day(containing: now).timeIntervalSince(HabitRules.day(containing: startedAt)) / 86_400
        return Int(min(1_000_000, max(-1_000_000, elapsed))) + 1
    }

    /// Existing challengeXp.ts thresholds: level 2 = 10, then floor(1.15 * level^3).
    public static func avatarLevel(xp: Int) -> Int {
        (1...16).last { level in
            let threshold = level == 1 ? 0 : level == 2 ? 10 : Int(floor(1.15 * pow(Double(level), 3)))
            return xp >= threshold
        } ?? 1
    }
}

public struct ChallengeCompletion: Codable, Equatable {
    public let questID: String
    public let day: Int
    public let completedAt: Date
    public let earnedXP: Int
}

public struct OfflineChallenge: Codable, Equatable {
    public let startedAt: Date
    public fileprivate(set) var completions: [ChallengeCompletion]
    public var earnedXP: Int { completions.reduce(0) { $0 + $1.earnedXP } }
    public var completedDays: Int {
        (1...ChallengeRules.duration).filter { day in
            completions.filter { $0.day == day }.count == ChallengeRules.quests.count
        }.count
    }
    public func completed(questID: String, on day: Int) -> Bool {
        completions.contains { $0.questID == questID && $0.day == day }
    }
}

public enum OfflineChallengeError: LocalizedError {
    case unsupportedVersion, invalidData, notStarted, invalidQuest, outsideWindow, clockMovedBack
    public var errorDescription: String? {
        switch self {
        case .unsupportedVersion: return "This challenge file needs a newer app. Your file has been kept."
        case .invalidData: return "The challenge file could not be validated. Your file has been kept."
        case .notStarted: return "Start your challenge first."
        case .invalidQuest: return "This quest could not be found."
        case .outsideWindow: return "Quest completion is available during the 15 UTC days of your challenge."
        case .clockMovedBack: return "Your device date is before saved challenge progress. Check the device clock."
        }
    }
}

/// Independent preview-only store. A single writer commits quest and reward together.
@MainActor
public final class OfflineChallengeStore {
    private struct Snapshot: Codable {
        var schemaVersion = 1
        var challenge: OfflineChallenge?
    }
    public private(set) var challenge: OfflineChallenge?
    private let fileURL: URL

    public init(fileURL: URL) throws {
        self.fileURL = fileURL
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return }
        let data = try Data(contentsOf: fileURL)
        let snapshot = try JSONDecoder().decode(Snapshot.self, from: data)
        guard snapshot.schemaVersion == 1 else { throw OfflineChallengeError.unsupportedVersion }
        if let challenge = snapshot.challenge {
            guard Self.isValid(challenge) else { throw OfflineChallengeError.invalidData }
        }
        challenge = snapshot.challenge
    }

    /// Starting twice preserves the original start and all progress.
    @discardableResult
    public func start(now: Date = Date()) throws -> Bool {
        if challenge != nil { return false }
        guard now.timeIntervalSinceReferenceDate.isFinite else { throw OfflineChallengeError.invalidData }
        try persist(OfflineChallenge(startedAt: now, completions: []))
        return true
    }

    @discardableResult
    public func complete(questID: String, now: Date = Date()) throws -> Bool {
        guard var updated = challenge else { throw OfflineChallengeError.notStarted }
        guard now.timeIntervalSinceReferenceDate.isFinite else { throw OfflineChallengeError.invalidData }
        guard let quest = ChallengeRules.quests.first(where: { $0.id == questID }) else {
            throw OfflineChallengeError.invalidQuest
        }
        guard now >= updated.startedAt,
              now >= (updated.completions.last?.completedAt ?? updated.startedAt) else {
            throw OfflineChallengeError.clockMovedBack
        }
        let day = ChallengeRules.day(startedAt: updated.startedAt, now: now)
        guard (1...ChallengeRules.duration).contains(day) else { throw OfflineChallengeError.outsideWindow }
        if updated.completed(questID: questID, on: day) { return false }
        updated.completions.append(ChallengeCompletion(questID: questID, day: day, completedAt: now, earnedXP: quest.reward))
        try persist(updated)
        return true
    }

    private static func isValid(_ challenge: OfflineChallenge) -> Bool {
        guard challenge.startedAt.timeIntervalSinceReferenceDate.isFinite,
              challenge.completions.count <= ChallengeRules.duration * ChallengeRules.quests.count else { return false }
        var keys = Set<String>()
        var latest = challenge.startedAt
        for completion in challenge.completions {
            guard completion.completedAt.timeIntervalSinceReferenceDate.isFinite,
                  completion.completedAt >= latest,
                  (1...ChallengeRules.duration).contains(completion.day),
                  completion.day == ChallengeRules.day(startedAt: challenge.startedAt, now: completion.completedAt),
                  let quest = ChallengeRules.quests.first(where: { $0.id == completion.questID }),
                  completion.earnedXP == quest.reward,
                  keys.insert("\(completion.day):\(completion.questID)").inserted else { return false }
            latest = completion.completedAt
        }
        return true
    }

    private func persist(_ updated: OfflineChallenge) throws {
        let data = try JSONEncoder().encode(Snapshot(challenge: updated))
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: fileURL, options: .atomic)
        challenge = updated
    }
}

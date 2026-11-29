import Foundation
import XCTest
@testable import LimitBreakCore

final class OfflineChallengeTests: XCTestCase {
    private func date(_ value: String) -> Date { ISO8601DateFormatter().date(from: value)! }

    func testUTCWindowAndExistingRewardsAndAvatarThresholds() {
        let start = date("2026-03-28T23:59:59Z")
        XCTAssertEqual(ChallengeRules.day(startedAt: start, now: start), 1)
        XCTAssertEqual(ChallengeRules.day(startedAt: start, now: date("2026-03-29T00:00:00Z")), 2)
        // European DST does not shorten or lengthen a UTC challenge day.
        XCTAssertEqual(ChallengeRules.day(startedAt: start, now: date("2026-03-30T00:30:00+02:00")), 2)
        XCTAssertEqual(ChallengeRules.day(startedAt: start, now: date("2026-04-11T23:59:59Z")), 15)
        XCTAssertEqual(ChallengeRules.day(startedAt: start, now: date("2026-04-12T00:00:00Z")), 16)
        XCTAssertEqual(ChallengeRules.quests.map(\.reward), [50, 30, 50, 80])
        XCTAssertEqual(ChallengeRules.avatarLevel(xp: 9), 1)
        XCTAssertEqual(ChallengeRules.avatarLevel(xp: 10), 2)
        XCTAssertEqual(ChallengeRules.avatarLevel(xp: 30), 2)
        XCTAssertEqual(ChallengeRules.avatarLevel(xp: 31), 3)
        XCTAssertEqual(ChallengeRules.avatarLevel(xp: 4709), 15)
        XCTAssertEqual(ChallengeRules.avatarLevel(xp: 4710), 16)
    }

    @MainActor
    func testStartCompleteRestartDuplicateAndMissedDays() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("challenge-v1.json")
        let store = try OfflineChallengeStore(fileURL: url)
        XCTAssertNil(store.challenge)
        XCTAssertThrowsError(try store.complete(questID: "q_1"))
        let start = date("2026-03-28T23:59:59Z")
        XCTAssertTrue(try store.start(now: start))
        XCTAssertFalse(try store.start(now: date("2026-04-01T12:00:00Z")))
        XCTAssertEqual(store.challenge?.startedAt, start)
        for quest in ChallengeRules.quests { XCTAssertTrue(try store.complete(questID: quest.id, now: start)) }
        XCTAssertEqual(store.challenge?.earnedXP, 210)
        XCTAssertEqual(store.challenge?.completedDays, 1)
        let restarted = try OfflineChallengeStore(fileURL: url)
        let bytes = try Data(contentsOf: url)
        XCTAssertFalse(try restarted.complete(questID: "q_1", now: start))
        XCTAssertEqual(try Data(contentsOf: url), bytes)
        XCTAssertTrue(try restarted.complete(questID: "q_1", now: date("2026-03-29T00:00:00Z")))
        XCTAssertTrue(try restarted.complete(questID: "q_1", now: date("2026-03-31T12:00:00Z")))
        XCTAssertEqual(restarted.challenge?.completions.last?.day, 4)
        XCTAssertEqual(restarted.challenge?.completedDays, 1)
        XCTAssertEqual(restarted.challenge?.earnedXP, 310)
        XCTAssertEqual(try OfflineChallengeStore(fileURL: url).challenge, restarted.challenge)
    }

    @MainActor
    func testWindowEndClockRollbackAndInvalidQuestDoNotWrite() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("challenge.json")
        let store = try OfflineChallengeStore(fileURL: url)
        try store.start(now: date("2026-01-01T12:00:00Z"))
        XCTAssertThrowsError(try store.complete(questID: "q_1", now: date("2026-01-01T11:59:59Z")))
        try store.complete(questID: "q_1", now: date("2026-01-15T23:59:59Z"))
        let bytes = try Data(contentsOf: url)
        XCTAssertThrowsError(try store.complete(questID: "q_2", now: date("2026-01-14T12:00:00Z")))
        XCTAssertThrowsError(try store.complete(questID: "q_2", now: date("2026-01-16T00:00:00Z")))
        XCTAssertThrowsError(try store.complete(questID: "unknown", now: date("2026-01-15T23:59:59Z")))
        XCTAssertEqual(try Data(contentsOf: url), bytes)
        XCTAssertEqual(store.challenge?.earnedXP, 50)
    }

    @MainActor
    func testFailedWritesDoNotChangeMemoryOrOtherPreviewData() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let taskURL = directory.appendingPathComponent("tasks-v1.json")
        let tasks = try OfflineTaskStore(fileURL: taskURL)
        try tasks.create(title: "Keep task", difficulty: 5)
        let taskBytes = try Data(contentsOf: taskURL)
        let url = directory.appendingPathComponent("challenge-v1.json")
        let store = try OfflineChallengeStore(fileURL: url)
        // Force an atomic save failure without changing the store's loaded state.
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        XCTAssertThrowsError(try store.start())
        XCTAssertNil(store.challenge)
        try FileManager.default.removeItem(at: url)
        let now = date("2026-01-01T12:00:00Z")
        try store.start(now: now)
        let before = store.challenge
        try FileManager.default.removeItem(at: url)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        XCTAssertThrowsError(try store.complete(questID: "q_1", now: now))
        XCTAssertEqual(store.challenge, before)
        XCTAssertEqual(try Data(contentsOf: taskURL), taskBytes)
    }

    @MainActor
    func testCorruptUnsupportedAndInvalidLedgerFilesArePreserved() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("challenge.json")
        let store = try OfflineChallengeStore(fileURL: url)
        let now = date("2026-01-01T12:00:00Z")
        try store.start(now: now)
        try store.complete(questID: "q_1", now: now)
        let original = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        var invalidFiles = [Data("broken".utf8), Data("{\"schemaVersion\":99}".utf8)]
        for field in ["earnedXP", "day", "questID", "duplicate", "completedAt"] {
            var object = original
            var challenge = try XCTUnwrap(object["challenge"] as? [String: Any])
            var completions = try XCTUnwrap(challenge["completions"] as? [[String: Any]])
            switch field {
            case "earnedXP": completions[0][field] = 999
            case "day": completions[0][field] = 2
            case "questID": completions[0][field] = "unknown"
            case "duplicate": completions.append(completions[0])
            default: completions[0][field] = now.addingTimeInterval(-1).timeIntervalSinceReferenceDate
            }
            challenge["completions"] = completions
            object["challenge"] = challenge
            invalidFiles.append(try JSONSerialization.data(withJSONObject: object))
        }
        for data in invalidFiles {
            try data.write(to: url)
            XCTAssertThrowsError(try OfflineChallengeStore(fileURL: url))
            XCTAssertEqual(try Data(contentsOf: url), data)
        }
    }
}

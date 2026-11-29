import Foundation
import XCTest
@testable import LimitBreakCore

final class OfflineHabitTests: XCTestCase {
    private func date(_ value: String) -> Date { ISO8601DateFormatter().date(from: value)! }

    func testSharedMobileHabitRewardFixtures() throws {
        let fixtures = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("fixtures/mobile-habit-xp.csv")
        let rows = try String(contentsOf: fixtures, encoding: .utf8)
            .split(whereSeparator: \.isNewline).dropFirst()
        XCTAssertFalse(rows.isEmpty)
        for row in rows {
            let columns = row.split(separator: ",")
            guard columns.count == 3, let difficulty = Int(columns[0]),
                  let streak = Int(columns[1]), let expected = Int(columns[2]) else {
                XCTFail("Invalid fixture: \(row)")
                continue
            }
            XCTAssertEqual(HabitRules.reward(difficulty: difficulty, streak: streak), expected,
                           "difficulty \(difficulty), streak \(streak)")
        }
    }

    @MainActor
    func testCheckInRestartDuplicateConsecutiveAndMissedDays() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("habits.json")
        let store = try OfflineHabitStore(fileURL: url)
        let habit = try store.create(title: "  Read daily  ", difficulty: 5)
        XCTAssertEqual(habit.title, "Read daily")
        XCTAssertEqual(store.earnedXP, 0)
        XCTAssertTrue(try store.checkIn(id: habit.id, now: date("2026-03-27T23:59:59Z")))
        XCTAssertFalse(try store.checkIn(id: habit.id, now: date("2026-03-27T23:59:59Z")))
        let restarted = try OfflineHabitStore(fileURL: url)
        XCTAssertFalse(try restarted.checkIn(id: habit.id, now: date("2026-03-27T23:59:59Z")))
        // UTC midnight crosses a day even when less than a second has elapsed.
        XCTAssertTrue(try restarted.checkIn(id: habit.id, now: date("2026-03-28T00:00:00Z")))
        XCTAssertEqual(restarted.habits[0].streak, 2)
        XCTAssertEqual(restarted.earnedXP, 45 + 60)
        // Europe/Berlin changes clocks on this date; UTC days remain consistent.
        try restarted.checkIn(id: habit.id, now: date("2026-03-29T12:00:00Z"))
        XCTAssertEqual(restarted.habits[0].streak, 3)
        XCTAssertEqual(restarted.habits[0].checkIns.last?.earnedXP, 76)
        try restarted.checkIn(id: habit.id, now: date("2026-03-31T12:00:00Z"))
        XCTAssertEqual(restarted.habits[0].streak, 1)
        XCTAssertEqual(restarted.earnedXP, 45 + 60 + 76 + 45)
        XCTAssertEqual(try OfflineHabitStore(fileURL: url).habits, restarted.habits)
    }

    func testRewardMatchesExistingUncappedFormula() {
        XCTAssertEqual((1...6).map { HabitRules.reward(difficulty: 5, streak: $0) },
                       [45, 60, 76, 92, 108, 123])
        XCTAssertEqual(HabitRules.reward(difficulty: 0, streak: 1), 13)
        XCTAssertEqual(HabitRules.reward(difficulty: 99, streak: 1), 85)
        XCTAssertEqual(HabitRules.day(containing: date("2026-11-29T00:30:00+02:00")),
                       date("2026-11-28T00:00:00Z"))
    }

    @MainActor
    func testClockRollbackAndFailedSaveLeaveLedgerUnchanged() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("habits.json")
        let store = try OfflineHabitStore(fileURL: url)
        XCTAssertThrowsError(try store.create(title: " \n ", difficulty: 1))
        let habit = try store.create(title: "Stretch", difficulty: 1)
        try store.checkIn(id: habit.id, now: date("2026-11-29T12:00:00Z"))
        let before = store.habits
        let originalData = try Data(contentsOf: url)
        XCTAssertThrowsError(try store.checkIn(id: habit.id, now: date("2026-11-28T12:00:00Z")))
        XCTAssertEqual(try Data(contentsOf: url), originalData)
        try FileManager.default.removeItem(at: url)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        XCTAssertThrowsError(try store.checkIn(id: habit.id, now: date("2026-11-30T12:00:00Z")))
        XCTAssertThrowsError(try store.create(title: "Cannot save", difficulty: 1))
        XCTAssertEqual(store.habits, before)
        XCTAssertEqual(store.earnedXP, 13)
    }

    @MainActor
    func testHabitsLeaveExistingTasksUnchangedAndRejectCorruption() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let taskURL = directory.appendingPathComponent("tasks-v1.json")
        let tasks = try OfflineTaskStore(fileURL: taskURL)
        let task = try tasks.create(title: "Keep this task", difficulty: 10)
        try tasks.complete(id: task.id)
        let taskBytes = try Data(contentsOf: taskURL)
        let url = directory.appendingPathComponent("habits-v1.json")
        let store = try OfflineHabitStore(fileURL: url)
        let habit = try store.create(title: "Walk", difficulty: 2)
        try store.checkIn(id: habit.id)
        XCTAssertEqual(try Data(contentsOf: taskURL), taskBytes)
        XCTAssertEqual(try OfflineTaskStore(fileURL: taskURL).earnedXP, 85)

        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        var habits = try XCTUnwrap(object["habits"] as? [[String: Any]])
        var checks = try XCTUnwrap(habits[0]["checkIns"] as? [[String: Any]])
        checks[0]["earnedXP"] = 999
        habits[0]["checkIns"] = checks
        object["habits"] = habits
        let invalidReward = try JSONSerialization.data(withJSONObject: object)
        for invalid in [invalidReward, Data("{\"schemaVersion\":99,\"habits\":[]}".utf8), Data("broken".utf8)] {
            try invalid.write(to: url)
            XCTAssertThrowsError(try OfflineHabitStore(fileURL: url))
            XCTAssertEqual(try Data(contentsOf: url), invalid)
        }
    }
}

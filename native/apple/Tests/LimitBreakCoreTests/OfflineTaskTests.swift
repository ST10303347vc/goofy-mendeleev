import Foundation
import XCTest
@testable import LimitBreakCore

final class OfflineTaskTests: XCTestCase {
    @MainActor
    func testReopenEditDeleteAndRestart() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("tasks.json")
        let store = try OfflineTaskStore(fileURL: url)
        let task = try store.create(title: "First title", difficulty: 1)
        try store.complete(id: task.id)
        XCTAssertThrowsError(try store.update(id: task.id, title: "Changed", difficulty: 10))
        XCTAssertThrowsError(try store.delete(id: task.id))
        XCTAssertEqual(store.earnedXP, 13)
        try store.reopen(id: task.id)
        try store.reopen(id: task.id)
        XCTAssertEqual(store.earnedXP, 0)
        try store.update(id: task.id, title: "  Revised  ", difficulty: 10)
        XCTAssertEqual(store.tasks[0].title, "Revised")
        XCTAssertEqual(store.tasks[0].rewardXP, 85)
        try store.complete(id: task.id)
        XCTAssertEqual(try OfflineTaskStore(fileURL: url).earnedXP, 85)
        try store.reopen(id: task.id)
        try store.delete(id: task.id)
        XCTAssertTrue(try OfflineTaskStore(fileURL: url).tasks.isEmpty)
    }

    @MainActor
    func testCreateCompleteAndRestartAwardsOnce() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("tasks.json")
        let store = try OfflineTaskStore(fileURL: url)
        let created = try store.create(title: "  Read a chapter  ", difficulty: 5)
        XCTAssertEqual(created.title, "Read a chapter")
        XCTAssertEqual(created.rewardXP, 45)
        XCTAssertEqual(store.earnedXP, 0)
        try store.complete(id: created.id)
        let completed = store.tasks[0]
        try store.complete(id: created.id)
        XCTAssertEqual(store.tasks[0], completed)
        let restarted = try OfflineTaskStore(fileURL: url)
        try restarted.complete(id: created.id)
        XCTAssertEqual(restarted.tasks, [completed])
        XCTAssertEqual(restarted.earnedXP, 45)
    }

    @MainActor
    func testInvalidInputAndFailedWritesDoNotChangeMemory() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let blockedParent = directory.appendingPathComponent("file")
        try Data().write(to: blockedParent)
        let store = try OfflineTaskStore(fileURL: blockedParent.appendingPathComponent("tasks.json"))
        XCTAssertThrowsError(try store.create(title: " \n ", difficulty: 1))
        XCTAssertThrowsError(try store.create(title: "Cannot save", difficulty: 1))
        XCTAssertTrue(store.tasks.isEmpty)
    }

    @MainActor
    func testCompletionFailureDoesNotAwardXP() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("tasks.json")
        let store = try OfflineTaskStore(fileURL: url)
        let created = try store.create(title: "Task", difficulty: 1)
        try FileManager.default.removeItem(at: url)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        XCTAssertThrowsError(try store.complete(id: created.id))
        XCTAssertNil(store.tasks[0].completedAt)
        XCTAssertEqual(store.earnedXP, 0)
    }

    @MainActor
    func testUnknownVersionAndCorruptionArePreserved() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("tasks.json")
        for content in ["{\"schemaVersion\":99,\"tasks\":[]}", "broken json"] {
            let original = Data(content.utf8)
            try original.write(to: url)
            XCTAssertThrowsError(try OfflineTaskStore(fileURL: url))
            XCTAssertEqual(try Data(contentsOf: url), original)
        }
    }
}

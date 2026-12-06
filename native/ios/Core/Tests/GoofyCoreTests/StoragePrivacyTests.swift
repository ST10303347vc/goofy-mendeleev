import Foundation
import XCTest
@testable import GoofyCore

@MainActor final class StoragePrivacyTests: XCTestCase {
    private var calendar: Calendar { var value = Calendar(identifier: .gregorian); value.timeZone = TimeZone(secondsFromGMT: 0)!; return value }
    private let now = ISO8601DateFormatter().date(from: "2026-12-08T12:00:00Z")!
    private func location() -> URL { FileManager.default.temporaryDirectory.appendingPathComponent("privacy-\(UUID())/tracker.json") }
    private func object(_ url: URL) throws -> [String: Any] { try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any]) }

    func testReflectionEditClearErasureAndDeletedTitlesHaveNoLiveCopies() throws {
        let url = location(); defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let store = try GoofyStore(fileURL: url, now: now, calendar: calendar)
        try store.saveReflection("private original phrase", now: now)
        try store.saveReflection("replacement private phrase", now: now)
        XCTAssertFalse(String(decoding: try store.exportData(), as: UTF8.self).contains("private original phrase"))
        XCTAssertEqual(store.state.history.filter { $0.kind == "reflection" }.count, 1)
        try store.deleteReflection(day: "2026-12-08", now: now)
        XCTAssertTrue(store.state.reflections.isEmpty)
        let task = try store.addTask(title: "private task title", notes: "task private notes", now: now)
        try store.setCompleted(id: task, completed: true, now: now)
        try store.deleteTask(id: task, now: now)
        XCTAssertEqual(store.state.points, 2)
        let export = String(decoding: try store.exportData(), as: UTF8.self)
        XCTAssertFalse(export.contains("private task title")); XCTAssertFalse(export.contains("task private notes"))
        let files = FileManager.default.enumerator(at: url.deletingLastPathComponent(), includingPropertiesForKeys: nil)!
        for case let file as URL in files where file.pathExtension == "json" {
            let text = String(decoding: try Data(contentsOf: file), as: UTF8.self)
            XCTAssertFalse(text.contains("private original phrase")); XCTAssertFalse(text.contains("replacement private phrase")); XCTAssertFalse(text.contains("private task title"))
        }
    }

    func testV1MigrationPreservesActiveAndUnrelatedHistoryAndRemovesJournalCopies() throws {
        let url = location(); defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        var legacy = TrackerState(); legacy.schemaVersion = 1; legacy.points = 8
        let id = UUID()
        legacy.tasks = [TrackerTask(id: id, title: "Still active", notes: "keep note", parentID: nil, repeatInterval: .never, priority: false, completed: false)]
        legacy.reflections = ["2026-12-07": "current journal"]
        legacy.history = [
            Activity(id: UUID(), date: now, title: "Daily reflection", detail: "old journal secret", points: 0, kind: "reflection"),
            Activity(id: UUID(), date: now, title: "Still active", detail: "Task created", points: 0, kind: "created"),
            Activity(id: UUID(), date: now, title: "Deleted identifier", detail: "Completed", points: 2, kind: "completed"),
            Activity(id: UUID(), date: now, title: "Unrelated workout", detail: "keep activity", points: 0, kind: "workout"),
        ]
        try JSONEncoder().encode(legacy).write(to: url)
        let store = try GoofyStore(fileURL: url, now: now, calendar: calendar)
        XCTAssertEqual(store.state.schemaVersion, 2); XCTAssertTrue(store.state.privacyMigrationNotice)
        XCTAssertEqual(store.state.tasks.first?.notes, "keep note"); XCTAssertEqual(store.state.points, 8)
        XCTAssertEqual(store.state.reflections["2026-12-07"], "current journal")
        XCTAssertTrue(store.state.history.contains { $0.title == "Still active" && $0.subjectID == id })
        XCTAssertTrue(store.state.history.contains { $0.title == "Unrelated workout" })
        let bytes = String(decoding: try store.exportData(), as: UTF8.self)
        XCTAssertFalse(bytes.contains("old journal secret")); XCTAssertFalse(bytes.contains("Deleted identifier"))
        XCTAssertFalse(store.hasRecoveryCopies)
        XCTAssertEqual(try object(url)["schemaVersion"] as? Int, 2) // original v1 app must reject it.
        XCTAssertEqual(try object(url)["storageVersion"] as? Int, 1)
    }

    func testUnknownFieldsInvalidGraphDatesAndMalformedRestorePreserveBytes() throws {
        let url = location(); defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let store = try GoofyStore(fileURL: url, now: now, calendar: calendar)
        _ = try store.addTask(title: "Keep", now: now)
        let before = store.state, bytes = try Data(contentsOf: url)
        var raw = try XCTUnwrap(JSONSerialization.jsonObject(with: store.exportData()) as? [String: Any])
        raw["futureFeature"] = true
        XCTAssertThrowsError(try store.restoreData(JSONSerialization.data(withJSONObject: raw), now: now))
        raw.removeValue(forKey: "futureFeature")
        for key in ["tasks", "habits", "waterML", "reflections", "history", "points", "workoutExerciseProgress", "muscleLogs", "calendarTimeZoneIdentifier"] {
            var nullBackup = raw; nullBackup[key] = NSNull()
            XCTAssertThrowsError(try store.restoreData(JSONSerialization.data(withJSONObject: nullBackup), now: now), key)
        }
        for key in ["workoutExerciseProgress", "muscleLogs", "calendarTimeZoneIdentifier"] {
            var incompleteBackup = raw; incompleteBackup.removeValue(forKey: key)
            XCTAssertThrowsError(try store.restoreData(JSONSerialization.data(withJSONObject: incompleteBackup), now: now), key)
        }
        var badZone = raw; badZone["calendarTimeZoneIdentifier"] = "Invalid/UnknownZone"
        XCTAssertThrowsError(try store.restoreData(JSONSerialization.data(withJSONObject: badZone), now: now))
        var tasks = try XCTUnwrap(raw["tasks"] as? [[String: Any]])
        tasks[0]["unknownNestedField"] = "do not lose"
        raw["tasks"] = tasks
        XCTAssertThrowsError(try store.restoreData(JSONSerialization.data(withJSONObject: raw), now: now))
        XCTAssertThrowsError(try store.restoreData(Data("{}".utf8), now: now))
        var invalid = before
        invalid.reflections["2026-02-30"] = "bad day"
        XCTAssertThrowsError(try store.restoreData(JSONEncoder().encode(invalid), now: now))
        invalid = before
        invalid.tasks = [TrackerTask(id: UUID(), title: "Cycle", notes: "", parentID: UUID(), repeatInterval: .never, priority: false, completed: false)]
        XCTAssertThrowsError(try store.restoreData(JSONEncoder().encode(invalid), now: now))
        XCTAssertEqual(store.state, before); XCTAssertEqual(try Data(contentsOf: url), bytes)
    }

    func testRestoreSameIDsIsImmutableFailureSafeRecoveryAndCopyErasure() throws {
        let url = location(); defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let store = try GoofyStore(fileURL: url, now: now, calendar: calendar)
        try store.logWater(now: now)
        let before = store.state, beforeBytes = try Data(contentsOf: url)
        let disk = TrackerStorage(url: url); _ = try disk.load()
        var revised = before
        let item = try XCTUnwrap(revised.history.first)
        revised.history[0] = Activity(id: item.id, date: item.date, title: "Changed same UUID", detail: "new", points: 0, kind: "water")
        disk.beforeManifestCommit = { throw TrackerError.invalidData }
        XCTAssertThrowsError(try disk.replace(revised, preserveOriginal: true))
        XCTAssertEqual(try Data(contentsOf: url), beforeBytes)
        XCTAssertEqual(try GoofyStore(fileURL: url, now: now, calendar: calendar).state, before)
        try store.restoreData(JSONEncoder().encode(revised), now: now)
        XCTAssertTrue(store.hasRecoveryCopies)
        XCTAssertEqual(store.state.history.first?.title, "Changed same UUID")
        store.eraseRecoveryCopies()
        XCTAssertFalse(store.hasRecoveryCopies)
        XCTAssertEqual(try GoofyStore(fileURL: url, now: now, calendar: calendar).state, store.state)
        let corrupt = Data("{unreadable".utf8); try corrupt.write(to: url)
        try GoofyStore.recoverData(JSONEncoder().encode(before), at: url, now: now)
        XCTAssertEqual(try GoofyStore(fileURL: url, now: now, calendar: calendar).state.history, before.history)
        let recovered = try GoofyStore(fileURL: url, now: now, calendar: calendar)
        try recovered.eraseAllData(now: now)
        XCTAssertTrue(recovered.state.history.isEmpty); XCTAssertFalse(recovered.hasRecoveryCopies)
    }

    func testWaterUndoRollbackAndGregorianPinnedTimezone() throws {
        let url = location(); defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let store = try GoofyStore(fileURL: url, now: now, calendar: calendar)
        for _ in 0..<10 { try store.logWater(now: now) }
        XCTAssertEqual(store.state.points, 1)
        try store.undoWater(now: now)
        XCTAssertEqual(store.water(now: now), 1_350); XCTAssertEqual(store.state.points, 0)
        try store.logWater(now: now); XCTAssertEqual(store.state.points, 1)
        let earlier = now.addingTimeInterval(-86_400)
        let reopened = try GoofyStore(fileURL: url, now: earlier, calendar: calendar)
        XCTAssertTrue(reopened.isClockBehind(now: earlier)); XCTAssertEqual(reopened.state.points, 1)
        XCTAssertThrowsError(try reopened.logWater(now: earlier))
        var buddhist = Calendar(identifier: .buddhist); buddhist.timeZone = calendar.timeZone
        XCTAssertEqual(GoofyStore.dayKey(now, calendar: buddhist), "2026-12-08")
        var travel = Calendar(identifier: .gregorian); travel.timeZone = TimeZone(secondsFromGMT: -12 * 3_600)!
        XCTAssertEqual(try GoofyStore(fileURL: url, now: now, calendar: travel).trackerTimeZone, calendar.timeZone.identifier)
    }

    func testIncrementalChunkCoalescingAndColdLoadBenchmark() throws {
        let url = location(); defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let store = try GoofyStore(fileURL: url, now: now, calendar: calendar)
        let habit = try store.addHabit(title: "Benchmark", now: now)
        let start = Date()
        for index in 0..<1_000 { try store.setHabitChecked(id: habit, checked: index % 2 == 0, now: now) }
        let chunkIDs = try XCTUnwrap(object(url)["chunkIDs"] as? [String])
        XCTAssertLessThanOrEqual(chunkIDs.count, 9)
        let mutationMS = Date().timeIntervalSince(start) * 1_000 / 1_000
        let portable = try store.exportData()
        try store.logWater(now: now)
        XCTAssertLessThan(store.lastPersistenceMetrics.bytesWritten, portable.count / 10)
        let cold = Date()
        let loaded = try GoofyStore(fileURL: url, now: now, calendar: calendar)
        let coldMS = Date().timeIntervalSince(cold) * 1_000
        XCTAssertEqual(loaded.state, store.state)
        let orphan = url.deletingLastPathComponent().appendingPathComponent("history-\(UUID())")
        try FileManager.default.createDirectory(at: orphan, withIntermediateDirectories: true)
        try Data("orphan".utf8).write(to: orphan.appendingPathComponent(UUID().uuidString + ".json"))
        _ = try GoofyStore(fileURL: url, now: now, calendar: calendar)
        XCTAssertFalse(FileManager.default.fileExists(atPath: orphan.path))
        print("STORAGE_BENCHMARK events=1000 chunks=\(chunkIDs.count) meanMutationMS=\(mutationMS) coldLoadMS=\(coldMS) portableBytes=\(portable.count) nextWriteBytes=\(store.lastPersistenceMetrics.bytesWritten)")
    }
}

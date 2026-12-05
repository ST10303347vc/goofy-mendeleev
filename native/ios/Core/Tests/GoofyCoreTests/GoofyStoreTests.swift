import XCTest
@testable import GoofyCore

@MainActor final class GoofyStoreTests: XCTestCase {
    private var calendar: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(secondsFromGMT: 0)!; return c }
    private func date(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }
    private func fixture() throws -> (GoofyStore, URL, Date) {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathComponent("tracker.json")
        let now = date("2026-12-05T12:00:00Z")
        return (try GoofyStore(fileURL: url, now: now, calendar: calendar), url, now)
    }
    func testStandaloneCompletionIsIdempotentAndReopenRefundsAcrossRestart() throws {
        let (store, url, now) = try fixture()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let task = try store.addTask(title: "Finish report", now: now)
        try store.setCompleted(id: task, completed: true, now: now)
        try store.setCompleted(id: task, completed: true, now: now)
        XCTAssertEqual(store.state.points, 2)
        let reopened = try GoofyStore(fileURL: url, now: now, calendar: calendar)
        XCTAssertTrue(reopened.state.tasks[0].completed)
        try reopened.setCompleted(id: task, completed: false, now: now)
        try reopened.setCompleted(id: task, completed: false, now: now)
        XCTAssertEqual(reopened.state.points, 0)
        XCTAssertEqual(reopened.state.history.filter { $0.kind == "completed" }.count, 1)
    }
    func testNestedStepsScoreOneEachAndParentsRecompute() throws {
        let (store, url, now) = try fixture()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let root = try store.addTask(title: "Project", now: now)
        let child = try store.addTask(title: "Draft", parentID: root, now: now)
        let leaf = try store.addTask(title: "Outline", parentID: child, now: now)
        try store.setCompleted(id: leaf, completed: true, now: now)
        XCTAssertEqual(store.state.points, 3)
        XCTAssertTrue(store.state.tasks.allSatisfy(\.completed))
        try store.setCompleted(id: root, completed: false, now: now)
        XCTAssertEqual(store.state.points, 0)
        try store.setCompleted(id: root, completed: true, now: now)
        XCTAssertEqual(store.state.points, 3)
    }
    func testAddingStepToCompletedStandaloneRefundsOriginalTwoAndDeleteRetainsEarned() throws {
        let (store, url, now) = try fixture()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let root = try store.addTask(title: "Project", now: now)
        try store.setCompleted(id: root, completed: true, now: now)
        _ = try store.addTask(title: "New step", parentID: root, now: now)
        XCTAssertEqual(store.state.points, 0)
        try store.setCompleted(id: root, completed: true, now: now)
        XCTAssertEqual(store.state.points, 2)
        try store.deleteTask(id: root, now: now)
        XCTAssertEqual(store.state.points, 2)
        XCTAssertTrue(store.state.tasks.isEmpty)
        XCTAssertEqual(store.state.history.reduce(0) { $0 + $1.points }, 2)
    }
    func testDailyRepeatResetsWithoutRefundAndPaysNextCycle() throws {
        let (store, url, now) = try fixture()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let root = try store.addTask(title: "Read", repeatInterval: .daily, now: now)
        try store.setCompleted(id: root, completed: true, now: now)
        let tomorrow = date("2026-12-06T00:01:00Z")
        let next = try GoofyStore(fileURL: url, now: tomorrow, calendar: calendar)
        XCTAssertFalse(next.state.tasks[0].completed)
        XCTAssertEqual(next.state.points, 2)
        try next.setCompleted(id: root, completed: true, now: tomorrow)
        XCTAssertEqual(next.state.points, 4)
        try next.setCompleted(id: root, completed: false, now: tomorrow)
        XCTAssertEqual(next.state.points, 2)
    }
    func testWeeklyRepeatUsesISOWeekAtYearBoundary() throws {
        let (_, url, _) = try fixture()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        try FileManager.default.removeItem(at: url)
        let sunday = date("2027-01-03T12:00:00Z")
        let store = try GoofyStore(fileURL: url, now: sunday, calendar: calendar)
        let root = try store.addTask(title: "Weekly review", repeatInterval: .weekly, now: sunday)
        try store.setCompleted(id: root, completed: true, now: sunday)
        try store.refresh(now: date("2027-01-03T23:00:00Z"))
        XCTAssertTrue(store.state.tasks[0].completed)
        try store.refresh(now: date("2027-01-04T00:00:00Z"))
        XCTAssertFalse(store.state.tasks[0].completed)
        XCTAssertEqual(store.state.points, 2)
    }
    func testWaterBottleBoundariesCapAndNewDayPreservePoints() throws {
        let (store, url, now) = try fixture()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        for _ in 0..<9 { try store.logWater(now: now) }
        XCTAssertEqual(store.water(now: now), 1_350)
        XCTAssertEqual(store.state.points, 0)
        try store.logWater(now: now)
        XCTAssertEqual(store.state.points, 1)
        for _ in 0..<30 { try store.logWater(now: now) }
        XCTAssertEqual(store.water(now: now), 4_500)
        XCTAssertEqual(store.state.points, 3)
        XCTAssertEqual(store.state.history.filter { $0.kind == "water" }.count, 30)
        let tomorrow = date("2026-12-06T00:01:00Z")
        try store.logWater(now: tomorrow)
        XCTAssertEqual(store.water(now: tomorrow), 150)
        XCTAssertEqual(store.state.points, 3)
    }
    func testBuildHabitUndoAndStreakNeverAwardPoints() throws {
        let (store, url, now) = try fixture()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let id = try store.addHabit(title: "Stretch", now: now)
        try store.setHabitChecked(id: id, checked: true, now: now)
        try store.setHabitChecked(id: id, checked: true, now: now)
        let tomorrow = date("2026-12-06T12:00:00Z")
        XCTAssertEqual(store.habitStreak(store.state.habits[0], now: tomorrow), 1)
        try store.setHabitChecked(id: id, checked: true, now: tomorrow)
        XCTAssertEqual(store.habitStreak(store.state.habits[0], now: tomorrow), 2)
        try store.setHabitChecked(id: id, checked: false, now: tomorrow)
        XCTAssertEqual(store.habitStreak(store.state.habits[0], now: tomorrow), 1)
        XCTAssertEqual(store.state.points, 0)
        XCTAssertEqual(store.state.history.filter { $0.kind == "check-in" }.count, 3)
    }
    func testInvalidMutationAndClockRollbackDoNotAlterSavedState() throws {
        let (store, url, now) = try fixture()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let before = try Data(contentsOf: url)
        XCTAssertThrowsError(try store.addTask(title: "  ", now: now))
        XCTAssertThrowsError(try store.addTask(title: "Child", parentID: UUID(), now: now))
        XCTAssertThrowsError(try store.logWater(now: date("2026-12-04T12:00:00Z")))
        XCTAssertEqual(try Data(contentsOf: url), before)
    }
    func testFailedDiskWriteDoesNotPublishCompletionOrReward() throws {
        let (store, url, now) = try fixture()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let task = try store.addTask(title: "Finish report", now: now)
        let before = store.state
        try FileManager.default.removeItem(at: url)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
        XCTAssertThrowsError(try store.setCompleted(id: task, completed: true, now: now))
        XCTAssertEqual(store.state, before)
        XCTAssertEqual(store.state.points, 0)
    }

    func testCorruptOrFutureStoreIsPreservedAndReflectionPersists() throws {
        let (store, url, now) = try fixture()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        try store.saveReflection("One useful step", now: now)
        XCTAssertEqual(try GoofyStore(fileURL: url, now: now, calendar: calendar).state.reflections["2026-12-05"], "One useful step")
        XCTAssertThrowsError(try store.saveReflection(String(repeating: "x", count: 2_001), now: now))
        let corrupted = Data("{broken".utf8)
        try corrupted.write(to: url)
        XCTAssertThrowsError(try GoofyStore(fileURL: url, now: now, calendar: calendar))
        XCTAssertEqual(try Data(contentsOf: url), corrupted)
        var future = TrackerState(); future.schemaVersion = 2
        let futureData = try JSONEncoder().encode(future)
        try futureData.write(to: url)
        XCTAssertThrowsError(try GoofyStore(fileURL: url, now: now, calendar: calendar))
        XCTAssertEqual(try Data(contentsOf: url), futureData)
    }
}

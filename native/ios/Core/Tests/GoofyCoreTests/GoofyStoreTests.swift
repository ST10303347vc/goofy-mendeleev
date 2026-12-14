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
        var future = TrackerState(); future.schemaVersion = 3
        let futureData = try JSONEncoder().encode(future)
        try futureData.write(to: url)
        XCTAssertThrowsError(try GoofyStore(fileURL: url, now: now, calendar: calendar))
        XCTAssertEqual(try Data(contentsOf: url), futureData)
    }

    func testProgressMetricsAndWaterFormatting() {
        XCTAssertEqual(GoofyStore.yearProgress(now: date("2026-01-01T00:00:00Z"), calendar: calendar), 0.0, accuracy: 0.001)
        XCTAssertEqual(GoofyStore.yearProgress(now: date("2026-07-02T12:00:00Z"), calendar: calendar), 50.0, accuracy: 0.2)
        XCTAssertGreaterThan(GoofyStore.yearProgress(now: date("2026-12-31T12:00:00Z"), calendar: calendar), 99.0)

        XCTAssertEqual(GoofyStore.dayProgress(now: date("2026-12-05T00:00:00Z"), calendar: calendar), 0.0, accuracy: 0.001)
        XCTAssertEqual(GoofyStore.dayProgress(now: date("2026-12-05T12:00:00Z"), calendar: calendar), 0.5, accuracy: 0.001)

        XCTAssertEqual(GoofyStore.personalProgress(points: 0), 0.0, accuracy: 0.001)
        XCTAssertEqual(GoofyStore.personalProgress(points: 25), 2.5, accuracy: 0.001)
        XCTAssertEqual(GoofyStore.personalProgress(points: 1_500), 100.0, accuracy: 0.001)

        XCTAssertEqual(GoofyStore.formatWaterLiters(0), "0 L")
        XCTAssertEqual(GoofyStore.formatWaterLiters(150), "0.15 L")
        XCTAssertEqual(GoofyStore.formatWaterLiters(1_350), "1.35 L")
        XCTAssertEqual(GoofyStore.formatWaterLiters(1_500), "1.5 L")
        XCTAssertEqual(GoofyStore.formatWaterLiters(4_500), "4.5 L")
    }

    func testBodyAnatomyPathsParseAndMirrorWithinViewBox() {
        func check(_ segments: [AnatomySegment]) {
            XCTAssertFalse(segments.isEmpty)
            for seg in segments {
                switch seg {
                case let .move(x, y), let .line(x, y):
                    XCTAssertTrue(x.isFinite && x >= 0 && x <= BodyAnatomy.viewBoxWidth)
                    XCTAssertTrue(y.isFinite && y >= 0 && y <= BodyAnatomy.viewBoxHeight)
                case let .quad(cx, cy, x, y):
                    XCTAssertTrue(cx.isFinite && cx >= 0 && cx <= BodyAnatomy.viewBoxWidth)
                    XCTAssertTrue(cy.isFinite && cy >= 0 && cy <= BodyAnatomy.viewBoxHeight)
                    XCTAssertTrue(x.isFinite && x >= 0 && x <= BodyAnatomy.viewBoxWidth)
                    XCTAssertTrue(y.isFinite && y >= 0 && y <= BodyAnatomy.viewBoxHeight)
                case let .cubic(c1x, c1y, c2x, c2y, x, y):
                    XCTAssertTrue(c1x.isFinite && c1x >= 0 && c1x <= BodyAnatomy.viewBoxWidth)
                    XCTAssertTrue(c1y.isFinite && c1y >= 0 && c1y <= BodyAnatomy.viewBoxHeight)
                    XCTAssertTrue(c2x.isFinite && c2x >= 0 && c2x <= BodyAnatomy.viewBoxWidth)
                    XCTAssertTrue(c2y.isFinite && c2y >= 0 && c2y <= BodyAnatomy.viewBoxHeight)
                    XCTAssertTrue(x.isFinite && x >= 0 && x <= BodyAnatomy.viewBoxWidth)
                    XCTAssertTrue(y.isFinite && y >= 0 && y <= BodyAnatomy.viewBoxHeight)
                case .close:
                    break
                }
            }
        }

        check(BodyAnatomy.halfOutlineSegments)
        check(BodyAnatomy.halfOutlineClosedSegments)
        check(BodyAnatomy.headSegments(for: .front))
        check(BodyAnatomy.headSegments(for: .back))
        check(BodyAnatomy.fiberSegments(for: .front))
        check(BodyAnatomy.lineSegments(for: .front))
        check(BodyAnatomy.fiberSegments(for: .back))
        check(BodyAnatomy.lineSegments(for: .back))

        for (_, segs) in BodyAnatomy.frontMuscleSegments + BodyAnatomy.backMuscleSegments {
            check(segs)
            let mir = BodyAnatomy.mirrored(segs)
            check(mir)
            let roundTrip = BodyAnatomy.mirrored(mir)
            XCTAssertEqual(roundTrip.count, segs.count)
            for (lhs, rhs) in zip(roundTrip, segs) {
                switch (lhs, rhs) {
                case let (.move(x1, y1), .move(x2, y2)), let (.line(x1, y1), .line(x2, y2)):
                    XCTAssertEqual(x1, x2, accuracy: 1e-9); XCTAssertEqual(y1, y2, accuracy: 1e-9)
                case let (.quad(cx1, cy1, x1, y1), .quad(cx2, cy2, x2, y2)):
                    XCTAssertEqual(cx1, cx2, accuracy: 1e-9); XCTAssertEqual(cy1, cy2, accuracy: 1e-9)
                    XCTAssertEqual(x1, x2, accuracy: 1e-9); XCTAssertEqual(y1, y2, accuracy: 1e-9)
                case let (.cubic(a1, b1, c1, d1, x1, y1), .cubic(a2, b2, c2, d2, x2, y2)):
                    XCTAssertEqual(a1, a2, accuracy: 1e-9); XCTAssertEqual(b1, b2, accuracy: 1e-9)
                    XCTAssertEqual(c1, c2, accuracy: 1e-9); XCTAssertEqual(d1, d2, accuracy: 1e-9)
                    XCTAssertEqual(x1, x2, accuracy: 1e-9); XCTAssertEqual(y1, y2, accuracy: 1e-9)
                case (.close, .close):
                    break
                default:
                    XCTFail("Segment mismatch: \(lhs) vs \(rhs)")
                }
            }
        }

        let covered = Set(BodyAnatomy.frontMuscles.map(\.0) + BodyAnatomy.backMuscles.map(\.0))
        XCTAssertEqual(covered, Set(MuscleGroup.allCases))
    }

    func testMuscleTrainingRecoveryStatesUndoAndBackwardsCompatibleDecode() throws {
        let (_, url, now) = try fixture()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        try FileManager.default.removeItem(at: url)

        let fourDaysAgo = date("2026-12-01T12:00:00Z")
        let store = try GoofyStore(fileURL: url, now: fourDaysAgo, calendar: calendar)

        // Fresh muscle is ready
        let initial = store.muscleRecovery(for: .chest, now: fourDaysAgo)
        XCTAssertEqual(initial.state, .ready)
        XCTAssertEqual(initial.percent, 0)
        XCTAssertFalse(initial.trainedToday)

        // Prior training 4 days ago, then trained today
        try store.logMuscleTrained(.chest, now: fourDaysAgo)
        try store.logMuscleTrained(.chest, now: now)
        try store.logMuscleTrained(.chest, now: now) // idempotent on same day
        XCTAssertEqual(store.state.points, 0)
        XCTAssertEqual(store.state.muscleLogs[MuscleGroup.chest.rawValue]?.count, 2)

        let justTrained = store.muscleRecovery(for: .chest, now: now)
        XCTAssertEqual(justTrained.state, .fatigued)
        XCTAssertEqual(justTrained.percent, 0)
        XCTAssertTrue(justTrained.trainedToday)

        let at36Hours = date("2026-12-07T00:00:00Z")
        let recovering = store.muscleRecovery(for: .chest, now: at36Hours)
        XCTAssertEqual(recovering.state, .recovering)
        XCTAssertEqual(recovering.percent, 60)
        XCTAssertEqual(recovering.hoursRemaining, 24)

        let at61Hours = date("2026-12-08T01:00:00Z")
        let ready = store.muscleRecovery(for: .chest, now: at61Hours)
        XCTAssertEqual(ready.state, .ready)
        XCTAssertEqual(ready.percent, 100)
        XCTAssertEqual(ready.hoursRemaining, 0)

        // Undo today's log preserves earlier day's log and restores recovered state
        try store.undoMuscleTrainedToday(.chest, now: now)
        let afterUndo = store.muscleRecovery(for: .chest, now: now)
        XCTAssertFalse(afterUndo.trainedToday)
        XCTAssertEqual(afterUndo.state, .ready)
        XCTAssertEqual(store.state.muscleLogs[MuscleGroup.chest.rawValue]?.count, 1)

        // Legacy v1 JSON without muscleLogs field decodes cleanly
        let legacyJSON = """
        {"schemaVersion":1,"tasks":[],"habits":[],"waterML":{},"reflections":{},"history":[],"points":5,"lastRefreshDay":"2026-12-05"}
        """
        try Data(legacyJSON.utf8).write(to: url)
        let legacyStore = try GoofyStore(fileURL: url, now: now, calendar: calendar)
        XCTAssertEqual(legacyStore.state.points, 5)
        XCTAssertTrue(legacyStore.state.muscleLogs.isEmpty)
    }
}

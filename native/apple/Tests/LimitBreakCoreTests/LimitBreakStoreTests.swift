import Foundation
import XCTest
@testable import LimitBreakCore

final class LimitBreakStoreTests: XCTestCase {
    private func date(_ iso: String) -> Date {
        let formatter = ISO8601DateFormatter()
        return formatter.date(from: iso) ?? Date(timeIntervalSince1970: 0)
    }

    private func tempStoreURL() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("limitbreak-tests-\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent("limitbreak-state-v2.json")
    }

    @MainActor
    func testOnboardingTasksChaptersAndAtomicHabitsResourceLoading() async throws {
        let url = tempStoreURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

        let store = try LimitBreakStore(fileURL: url)
        let profile = try store.createProfile(
            displayName: "Alex",
            senseiID: "sensei_2",
            experienceMode: .tasks,
            appMode: .full
        )
        XCTAssertEqual(profile.displayName, "Alex")
        XCTAssertEqual(profile.enabledPillars, Pillar.allCases)

        // General task splits XP across 4 pillars cleanly
        let generalTask = try store.addTask(title: "Clean workspace", scope: .general, difficulty: 5)
        XCTAssertEqual(generalTask.xpReward, 45)
        try store.completeTask(id: generalTask.id)
        XCTAssertEqual(store.state.profile?.pillarXP.physical, 12)
        XCTAssertEqual(store.state.profile?.pillarXP.mental, 12)
        XCTAssertEqual(store.state.profile?.pillarXP.wealth, 12)
        XCTAssertEqual(store.state.profile?.pillarXP.vitality, 12)

        // Reopen reverses the general award
        try store.reopenTask(id: generalTask.id)
        XCTAssertEqual(store.state.profile?.pillarXP.total, 0)

        // Atomic Habits book creation and chapter text resource check
        let book = try store.startAtomicHabitsBook()
        XCTAssertEqual(book.chapters.count, AtomicHabitsCatalog.allChapters.count)
        XCTAssertEqual(AtomicHabitsCatalog.allChapters.count, 21)

        for chapter in AtomicHabitsCatalog.allChapters {
            let text = ChapterTextRepository.text(for: chapter.pdfFile)
            XCTAssertFalse(text.isEmpty, "Missing text for \(chapter.pdfFile)")
            XCTAssertFalse(ChapterTextRepository.paragraphs(for: chapter.pdfFile).isEmpty)
        }

        // Complete first chapter -> awards exact chapter XP to mental pillar and triggers avatar level up
        let firstChapter = try XCTUnwrap(book.chapters.first)
        let outcome = try store.completeChapter(taskID: book.id, chapterID: firstChapter.id, notes: "Great start")
        XCTAssertEqual(store.state.profile?.pillarXP.mental, firstChapter.xpReward)
        XCTAssertTrue(outcome.newlyUnlockedAvatarLevels.contains(2))

        // Reload from disk and verify persistence
        let reloaded = try LimitBreakStore(fileURL: url)
        XCTAssertEqual(reloaded.state, store.state)
    }

    @MainActor
    func testHabitsBuildQuitCoreQuestsMainTasksAndAchievements() async throws {
        let url = tempStoreURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

        let store = try LimitBreakStore(fileURL: url)
        let day1 = date("2026-06-01T10:00:00Z")
        let day2 = date("2026-06-02T10:00:00Z")
        let day3 = date("2026-06-03T10:00:00Z")

        try store.createProfile(displayName: "Jordan", experienceMode: .challenge, appMode: .full, now: day1)

        // Max 2 quit habits guard
        let q1 = try store.addHabit(title: "No soda", scope: .general, kind: .quit, difficulty: 10, now: day1)
        let q2 = try store.addHabit(title: "No late scrolling", scope: .general, kind: .quit, difficulty: 8, now: day1)
        XCTAssertThrowsError(try store.addHabit(title: "Third quit", scope: .general, kind: .quit, difficulty: 5, now: day1))

        // Day 1 complete, Day 2 slip resets streak, Day 3 complete starts at streak 1
        try store.completeHabit(id: q1.id, now: day1)
        XCTAssertEqual(store.state.habits.first(where: { $0.id == q1.id })?.streak, 1)
        try store.failHabit(id: q1.id, now: day2)
        XCTAssertEqual(store.state.habits.first(where: { $0.id == q1.id })?.streak, 0)
        try store.completeCoreQuest(questID: "q_2", now: day2)
        try store.completeHabit(id: q1.id, now: day3)
        XCTAssertEqual(store.state.habits.first(where: { $0.id == q1.id })?.streak, 1)
        try store.deleteHabit(id: q2.id)

        // Core quests are idempotent per UTC day
        try store.completeCoreQuest(questID: "q_1", now: day1)
        try store.completeCoreQuest(questID: "q_1", now: day1)
        XCTAssertEqual(store.state.questCompletions.count, 1)

        // Main task advances up to 15
        for _ in 0..<16 {
            try store.completeMainTask(pillar: .physical, now: day3)
        }
        XCTAssertEqual(store.state.profile?.progress(for: .physical), 15)

        // Custom workout + battle log unlock First Blood & The Architect
        try store.saveCustomWorkout(
            name: "Push Day",
            exercises: [RoutineExercise(exerciseID: "ex_1", sets: 3, reps: 12)]
        )
        try store.logWorkoutSession(workoutName: "Push Day", xpEarned: 120, now: day3)
        XCTAssertEqual(store.state.battleLog.count, 1)
        let unlocked = Set(store.state.profile?.unlockedAchievements ?? [])
        XCTAssertTrue(unlocked.contains("a_first_blood"))
        XCTAssertTrue(unlocked.contains("a_creator"))
        XCTAssertTrue(unlocked.contains("a_dedication"))
    }

    @MainActor
    func testBackupExportImportAndCorruptionPreservation() async throws {
        let url = tempStoreURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

        let store = try LimitBreakStore(fileURL: url)
        try store.createProfile(displayName: "Taylor")
        try store.addTask(title: "Read 10 pages", scope: .mental, difficulty: 4)
        let backup = try store.exportBackupJSON()

        try store.resetAllData()
        XCTAssertNil(store.state.profile)
        try store.importBackupJSON(backup)
        XCTAssertEqual(store.state.profile?.displayName, "Taylor")
        XCTAssertEqual(store.state.tasks.count, 1)

        for invalid in [Data("corrupt".utf8), Data("{\"schemaVersion\":99}".utf8)] {
            try invalid.write(to: url)
            XCTAssertThrowsError(try LimitBreakStore(fileURL: url))
            XCTAssertEqual(try Data(contentsOf: url), invalid)
        }
    }
}

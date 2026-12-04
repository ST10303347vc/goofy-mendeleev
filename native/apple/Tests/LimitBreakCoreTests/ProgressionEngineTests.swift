import Foundation
import XCTest
@testable import LimitBreakCore

final class ProgressionEngineTests: XCTestCase {
    func testPillarAndGlobalLevelsMatchCoreFormulas() {
        XCTAssertEqual(ProgressionEngine.calculatePillarLevel(xp: 0), 1)
        XCTAssertEqual(ProgressionEngine.calculatePillarLevel(xp: 99), 1)
        XCTAssertEqual(ProgressionEngine.calculatePillarLevel(xp: 100), 1)
        XCTAssertEqual(ProgressionEngine.calculatePillarLevel(xp: 283), 2)
        XCTAssertEqual(ProgressionEngine.calculateGlobalLevel(totalXP: 1119), 5)

        let progress = ProgressionEngine.globalXPProgress(totalXP: 350)
        XCTAssertEqual(progress.currentLevel, 2)
        XCTAssertEqual(progress.xpInCurrentLevel, 350 - 282)
        XCTAssertGreaterThan(progress.progressPercentage, 0)
        XCTAssertLessThan(progress.progressPercentage, 100)
    }

    func testDominantAuraAndUserTitles() {
        let neutral = ProgressionEngine.dominantAura(for: PillarXP())
        XCTAssertEqual(neutral.name, "Neutral")
        XCTAssertNil(neutral.pillar)

        let mentalTop = ProgressionEngine.dominantAura(for: PillarXP(physical: 20, mental: 150, wealth: 50, vitality: 10))
        XCTAssertEqual(mentalTop.name, "Azure")
        XCTAssertEqual(mentalTop.pillar, .mental)

        XCTAssertEqual(ProgressionEngine.userTitle(globalLevel: 1, dominantPillar: nil), "Initiate")
        XCTAssertEqual(ProgressionEngine.userTitle(globalLevel: 5, dominantPillar: .physical), "Novice Vanguard")
        XCTAssertEqual(ProgressionEngine.userTitle(globalLevel: 10, dominantPillar: .mental), "Warrior Sage")
        XCTAssertEqual(ProgressionEngine.userTitle(globalLevel: 25, dominantPillar: .wealth), "Champion Merchant")
        XCTAssertEqual(ProgressionEngine.userTitle(globalLevel: 50, dominantPillar: .vitality), "Ascendant Guardian")
    }

    func testChallengeAvatarThresholdsAndAssets() {
        XCTAssertEqual(ProgressionEngine.avatarLevels.count, 16)
        XCTAssertEqual(ProgressionEngine.avatarLevels[0].xpRequired, 0)
        XCTAssertEqual(ProgressionEngine.avatarLevels[1].xpRequired, 10)
        XCTAssertEqual(ProgressionEngine.avatarLevels[15].xpRequired, 4710)
        XCTAssertEqual(ProgressionEngine.avatarLevels[15].assetName, "avatar-17")

        let lv1 = ProgressionEngine.avatarLevelProgress(totalXP: 9)
        XCTAssertEqual(lv1.currentLevel, 1)
        XCTAssertEqual(lv1.nextLevel, 2)
        XCTAssertFalse(lv1.isMaxLevel)

        let lv16 = ProgressionEngine.avatarLevelProgress(totalXP: 5000)
        XCTAssertEqual(lv16.currentLevel, 16)
        XCTAssertNil(lv16.nextLevel)
        XCTAssertTrue(lv16.isMaxLevel)
    }

    func testWorkoutSetXPAndGeneralPillarSplit() {
        XCTAssertEqual(ProgressionEngine.workoutSetXP(rank: .E, streak: 0, comboCount: 0), 10)
        XCTAssertEqual(ProgressionEngine.workoutSetXP(rank: .S, streak: 20, comboCount: 10), 60)
        XCTAssertEqual(ProgressionEngine.generalPillarShare(totalXP: 45), 12)
        XCTAssertEqual(ProgressionEngine.generalPillarShare(totalXP: 80), 20)
    }
}

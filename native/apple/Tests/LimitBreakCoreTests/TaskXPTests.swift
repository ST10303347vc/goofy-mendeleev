import Foundation
import XCTest
@testable import LimitBreakCore

final class TaskXPTests: XCTestCase {
    func testMobileTaskRewardFixtures() throws {
        let fixtures = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("fixtures/mobile-task-xp.csv")
        let rows = try String(contentsOf: fixtures, encoding: .utf8).split(whereSeparator: \.isNewline).dropFirst()
        XCTAssertFalse(rows.isEmpty)
        for row in rows {
            let columns = row.split(separator: ",")
            XCTAssertEqual(columns.count, 2)
            guard columns.count == 2, let difficulty = Int(columns[0]), let expected = Int(columns[1]) else {
                XCTFail("Invalid fixture: \(row)")
                continue
            }
            XCTAssertEqual(TaskXP.reward(difficulty: difficulty), expected, "difficulty \(difficulty)")
        }
    }
}

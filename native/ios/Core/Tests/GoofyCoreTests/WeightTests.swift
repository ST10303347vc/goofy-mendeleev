import XCTest
@testable import GoofyCore

@MainActor final class WeightTests: XCTestCase {
    private let now = ISO8601DateFormatter().date(from: "2026-12-06T12:00:00Z")!
    private func file() -> URL { FileManager.default.temporaryDirectory.appendingPathComponent("weight-\(UUID())/tracker.json") }
    func testWeightLifecycleRestartExportAndErase() throws {
        let url = file(); defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let store = try GoofyStore(fileURL: url, now: now)
        try store.setFitnessVisible(false, now: now)
        let insights = GoofyLocalInsights.summary(state: store.state, now: now)
        try store.saveWeight(day: "2026-12-01", value: 176.369809744, unit: .lb, now: now)
        try store.saveWeight(day: "2026-12-04", value: 81, unit: .kg, now: now)
        try store.setWeightTarget(82, unit: .kg, now: now)
        XCTAssertEqual(store.state.weightEntries[0].kilograms, 80, accuracy: 0.00001)
        XCTAssertEqual(GoofyLocalInsights.summary(state: store.state, now: now), insights)
        XCTAssertEqual(store.state.points, 0); XCTAssertTrue(store.state.history.isEmpty)
        let reopened = try GoofyStore(fileURL: url, now: now)
        XCTAssertEqual(reopened.state.weightEntries, store.state.weightEntries)
        XCTAssertEqual(reopened.state.weightTargetKG, 82); XCTAssertFalse(reopened.state.fitnessVisible)
        let id = try XCTUnwrap(reopened.state.weightEntries.first?.id)
        try reopened.saveWeight(id: id, day: "2026-12-02", value: 79, unit: .kg, now: now)
        try reopened.restoreData(reopened.exportData(), now: now)
        XCTAssertEqual(reopened.state.weightEntries.first?.day, "2026-12-02")
        try reopened.eraseActivityHistory(now: now)
        XCTAssertEqual(reopened.state.weightEntries.count, 2)
        try reopened.deleteWeight(id: id, now: now)
        XCTAssertEqual(reopened.state.weightEntries.count, 1)
        try reopened.setWeightTarget(nil, unit: .kg, now: now)
        XCTAssertNil(reopened.state.weightTargetKG)
        try reopened.eraseAllData(now: now)
        XCTAssertTrue(reopened.state.weightEntries.isEmpty); XCTAssertNil(reopened.state.weightTargetKG)
        XCTAssertFalse(reopened.hasRecoveryCopies)
    }
    func testInvalidNumbersDatesAndBackupsLeaveStoreUnchanged() throws {
        let url = file(); defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let store = try GoofyStore(fileURL: url, now: now)
        let before = store.state
        for invalid in [Double.nan, .infinity, -1, 0, 1_001] {
            XCTAssertThrowsError(try store.saveWeight(day: "2026-12-01", value: invalid, unit: .kg, now: now))
            XCTAssertThrowsError(try store.setWeightTarget(invalid, unit: .kg, now: now))
        }
        for day in ["2026-02-30", "2026-12-07", "bad"] { XCTAssertThrowsError(try store.saveWeight(day: day, value: 80, unit: .kg, now: now)) }
        var raw = try XCTUnwrap(JSONSerialization.jsonObject(with: store.exportData()) as? [String: Any])
        let row: [String: Any] = ["id": UUID().uuidString, "day": "2026-12-01", "kilograms": 80]
        for invalid: Any in [NSNull(), "bad", [row, row], [["id": UUID().uuidString, "day": "2026-12-07", "kilograms": 80]], [["id": UUID().uuidString, "day": "2026-02-30", "kilograms": 80]], [["id": UUID().uuidString, "day": "2026-12-01", "kilograms": -2]], [["id": UUID().uuidString, "day": "2026-12-01", "kilograms": 80, "secret": true]]] {
            raw["weightEntries"] = invalid
            XCTAssertThrowsError(try store.restoreData(JSONSerialization.data(withJSONObject: raw), now: now))
        }
        raw.removeValue(forKey: "weightEntries")
        for invalid: Any in ["bad", -1, 1_001] {
            raw["weightTargetKG"] = invalid
            XCTAssertThrowsError(try store.restoreData(JSONSerialization.data(withJSONObject: raw), now: now))
        }
        XCTAssertEqual(store.state, before)
    }
    func testOldV1V2BackupsAndManifestDefaultWeightFields() throws {
        let url = file(); defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let store = try GoofyStore(fileURL: url, now: now)
        var raw = try XCTUnwrap(JSONSerialization.jsonObject(with: store.exportData()) as? [String: Any])
        for key in ["weightEntries", "weightUnit", "weightTargetKG"] { raw.removeValue(forKey: key) }
        for version in [1, 2] {
            raw["schemaVersion"] = version
            try store.restoreData(JSONSerialization.data(withJSONObject: raw), now: now)
            XCTAssertTrue(store.state.weightEntries.isEmpty); XCTAssertEqual(store.state.weightUnit, .kg); XCTAssertNil(store.state.weightTargetKG)
        }
        var manifest = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        var state = try XCTUnwrap(manifest["state"] as? [String: Any])
        for key in ["weightEntries", "weightUnit", "weightTargetKG"] { state.removeValue(forKey: key) }
        manifest["state"] = state
        try JSONSerialization.data(withJSONObject: manifest).write(to: url)
        let reopened = try GoofyStore(fileURL: url, now: now)
        XCTAssertTrue(reopened.state.weightEntries.isEmpty); XCTAssertEqual(reopened.state.weightUnit, .kg)
    }
}

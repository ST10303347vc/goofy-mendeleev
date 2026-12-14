import Foundation

/// Run with Shared/GoofyWidgetSnapshot.swift using swiftc. Never accesses the real App Group.
@main struct WidgetSnapshotCheck {
    static func main() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("widget-check-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("snapshot.json")
        let now = ISO8601DateFormatter().date(from: "2026-12-08T21:59:00Z")!
        func snapshot(fitness: Bool) -> GoofyWidgetSnapshot {
            GoofyWidgetSnapshot(recordedAt: now, day: "2026-12-08", timeZoneIdentifier: "Africa/Johannesburg", points: 12,
                personalProgress: 1.2, yearProgress: 93, waterML: 1_500,
                completedWorkouts: fitness ? 2 : nil, fitnessProgress: fitness ? 1.05 : nil,
                muscles: [WidgetMuscleSnapshot(id: "chest", label: "Chest", percent: 50, state: "recovering")], guidedWorkoutAvailable: true)
        }
        let visible = snapshot(fitness: true)
        precondition(visible.isValid)
        precondition(!visible.isStale(at: now.addingTimeInterval(30)))
        precondition(visible.isStale(at: now.addingTimeInterval(60))) // midnight in the pinned zone
        precondition(visible.isStale(at: now.addingTimeInterval(-1))) // clock rollback
        precondition(GoofyWidgetSnapshot.placeholder.isPlaceholder)
        precondition(GoofyWidgetSnapshot.read(from: nil) == nil)
        try JSONEncoder().encode(visible).write(to: file, options: .atomic)
        precondition(GoofyWidgetSnapshot.read(from: file) == visible)
        let hidden = snapshot(fitness: false)
        let bytes = try JSONEncoder().encode(hidden)
        let raw = try JSONSerialization.jsonObject(with: bytes) as! [String: Any]
        precondition(raw["fitnessProgress"] == nil && raw["completedWorkouts"] == nil)
        let permitted: Set<String> = ["schemaVersion", "recordedAt", "day", "timeZoneIdentifier", "points", "personalProgress", "yearProgress", "waterML", "muscles", "guidedWorkoutAvailable", "isPlaceholder"]
        precondition(Set(raw.keys) == permitted)
        try bytes.write(to: file, options: .atomic)
        precondition(GoofyWidgetSnapshot.read(from: file)?.completedWorkouts == nil)
        var invalid = raw; invalid["waterML"] = 4_650
        try JSONSerialization.data(withJSONObject: invalid).write(to: file)
        precondition(GoofyWidgetSnapshot.read(from: file) == nil)
        invalid = raw; invalid["schemaVersion"] = 2
        try JSONSerialization.data(withJSONObject: invalid).write(to: file)
        precondition(GoofyWidgetSnapshot.read(from: file) == nil)
        try Data("bad data".utf8).write(to: file)
        precondition(GoofyWidgetSnapshot.read(from: file) == nil)
        for (url, destination) in [(GoofyWidgetLink.progress, GoofyWidgetDestination.progress), (GoofyWidgetLink.body, .body), (GoofyWidgetLink.water, .water), (GoofyWidgetLink.workoutResume, .workoutResume)] {
            precondition(GoofyWidgetLink.destination(for: url) == destination)
        }
        for text in ["goofy://water?add=1", "goofy://water/add", "goofy://water#undo", "goofy://user@water", "https://water", "goofy://erase"] {
            precondition(GoofyWidgetLink.destination(for: URL(string: text)!) == nil)
        }
        print("Widget snapshot checks passed: private fixture roundtrip, hidden fitness, invalid data, pinned midnight, read-only links.")
    }
}

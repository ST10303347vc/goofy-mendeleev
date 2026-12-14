import Foundation

/// Display-only aggregates. Never contains tracker objects, titles, notes or histories.
struct WidgetMuscleSnapshot: Codable, Equatable, Sendable {
    let id: String
    let label: String
    let percent: Int?
    let state: String
}
struct GoofyWidgetSnapshot: Codable, Equatable, Sendable {
    let schemaVersion: Int
    let recordedAt: Date
    let day: String
    let timeZoneIdentifier: String
    let points: Int
    let personalProgress: Double
    let yearProgress: Double
    let waterML: Int
    let completedWorkouts: Int?
    let fitnessProgress: Double?
    let muscles: [WidgetMuscleSnapshot]
    let guidedWorkoutAvailable: Bool
    let isPlaceholder: Bool

    init(recordedAt: Date, day: String, timeZoneIdentifier: String, points: Int, personalProgress: Double, yearProgress: Double, waterML: Int, completedWorkouts: Int?, fitnessProgress: Double?, muscles: [WidgetMuscleSnapshot], guidedWorkoutAvailable: Bool, isPlaceholder: Bool = false) {
        schemaVersion = 1; self.recordedAt = recordedAt; self.day = day; self.timeZoneIdentifier = timeZoneIdentifier
        self.points = points; self.personalProgress = personalProgress; self.yearProgress = yearProgress
        self.waterML = waterML; self.completedWorkouts = completedWorkouts; self.fitnessProgress = fitnessProgress
        self.muscles = muscles; self.guidedWorkoutAvailable = guidedWorkoutAvailable; self.isPlaceholder = isPlaceholder
    }
    static let groupIdentifier = "group.com.goofy.tracker.ios"
    static let sharedFileURL: URL? = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupIdentifier)?
        .appendingPathComponent("WidgetDisplay", isDirectory: true).appendingPathComponent("snapshot-v1.json")
    static let placeholder = GoofyWidgetSnapshot(recordedAt: Date(timeIntervalSince1970: 0), day: "", timeZoneIdentifier: "GMT", points: 0, personalProgress: 0, yearProgress: 0, waterML: 0, completedWorkouts: nil, fitnessProgress: nil, muscles: [], guidedWorkoutAvailable: false, isPlaceholder: true)
    var calendar: Calendar {
        var value = Calendar(identifier: .gregorian)
        value.timeZone = TimeZone(identifier: timeZoneIdentifier) ?? TimeZone(secondsFromGMT: 0)!
        return value
    }
    func isStale(at now: Date = Date()) -> Bool {
        guard !isPlaceholder, recordedAt <= now, now.timeIntervalSince(recordedAt) < 86_400 else { return true }
        let c = calendar.dateComponents([.year, .month, .day], from: now)
        return day != String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
    static func read(from url: URL? = sharedFileURL) -> GoofyWidgetSnapshot? {
        guard let url, let data = try? Data(contentsOf: url, options: .mappedIfSafe), data.count <= 65_536,
              let value = try? JSONDecoder().decode(Self.self, from: data), value.isValid else { return nil }
        return value
    }
    var isValid: Bool {
        let identifiers: Set<String> = ["chest", "shoulders", "biceps", "triceps", "forearms", "back", "core", "glutes", "quads", "hamstrings", "calves"]
        return schemaVersion == 1 && recordedAt.timeIntervalSince1970.isFinite && TimeZone(identifier: timeZoneIdentifier) != nil
            && points >= 0 && personalProgress.isFinite && (0...100).contains(personalProgress)
            && yearProgress.isFinite && (0...100).contains(yearProgress)
            && (0...4_500).contains(waterML) && waterML % 150 == 0
            && (completedWorkouts.map { $0 >= 0 } ?? true)
            && (fitnessProgress.map { $0.isFinite && (0...100).contains($0) } ?? true)
            && (completedWorkouts == nil) == (fitnessProgress == nil)
            && muscles.count <= 11 && Set(muscles.map(\.id)).count == muscles.count
            && muscles.allSatisfy { identifiers.contains($0.id) && $0.label.count <= 32 && ($0.percent.map { (0...100).contains($0) } ?? true) && ["none", "early", "recovering", "elapsed"].contains($0.state) }
            && (isPlaceholder || day.range(of: #"^[0-9]{4}-[0-9]{2}-[0-9]{2}$"#, options: .regularExpression) != nil)
    }
}

enum GoofyWidgetDestination: String { case progress, body, water, workoutResume = "workout-resume" }
enum GoofyWidgetLink {
    static let progress = URL(string: "goofy://progress")!
    static let body = URL(string: "goofy://body")!
    static let water = URL(string: "goofy://water")!
    static let workoutResume = URL(string: "goofy://workout-resume")!
    static func destination(for url: URL) -> GoofyWidgetDestination? {
        guard url.scheme?.lowercased() == "goofy", url.query == nil, url.fragment == nil,
              url.user == nil, url.password == nil, url.port == nil, url.path.isEmpty || url.path == "/",
              let host = url.host?.lowercased() else { return nil }
        return GoofyWidgetDestination(rawValue: host)
    }
}

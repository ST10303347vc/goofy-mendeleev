import Foundation
import UIKit
import WidgetKit
import GoofyCore

@MainActor final class WidgetSnapshotPublisher {
    private var previous: GoofyWidgetSnapshot?
    private var lastWrite = Date.distantPast
    func publish(model: GoofyModel, force: Bool = false) {
        guard !model.isUITesting, let url = GoofyWidgetSnapshot.sharedFileURL else { return }
        let snapshot: GoofyWidgetSnapshot
        if model.store == nil || model.store?.isClockBehind(now: model.now) == true {
            snapshot = .placeholder
        } else {
            snapshot = GoofyWidgetSnapshot(recordedAt: model.now, day: model.today, timeZoneIdentifier: model.calendar.timeZone.identifier,
                points: model.state.points, personalProgress: model.personalProgress, yearProgress: model.yearProgress,
                waterML: model.state.waterML[model.today] ?? 0,
                completedWorkouts: model.state.fitnessVisible ? GoofyTrainingPlan.yearlyCompletedSessions(state: model.state, now: model.now, calendar: model.calendar) : nil,
                fitnessProgress: model.state.fitnessVisible ? GoofyTrainingPlan.fitnessProgress(state: model.state, now: model.now, calendar: model.calendar) : nil,
                muscles: MuscleGroup.allCases.map { muscle in
                    let value = model.recovery(for: muscle)
                    return WidgetMuscleSnapshot(id: muscle.rawValue, label: muscle.label, percent: value.hoursSince == nil ? nil : value.percent,
                        state: value.hoursSince == nil ? "none" : value.state == .fatigued ? "early" : value.state == .recovering ? "recovering" : "elapsed")
                }, guidedWorkoutAvailable: model.state.guidedWorkout != nil)
        }
        // Countdown seconds do not consume widget reload budgets. Data changes still publish immediately.
        if !force, let previous, sameDisplay(previous, snapshot), model.now.timeIntervalSince(lastWrite) < 300 { return }
        do {
            try Self.write(snapshot, to: url)
            previous = snapshot; lastWrite = model.now
            WidgetCenter.shared.reloadAllTimelines()
        } catch {
            // Missing group entitlement or protected data never creates another tracker or blocks the app.
        }
    }
    private func sameDisplay(_ a: GoofyWidgetSnapshot, _ b: GoofyWidgetSnapshot) -> Bool {
        a.day == b.day && a.timeZoneIdentifier == b.timeZoneIdentifier && a.points == b.points
            && a.waterML == b.waterML && a.completedWorkouts == b.completedWorkouts && a.fitnessProgress == b.fitnessProgress
            && a.muscles == b.muscles && a.guidedWorkoutAvailable == b.guidedWorkoutAvailable && a.isPlaceholder == b.isPlaceholder
    }
    static func write(_ snapshot: GoofyWidgetSnapshot, to url: URL) throws {
        let directory = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: directory.path)
        var values = URLResourceValues(); values.isExcludedFromBackup = true
        var excluded = directory; try excluded.setResourceValues(values)
        let data = try JSONEncoder().encode(snapshot)
        try data.write(to: url, options: [.atomic, .completeFileProtection])
    }
}

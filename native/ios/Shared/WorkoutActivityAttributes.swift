import ActivityKit
import Foundation

/// No task notes, exercise names or custom workout titles leave the app in an activity.
@available(iOS 16.1, *)
struct WorkoutActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        let phase: String
        let currentSet: Int
        let targetSets: Int
        let remainingSeconds: Int
        let durationSeconds: Int
        let isPaused: Bool
        let continuesInBackground: Bool
        let updatedAt: Date
        let intervalEnd: Date
    }
    let occurrenceID: String
    let scheduledDay: String
}

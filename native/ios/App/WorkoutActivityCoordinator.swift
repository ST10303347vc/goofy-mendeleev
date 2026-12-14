import ActivityKit
import Foundation
import GoofyCore
import UIKit
import UserNotifications

/// Work pauses outside the app. Optional background rest follows its durable deadline.
/// Activities and alerts never advance or save workout work.
@MainActor final class WorkoutActivityCoordinator: NSObject, UNUserNotificationCenterDelegate {
    static let shared = WorkoutActivityCoordinator()
    static var isAvailable: Bool {
        if #available(iOS 16.2, *) { return ActivityAuthorizationInfo().areActivitiesEnabled }
        return false
    }
    private override init() {
        super.init()
        UNUserNotificationCenter.current().delegate = self
    }
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler completionHandler: @escaping () -> Void) {
        let restAlert = response.notification.request.identifier == "goofy.local-rest-end"
        completionHandler()
        if restAlert { Task { @MainActor in GoofyModel.shared.openWidgetURL(GoofyWidgetLink.workoutResume) } }
    }
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification, withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([]) // Rest alerts are for background rest only.
    }
    private var revision = 0
    private var pending: Request?
    private var worker: Task<Void, Never>?
    private struct Request {
        let guided: GuidedWorkoutState
        let active: Bool
        let now: Date
        let allowStart: Bool
        let restAlertsEnabled: Bool
    }
    func synchronize(guided: GuidedWorkoutState?, appIsActive: Bool, enabled: Bool, restAlertsEnabled: Bool = false, now: Date = Date(), allowStart: Bool = false) {
        if let guided, guided.isValid, guided.phase != .review,
           enabled {
            pending = Request(guided: guided, active: appIsActive, now: now, allowStart: allowStart, restAlertsEnabled: restAlertsEnabled)
        } else { pending = nil }
        revision += 1
        schedule()
    }
    func endAll() {
        pending = nil; revision += 1
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [Self.restAlertID])
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [Self.restAlertID])
        schedule()
    }
    private static let restAlertID = "goofy.local-rest-end"
    func requestRestAlertPermission() async -> Bool {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral: return true
        case .notDetermined: return (try? await center.requestAuthorization(options: [.alert, .sound])) == true
        default: return false
        }
    }
    private func reconcileRestAlert(_ request: Request?, version: Int) async {
        let center = UNUserNotificationCenter.current()
        guard let request, request.restAlertsEnabled, !request.active,
              request.guided.phase == .rest, !request.guided.isPaused,
              let deadline = request.guided.restDeadline, deadline > Date() else {
            center.removePendingNotificationRequests(withIdentifiers: [Self.restAlertID])
            center.removeDeliveredNotifications(withIdentifiers: [Self.restAlertID])
            return
        }
        let settings = await center.notificationSettings()
        guard version == revision else { return }
        guard [.authorized, .provisional, .ephemeral].contains(settings.authorizationStatus) else {
            center.removePendingNotificationRequests(withIdentifiers: [Self.restAlertID]); return
        }
        let content = UNMutableNotificationContent()
        content.title = "Rest finished"
        content.body = "Open Goofy when you’re ready for your next set."
        content.sound = .default
        content.userInfo = ["goofyRoute": "workout-resume"]
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, deadline.timeIntervalSinceNow), repeats: false)
        try? await center.add(UNNotificationRequest(identifier: Self.restAlertID, content: content, trigger: trigger))
    }
    private func schedule() {
        guard worker == nil else { return }
        worker = Task {
            while !Task.isCancelled {
                let version = revision
                if #available(iOS 16.2, *) { await reconcile(pending) }
                await reconcileRestAlert(pending, version: version)
                if version == revision { worker = nil; return }
            }
            worker = nil
        }
    }
    @available(iOS 16.2, *) private func reconcile(_ request: Request?) async {
        let existing = ActivityKit.Activity<WorkoutActivityAttributes>.activities
        guard let request, ActivityAuthorizationInfo().areActivitiesEnabled else {
            for activity in existing { await activity.end(nil, dismissalPolicy: .immediate) }
            return
        }
        let guided = request.guided
        let occurrence = WorkoutTracking.key(day: guided.scheduledDay, sessionID: guided.session.id, exerciseID: "activity")
        var matching: ActivityKit.Activity<WorkoutActivityAttributes>?
        for activity in existing {
            if activity.attributes.occurrenceID == occurrence, matching == nil,
               activity.activityState == .active || activity.activityState == .stale { matching = activity }
            else { await activity.end(nil, dismissalPolicy: .immediate) }
        }
        // An activity can be started only while the app is active. An existing activity
        // can receive its last paused state during the lock/background transition.
        let restRunning = guided.phase == .rest && !guided.isPaused && guided.restDeadline != nil
        let ready = restRunning && (guided.restDeadline ?? request.now) <= request.now
        let paused = guided.isPaused || (!request.active && !restRunning) || ready
        let state = WorkoutActivityAttributes.ContentState(phase: ready ? "ready" : guided.phase.rawValue,
            currentSet: guided.setNumber, targetSets: guided.exercise?.plannedSets ?? 0,
            remainingSeconds: ready ? 0 : guided.remainingSeconds, durationSeconds: guided.durationSeconds,
            isPaused: paused, continuesInBackground: restRunning, updatedAt: request.now,
            intervalEnd: guided.restDeadline ?? request.now.addingTimeInterval(Double(guided.remainingSeconds)))
        let content = ActivityContent(state: state, staleDate: paused ? nil : restRunning ? guided.restDeadline : request.now.addingTimeInterval(30))
        if let matching { await matching.update(content) }
        else if request.allowStart && request.active && UIApplication.shared.applicationState == .active {
            do {
                _ = try ActivityKit.Activity.request(attributes: WorkoutActivityAttributes(occurrenceID: occurrence, scheduledDay: guided.scheduledDay), content: content, pushType: nil)
            } catch { /* Disabled, unsupported and system limits never interrupt a workout. */ }
        }
    }
}

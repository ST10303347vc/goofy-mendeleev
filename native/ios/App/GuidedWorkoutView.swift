import SwiftUI
import Combine
import GoofyCore
import AVFoundation
import UIKit

/// Work stays in the foreground. Opted-in background rest uses a saved deadline.
struct GuidedWorkoutView: View {
    @ObservedObject var model: GoofyModel
    let session: WorkoutSession
    let scheduledDay: String
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @State private var guided: GuidedWorkoutState?
    @State private var seconds = 60
    @State private var bothSides = 90
    @State private var sounds = false
    @State private var voiceCues = false
    @State private var logReview = false
    @State private var discard = false
    @State private var previousIdleSetting = false
    @State private var requestingRestAlerts = false
    @State private var restAlertMessage: String?
    @State private var lastTick = ContinuousClock.now
    @State private var checkpoint = ContinuousClock.now
    @StateObject private var cue = GuidedCuePlayer()
    private let timer = Timer.publish(every: 0.25, on: .main, in: .common).autoconnect()
    private var ink: Color {
        guard let guided, guided.phase != .review else { return GoofyTheme.ink }
        return guided.phase == .work ? Color(red: 0.09, green: 0.40, blue: 0.26) : guided.remainingSeconds <= 15 ? Color(red: 0.59, green: 0.25, blue: 0.20) : Color(red: 0.10, green: 0.35, blue: 0.52)
    }
    private var wash: Color { ink.opacity(0.15) }
    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .bottom) {
                GoofyTheme.paper
                if let guided, guided.phase != .review {
                    TimelineView(.animation(minimumInterval: 1 / 30, paused: guided.isPaused || reduceMotion)) { context in
                        GuidedWave(progress: max(0, min(1, 1 - Double(guided.remainingSeconds) / Double(guided.durationSeconds))),
                            phase: context.date.timeIntervalSinceReferenceDate * 1.65, reduced: reduceMotion)
                            .fill(wash)
                            .animation(reduceMotion ? nil : .linear(duration: 1), value: guided.remainingSeconds)
                    }.id("\(guided.phase.rawValue)-\(guided.exerciseIndex)-\(guided.setNumber)")
                        .ignoresSafeArea().accessibilityHidden(true)
                        .animation(reduceMotion ? nil : .easeInOut(duration: 0.55), value: guided.phase)
                        .animation(reduceMotion ? nil : .easeInOut(duration: 0.55), value: guided.remainingSeconds <= 15)
                }
                VStack(spacing: 18) {
                    HStack(alignment: .top) {
                        Text(guided == nil ? "Automatic workout" : guided?.phase == .review ? "Review workout" : guided?.phase == .rest ? "Rest" : guided?.exercise?.title ?? session.title)
                            .font(.title.weight(.semibold)).foregroundStyle(GoofyTheme.ink).fixedSize(horizontal: false, vertical: true)
                            .accessibilityAddTraits(.isHeader)
                        Spacer(minLength: 8)
                        if let guided, !guided.isPaused, guided.phase != .review {
                            Button { pause() } label: { Image(systemName: "pause.fill").frame(width: 44, height: 44).overlay(Rectangle().stroke(ink.opacity(0.4))) }
                                .accessibilityLabel("Pause workout").accessibilityIdentifier("guidedPause")
                        } else {
                            Button { pause(); dismiss() } label: { Image(systemName: "xmark").frame(width: 44, height: 44).overlay(Rectangle().stroke(ink.opacity(0.4))) }
                                .accessibilityLabel("Close workout").accessibilityIdentifier("guidedClose")
                        }
                    }
                    if guided == nil || guided?.phase == .review {
                        Text("\(session.title) · \(scheduledDay)").font(.caption.monospaced()).foregroundStyle(GoofyTheme.muted)
                    }
                    if let guided {
                        if guided.phase == .review { review(guided) }
                        else if typeSize.isAccessibilitySize || verticalSizeClass == .compact || guided.isPaused {
                            ScrollView { interval(guided).frame(minHeight: max(350, geometry.size.height - 140)) }
                        } else { interval(guided) }
                    } else if typeSize.isAccessibilitySize || verticalSizeClass == .compact { ScrollView { setup } }
                    else { ScrollView { setup } }
                }.padding(22).frame(maxWidth: 560).frame(maxWidth: .infinity, maxHeight: .infinity)
            }.foregroundStyle(ink)
        }
        .preferredColorScheme(.light)
        .onAppear {
            previousIdleSetting = UIApplication.shared.isIdleTimerDisabled
            if var saved = model.state.guidedWorkout, saved.session == session, saved.scheduledDay == scheduledDay {
                if saved.restDeadline != nil && model.state.liveActivityEnabled { saved.reconcileBackgroundRest(now: Date()) }
                else { saved.isPaused = true; saved.restDeadline = nil }
                saved.mergeActualProgress(model.state); guided = saved; persist()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)) { _ in pause() }
        .onChange(of: scenePhase) { phase in
            if phase != .active { backgroundWorkout() }
            else if let saved = model.state.guidedWorkout, saved.session == session, saved.scheduledDay == scheduledDay {
                var restored = saved; restored.reconcileBackgroundRest(now: Date()); guided = restored; lastTick = ContinuousClock.now
            }
        }
        .onDisappear { if scenePhase == .active { pause() } else { backgroundWorkout() }; cue.stop(); UIApplication.shared.isIdleTimerDisabled = previousIdleSetting }
        .onChange(of: guided?.isPaused) { _ in UIApplication.shared.isIdleTimerDisabled = (guided?.isPaused == false && guided?.phase != .review) ? true : previousIdleSetting }
        .onChange(of: guided?.phase) { phase in
            UIApplication.shared.isIdleTimerDisabled = (guided?.isPaused == false && phase != .review) ? true : previousIdleSetting
            if UIAccessibility.isVoiceOverRunning {
                UIAccessibility.post(notification: .announcement, argument: phase == .review ? "Review your actual sets" : phase == .rest ? "Rest" : guided?.exercise?.title)
            }
        }
        .onReceive(timer) { _ in
            let now = ContinuousClock.now
            guard scenePhase == .active, var value = guided, !value.isPaused, value.phase != .review else { return }
            if value.restDeadline != nil {
                let previous = value
                value.reconcileBackgroundRest(now: Date()); lastTick = now
                guard value != previous else { return }
                guided = value
                if value.phase != previous.phase || checkpoint.duration(to: now) >= .seconds(15) { persist(); checkpoint = now }
                return
            }
            let elapsed = Int(lastTick.duration(to: now).components.seconds)
            guard elapsed > 0 else { return }
            guard elapsed <= 3 else { pause(); return }
            let previousPhase = value.phase
            let previousIndex = value.exerciseIndex
            let previousRemaining = value.remainingSeconds
            for _ in 0..<elapsed { value.tick() }
            lastTick = lastTick.advanced(by: .seconds(elapsed)); guided = value
            if previousPhase != value.phase || previousIndex != value.exerciseIndex || (value.phase == .rest && previousRemaining > 15 && value.remainingSeconds <= 15) { playCue() }
            if previousPhase != value.phase || previousIndex != value.exerciseIndex || checkpoint.duration(to: now) >= .seconds(15) { persist(); checkpoint = now }
        }
        .confirmationDialog("Discard this workout’s set progress?", isPresented: $discard, titleVisibility: .visible) {
            Button("Discard progress", role: .destructive) {
                if model.perform({ try $0.discardWorkoutProgress(session: session, day: scheduledDay) }) { guided = nil; dismiss() }
            }
            Button("Keep progress", role: .cancel) {}
        } message: { Text("Clears set counts and the timer. No workout, points or muscle training is recorded.") }
        .sheet(isPresented: $logReview) {
            NavigationStack {
                WorkoutLogSheet(model: model, session: session, scheduledDay: scheduledDay, onSaved: {
                    model.perform { try $0.saveGuidedWorkout(nil) }; dismiss()
                })
            }
        }
    }
    private var setup: some View {
        VStack(alignment: .leading, spacing: 20) {
            Spacer(minLength: 0)
            Stepper("Seconds per set: \(seconds)", value: $seconds, in: 15...600, step: 15).accessibilityIdentifier("guidedSetDuration")
            Stepper("Both sides: \(bothSides) seconds", value: $bothSides, in: 15...600, step: 15).accessibilityIdentifier("guidedBothDuration")
            activityPreference
            Toggle("Sound cues", isOn: $sounds).accessibilityIdentifier("guidedSounds")
            if sounds { Toggle("Spoken cues", isOn: $voiceCues) }
            Text("Move at your own pace. Skip passes over an interval. Review the estimated sets before saving. Sound respects Silent mode.").font(.subheadline).foregroundStyle(GoofyTheme.muted)
            Spacer(minLength: 0)
            Button("Start workout") {
                var value = GuidedWorkoutState(session: session, scheduledDay: scheduledDay, state: model.state,
                    secondsPerSet: seconds, secondsBothSides: bothSides, soundEnabled: sounds, voiceEnabled: voiceCues)
                guard value.isValid else { return }
                value.isPaused = false; guided = value; lastTick = ContinuousClock.now
                if persist() { startActivity(); playCue() } else { guided = nil }
            }.buttonStyle(GuidedPrimaryStyle()).accessibilityIdentifier("guidedStart")
            Text("No points or muscles change automatically.").font(.caption).foregroundStyle(GoofyTheme.muted)
        }
    }
    private var activityPreference: some View {
        VStack(alignment: .leading, spacing: 4) {
            Toggle("Lock Screen workout", isOn: Binding(get: { model.state.liveActivityEnabled }, set: { enabled in
                model.perform { try $0.setLiveActivityEnabled(enabled) }
            })).disabled(!WorkoutActivityCoordinator.isAvailable && !model.state.liveActivityEnabled)
                .accessibilityIdentifier("guidedLiveActivityToggle")
            Text(WorkoutActivityCoordinator.isAvailable ? "Shows phase, set and time. Rest can continue when locked. Work pauses." : "Live Activities are unavailable or disabled in iPhone settings.")
                .font(.caption).foregroundStyle(GoofyTheme.muted)
            if model.state.liveActivityEnabled {
                Toggle("Rest-end alert", isOn: Binding(get: { model.state.restAlertsEnabled }, set: { enabled in
                    if !enabled { model.perform { try $0.setRestAlertsEnabled(false) }; return }
                    requestingRestAlerts = true
                    Task { @MainActor in
                        let allowed = await WorkoutActivityCoordinator.shared.requestRestAlertPermission()
                        model.perform { try $0.setRestAlertsEnabled(allowed) }
                        restAlertMessage = allowed ? nil : "Allow notifications in iPhone settings to receive rest alerts."
                        requestingRestAlerts = false
                    }
                })).disabled(requestingRestAlerts).accessibilityIdentifier("guidedRestAlertToggle")
                Text(restAlertMessage ?? "Optional notification when a background rest ends.").font(.caption).foregroundStyle(GoofyTheme.muted)
            }
        }
    }
    private func interval(_ value: GuidedWorkoutState) -> some View {
        VStack(spacing: 14) {
            Spacer(minLength: 8)
            if value.isPaused { Text("Paused").font(.headline).accessibilityIdentifier("guidedPaused") }
            Text(value.phase == .work ? value.exercise?.repetitionDescription?.components(separatedBy: " reps").first ?? "At your own pace" : value.remainingSeconds <= 15 ? "GET READY" : "TIME LEFT")
                .font(.headline).multilineTextAlignment(.center)
            if value.phase == .work {
                Text("\(value.setNumber)").font(.system(size: 80, weight: .regular, design: .monospaced))
                    .accessibilityLabel("Set \(value.setNumber) of \(value.exercise?.plannedSets ?? 0)").accessibilityIdentifier("guidedSetNumber")
            }
            Text(String(format: "%02d:%02d", value.remainingSeconds / 60, value.remainingSeconds % 60))
                .font(.system(size: value.phase == .rest ? 72 : 36, weight: .regular, design: .monospaced))
                .minimumScaleFactor(0.65).lineLimit(1).accessibilityIdentifier("guidedTimer")
                .accessibilityLabel("\(value.remainingSeconds) seconds remaining")
            if value.phase == .rest, let next = value.upcomingExercise {
                VStack(spacing: 4) {
                    Text("UP NEXT").font(.caption.monospaced()).foregroundStyle(GoofyTheme.muted)
                    Text(next.title).font(.headline).foregroundStyle(GoofyTheme.ink)
                }.multilineTextAlignment(.center)
            }
            Spacer(minLength: 8)
            if value.isPaused {
                activityPreference
                Button("Resume") { guided?.isPaused = false; guided?.restDeadline = nil; lastTick = ContinuousClock.now; if persist() { startActivity() } }
                    .buttonStyle(GuidedPrimaryStyle()).accessibilityIdentifier("guidedResume")
                Button("End and review") { guided?.review(); persist(); cue.stop() }.buttonStyle(GuidedSecondaryStyle(ink: ink)).accessibilityIdentifier("guidedEnd")
                Button("Discard progress", role: .destructive) { discard = true }.buttonStyle(GuidedSecondaryStyle(ink: ink)).accessibilityIdentifier("guidedDiscard")
            } else {
                HStack(spacing: 8) {
                    Button("Skip") { guided?.skip(); lastTick = ContinuousClock.now; persist(); playCue() }.accessibilityIdentifier("guidedSkip")
                    Button("+30 sec") { guided?.extend(); persist() }.accessibilityIdentifier("guidedExtend")
                }.buttonStyle(GuidedSecondaryStyle(ink: ink))
            }

        }
    }
    private func review(_ value: GuidedWorkoutState) -> some View {
        VStack(spacing: 12) {
            Text("Adjust these estimates to the sets you actually did. \(value.skippedIntervals) \(value.skippedIntervals == 1 ? "interval" : "intervals") skipped. Skipped work is not counted.")
                .font(.subheadline).foregroundStyle(GoofyTheme.muted)
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(session.exercises) { exercise in
                        let count = guided?.proposedSets[exercise.id] ?? 0
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 5) {
                                Text(exercise.title).font(.subheadline.weight(.semibold))
                                Text("\(count) of \(exercise.plannedSets ?? 0) sets").font(.subheadline.monospaced())
                            }.frame(maxWidth: .infinity, alignment: .leading)
                            HStack(spacing: 6) {
                                Button { guided?.proposedSets[exercise.id] = max(0, count - 1); persist() } label: {
                                    Image(systemName: "minus").frame(width: 44, height: 44).overlay(Rectangle().stroke(GoofyTheme.line))
                                }.disabled(count == 0).opacity(count == 0 ? 0.35 : 1)
                                    .accessibilityLabel("Decrease actual sets for \(exercise.title)")
                                    .accessibilityIdentifier("guidedActual-\(exercise.id)-Decrement")
                                Button { guided?.proposedSets[exercise.id] = min(exercise.plannedSets ?? 0, count + 1); persist() } label: {
                                    Image(systemName: "plus").frame(width: 44, height: 44).overlay(Rectangle().stroke(GoofyTheme.line))
                                }.disabled(count >= (exercise.plannedSets ?? 0)).opacity(count >= (exercise.plannedSets ?? 0) ? 0.35 : 1)
                                    .accessibilityLabel("Increase actual sets for \(exercise.title)")
                                    .accessibilityIdentifier("guidedActual-\(exercise.id)-Increment")
                            }.buttonStyle(.plain)
                        }.padding(.vertical, 10).overlay(alignment: .bottom) { Rectangle().fill(GoofyTheme.line).frame(height: 1) }
                            .accessibilityElement(children: .contain).accessibilityIdentifier("guidedActual-\(exercise.id)")
                    }
                }
            }
            Button("Review log") { if saveActual() { logReview = true } }
                .buttonStyle(GuidedPrimaryStyle()).accessibilityIdentifier("guidedReviewLog")
            Button("Save sets only") {
                if saveActual(), model.perform({ try $0.saveGuidedWorkout(nil) }) { dismiss() }
            }.buttonStyle(GuidedSecondaryStyle(ink: ink)).accessibilityIdentifier("guidedSaveSets")
            Text("Review log saves these set counts. Confirm the workout separately. No muscles are marked automatically.").font(.caption).foregroundStyle(GoofyTheme.muted).padding(.bottom, 24)
        }
    }
    @discardableResult private func persist() -> Bool {
        guard let guided else { return false }
        let saved = model.perform { try $0.saveGuidedWorkout(guided) }
        if !saved {
            self.guided?.isPaused = true; self.guided?.restDeadline = nil
            WorkoutActivityCoordinator.shared.synchronize(guided: self.guided, appIsActive: scenePhase == .active,
                enabled: model.state.liveActivityEnabled, restAlertsEnabled: model.state.restAlertsEnabled)
        }
        return saved
    }
    private func pause() {
        guard guided != nil, model.state.guidedWorkout?.session.id == session.id,
              model.state.guidedWorkout?.scheduledDay == scheduledDay,
              !GoofyTrainingPlan.completed(session, day: scheduledDay, state: model.state) else { cue.stop(); return }
        guided?.isPaused = true; guided?.restDeadline = nil; persist(); cue.stop()
    }
    private func backgroundWorkout() {
        guard var value = guided, model.state.guidedWorkout?.session.id == session.id else { return }
        value.prepareForBackground(allowRest: model.state.liveActivityEnabled, now: Date())
        guided = value; persist(); cue.stop()
    }
    private func startActivity() {
        WorkoutActivityCoordinator.shared.synchronize(guided: guided, appIsActive: scenePhase == .active,
            enabled: model.state.liveActivityEnabled, restAlertsEnabled: model.state.restAlertsEnabled, allowStart: true)
    }
    private func saveActual() -> Bool {
        guard let guided else { return false }
        return model.perform { try $0.replaceWorkoutExerciseCounts(session: session, day: scheduledDay, counts: guided.proposedSets) }
    }
    private func playCue() {
        guard let value = guided, value.soundEnabled else { return }
        let message: String
        if value.phase == .review { message = "Review your actual sets." }
        else if value.phase == .work { message = "\(value.exercise?.title ?? "Work"). Set \(value.setNumber). \(value.exercise?.repetitionDescription ?? "")" }
        else if value.remainingSeconds <= 15 { message = "Get ready. Fifteen seconds." }
        else { message = "Rest." + (value.upcomingExercise.map { " Next, " + $0.title } ?? "") }
        cue.play(rest: value.phase == .rest, message: value.voiceEnabled == true ? message : nil)
    }
}

private struct GuidedPrimaryStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.headline).frame(maxWidth: .infinity, minHeight: 54)
            .foregroundStyle(.white).background(GoofyTheme.ink.opacity(configuration.isPressed ? 0.75 : 1))
    }
}
private struct GuidedSecondaryStyle: ButtonStyle {
    var ink: Color
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.headline).frame(maxWidth: .infinity, minHeight: 54)
            .foregroundStyle(configuration.role == .destructive ? GoofyTheme.danger : ink)
            .background(.white.opacity(configuration.isPressed ? 0.8 : 0.4))
            .overlay(Rectangle().stroke(configuration.role == .destructive ? GoofyTheme.danger.opacity(0.7) : ink.opacity(0.6)))
    }
}

@MainActor private final class GuidedCuePlayer: ObservableObject {
    private var player: AVAudioPlayer?
    private let speech = AVSpeechSynthesizer()
    func stop() { player?.stop(); speech.stopSpeaking(at: .immediate) }
    func play(rest: Bool, message: String?) {
        do {
            try AVAudioSession.sharedInstance().setCategory(.ambient, mode: .default, options: [.mixWithOthers])
            if let message {
                speech.stopSpeaking(at: .immediate)
                speech.speak(AVSpeechUtterance(string: message))
                return
            }
            let rate = 22_050, count = 3_969
            var data = Data()
            func word<T: FixedWidthInteger>(_ value: T) { var little = value.littleEndian; withUnsafeBytes(of: &little) { data.append(contentsOf: $0) } }
            data.append(contentsOf: Array("RIFF".utf8)); word(UInt32(36 + count * 2)); data.append(contentsOf: Array("WAVEfmt ".utf8))
            word(UInt32(16)); word(UInt16(1)); word(UInt16(1)); word(UInt32(rate)); word(UInt32(rate * 2)); word(UInt16(2)); word(UInt16(16))
            data.append(contentsOf: Array("data".utf8)); word(UInt32(count * 2))
            for i in 0..<count {
                let envelope = min(1, Double(i) / 200) * min(1, Double(count - i) / 500)
                word(Int16(sin(Double(i) * 2 * .pi * (rest ? 390 : 660) / Double(rate)) * 2_000 * envelope))
            }
            player = try AVAudioPlayer(data: data); player?.play()
        } catch { /* Sound is optional. The visible timer remains authoritative. */ }
    }
}

private struct GuidedWave: Shape {
    var progress: Double
    var phase: Double
    var reduced: Bool
    var animatableData: Double { get { progress } set { progress = newValue } }
    func path(in rect: CGRect) -> Path {
        let y = rect.height * (1 - progress)
        let amplitude = reduced ? 0 : min(4, max(0, min(y, rect.height - y)))
        var path = Path()
        for step in 0...64 {
            let fraction = Double(step) / 64
            let point = CGPoint(x: rect.width * fraction, y: y + sin(fraction * 2 * .pi - phase) * amplitude)
            if step == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY)); path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY)); path.closeSubpath()
        return path
    }
}

import SwiftUI
import GoofyCore

func workoutDateLabel(_ date: Date, calendar: Calendar, template: String) -> String {
    let formatter = DateFormatter(); formatter.calendar = calendar; formatter.timeZone = calendar.timeZone
    formatter.setLocalizedDateFormatFromTemplate(template)
    return formatter.string(from: date)
}


struct WorkoutHeroView: View {
    @ObservedObject var model: GoofyModel
    var compact: Bool = false
    let onOpen: () -> Void
    var body: some View {
        let next = GoofyTrainingPlan.nextSession(state: model.state, now: model.now, calendar: model.calendar)
        Button(action: onOpen) {
            ZStack(alignment: .trailing) {
                Image(systemName: next.session.id == "boxing" ? "figure.boxing" : "figure.strengthtraining.traditional")
                    .font(.system(size: compact ? 155 : 170, weight: .regular))
                    .foregroundStyle(GoofyTheme.ink.opacity(0.065))
                    .rotationEffect(.degrees(-7)).offset(x: 28, y: 18)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("NEXT WORKOUT").font(.caption.weight(.semibold)).tracking(1.8).foregroundStyle(GoofyTheme.muted)
                        Spacer()
                        Image(systemName: "arrow.up.right").font(.subheadline)
                    }
                    Spacer(minLength: 4)
                    Text(next.session.title)
                        .font(.system(size: compact ? 32 : 36, weight: .medium, design: .serif))
                        .lineLimit(2).minimumScaleFactor(0.85).padding(.trailing, 20)
                    Text(next.session.summary).font(.subheadline).foregroundStyle(GoofyTheme.muted).lineLimit(2)
                        .padding(.trailing, 28)
                    Spacer(minLength: 4)
                    Text(next.isToday ? "Today · " + workoutDateLabel(next.date, calendar: model.calendar, template: "EEEEMMMd") : workoutDateLabel(next.date, calendar: model.calendar, template: "EEEEMMMd"))
                        .font(.caption.weight(.medium)).foregroundStyle(GoofyTheme.soft)
                }.padding(18)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(GoofyTheme.paper)
            .clipped()
            .overlay(Rectangle().stroke(GoofyTheme.line, lineWidth: 1))
            .foregroundStyle(GoofyTheme.ink)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .frame(minHeight: compact ? nil : 190)
        .accessibilityIdentifier("workoutHero")
    }
}

private struct WorkoutPlanTarget: Identifiable {
    let id = UUID()
    let original: WorkoutReceipt?
}
private struct WorkoutLogTarget: Identifiable {
    let id = UUID()
    let session: WorkoutSession
    let day: String
}
struct GoofyWorkoutView: View {
    @ObservedObject var model: GoofyModel
    let close: () -> Void
    @State private var selection: WorkoutLogTarget?
    @State private var planTarget: WorkoutPlanTarget?
    @State private var cancelling: WorkoutReceipt?
    private var todaySession: WorkoutSession { GoofyTrainingPlan.session(on: model.now, calendar: model.calendar) }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                WorkoutHeroView(model: model) {
                    let next = GoofyTrainingPlan.nextSession(state: model.state, now: model.now, calendar: model.calendar)
                    selection = WorkoutLogTarget(session: next.session, day: model.store?.dayKey(next.date) ?? GoofyStore.dayKey(next.date, calendar: model.calendar))
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text("Today's plan").font(.headline)
                    Text(todaySession.title).font(.title3.weight(.semibold))
                    Text(todaySession.summary).foregroundStyle(GoofyTheme.muted)
                    if GoofyTrainingPlan.completed(todaySession, day: model.today, state: model.state) {
                        Label("Logged today", systemImage: "checkmark.circle").foregroundStyle(GoofyTheme.success)
                    } else {
                        Button(todaySession.recovery ? "View recovery options" : "View and log workout") { selection = WorkoutLogTarget(session: todaySession, day: model.today) }
                            .buttonStyle(.bordered).accessibilityIdentifier("todayWorkout")
                    }
                    Text("Starting-volume template from the desktop plan. Your desktop week, loads and logs are not synced. Advance or adapt only after reviewing your own records.")
                        .font(.footnote).foregroundStyle(GoofyTheme.muted)
                }.paperCard()
                Button { planTarget = WorkoutPlanTarget(original: nil) } label: { Label("Plan a different workout", systemImage: "plus") }
                    .buttonStyle(.borderedProminent).accessibilityIdentifier("planWorkout")
                let plans = model.state.history.filter { item in
                    guard let receipt = item.workout else { return false }
                    return receipt.status == .planned && !GoofyTrainingPlan.completed(receipt.session, day: receipt.day, state: model.state)
                }.sorted { ($0.workout?.day ?? "") < ($1.workout?.day ?? "") }
                if !plans.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Your pending plans").font(.headline)
                        ForEach(plans) { item in
                            if let receipt = item.workout {
                                HStack(alignment: .center) {
                                    Button { selection = WorkoutLogTarget(session: receipt.session, day: receipt.day) } label: {
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text(receipt.session.title)
                                            Text(receipt.day).font(.caption.monospaced()).foregroundStyle(GoofyTheme.muted)
                                        }.frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
                                    }.buttonStyle(.plain)
                                    Menu {
                                        Button("Edit plan") { planTarget = WorkoutPlanTarget(original: receipt) }
                                        Button("Cancel plan", role: .destructive) { cancelling = receipt }
                                    } label: { Image(systemName: "ellipsis").frame(width: 44, height: 44) }
                                    .disabled(WorkoutTracking.hasProgress(state: model.state, session: receipt.session, day: receipt.day)
                                        || model.state.guidedWorkout.map { $0.session.id == receipt.session.id && $0.scheduledDay == receipt.day } == true)
                                    .accessibilityIdentifier("workoutPlanMenu-\(receipt.session.id)")
                                }
                            }
                        }
                        Text("Plans with tracked sets are kept intact. Review or log those sets before changing the plan.").font(.caption).foregroundStyle(GoofyTheme.muted)
                    }.paperCard()
                }
                VStack(alignment: .leading, spacing: 14) {
                    Text("The week ahead").font(.headline)
                    ForEach(0..<7, id: \.self) { offset in
                        if let date = model.calendar.date(byAdding: .day, value: offset, to: model.now) {
                            let session = GoofyTrainingPlan.session(on: date, calendar: model.calendar)
                            HStack(alignment: .top) {
                                Text(workoutDateLabel(date, calendar: model.calendar, template: "EEE")).frame(width: 42, alignment: .leading)
                                    .foregroundStyle(GoofyTheme.muted)
                                Text(session.title)
                                Spacer()
                                if session.recovery { Image(systemName: "leaf") }
                            }.font(.subheadline)
                        }
                    }
                    Text("Missed sessions stay on their day. No catch-up workout is added automatically.")
                        .font(.footnote).foregroundStyle(GoofyTheme.muted)
                }.paperCard()
                let logged = model.state.history.filter { $0.workout != nil }
                if !logged.isEmpty {
                    VStack(alignment: .leading, spacing: 14) {
                        Text("Local workout history").font(.headline)
                        ForEach(Array(logged.prefix(20))) { item in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(item.title).font(.subheadline.weight(.semibold))
                                Text(item.detail).font(.footnote).foregroundStyle(GoofyTheme.muted)
                            }
                        }
                    }.paperCard()
                }
            }.padding(20)
        }.safeAreaInset(edge: .top, spacing: 0) { WorkoutHeader(model: model, close: close) }
            .background(GoofyTheme.paper).toolbar(.hidden, for: .navigationBar)
        .sheet(item: $selection) { target in
            NavigationStack { WorkoutLogSheet(model: model, session: target.session, scheduledDay: target.day) }
        }
        .sheet(item: $planTarget) { target in NavigationStack { WorkoutPlanSheet(model: model, original: target.original) } }
        .confirmationDialog("Cancel this workout plan?", isPresented: Binding(get: { cancelling != nil }, set: { if !$0 { cancelling = nil } }), titleVisibility: .visible) {
            Button("Cancel plan", role: .destructive) {
                if let receipt = cancelling { model.perform { try $0.updateWorkoutPlan(originalSessionID: receipt.session.id, originalDay: receipt.day, replacement: nil) } }
                cancelling = nil
            }
            Button("Keep plan", role: .cancel) { cancelling = nil }
        }
    }
}

private struct WorkoutHeader: View {
    @ObservedObject var model: GoofyModel
    let close: () -> Void
    @AccessibilityFocusState private var titleFocused: Bool

    var body: some View {
        HStack(spacing: 8) {
            Button(action: close) { WeightActionLabel(title: "Body") }
                .buttonStyle(.plain).accessibilityIdentifier("bodyWorkoutsDone")
                .frame(maxWidth: .infinity, alignment: .leading)
            Text("Workouts").font(.headline).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity)
                .accessibilityAddTraits(.isHeader).accessibilityIdentifier("workoutsTitle")
                .accessibilityFocused($titleFocused)
            NavigationLink { AccessibleMuscleList(model: model).toolbar(.visible, for: .navigationBar) } label: {
                WeightActionLabel(title: "Muscles")
            }.buttonStyle(.plain).accessibilityIdentifier("muscleListLink")
                .frame(maxWidth: .infinity, alignment: .trailing)
        }.padding(.horizontal, 12).padding(.vertical, 8)
            .background(GoofyTheme.paper)
            .overlay(alignment: .bottom) { Rectangle().fill(GoofyTheme.line).frame(height: 1) }
            .onAppear { titleFocused = true }
    }
}

struct WorkoutLogSheet: View {
    @ObservedObject var model: GoofyModel
    let session: WorkoutSession
    var scheduledDay: String? = nil
    var completesRemainingExercises = false
    var onSaved: (() -> Void)? = nil
    @Environment(\.dismiss) private var dismiss
    @State private var minutes = ""
    @State private var effort = -1
    @State private var notes = ""
    @State private var markMuscles = false
    @State private var validation: String?
    private var reviewDay: String { scheduledDay ?? model.today }
    private var tracked: [WorkoutTrackedExercise]? {
        guard completesRemainingExercises || WorkoutTracking.hasProgress(state: model.state, session: session, day: reviewDay) else { return nil }
        return WorkoutTracking.summaries(state: model.state, session: session, day: reviewDay, completingAll: completesRemainingExercises)
    }
    var body: some View {
        Form {
            Section {
                Text(session.title).font(.title2.weight(.semibold))
                Text(session.summary)
                Text("This is a local starting template, not a recovery assessment. Adapt or rest if needed.").font(.footnote).foregroundStyle(GoofyTheme.muted)
            }
            if let tracked {
                Section(completesRemainingExercises ? "Proposed completion" : "Tracked exercises") {
                    ForEach(tracked, id: \.exerciseID) { row in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(session.exercises.first { $0.id == row.exerciseID }?.title ?? row.exerciseID).font(.subheadline.weight(.medium))
                            if let target = row.targetSets, let count = row.completedSets { Text("\(count) of \(target) sets tracked").font(.caption) }
                            else { Text(row.isComplete ? "Marked complete · no set count" : "Not marked complete · no set count").font(.caption) }
                        }.accessibilityElement(children: .combine).accessibilityIdentifier("reviewTracked-\(row.exerciseID)")
                    }
                    Text(completesRemainingExercises ? "Complete all is a draft. Confirm only what you did. Cancel leaves tracking unchanged." : "Counts reflect your set taps and completion actions. Reps and load are not measured.")
                        .font(.footnote).foregroundStyle(GoofyTheme.muted)
                }
            }
            if !session.exercises.isEmpty && tracked == nil {
                Section("Starting prescription") {
                    ForEach(session.exercises) { exercise in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(exercise.title).font(.headline)
                            Text(exercise.prescription).font(.subheadline).foregroundStyle(GoofyTheme.muted)
                        }.padding(.vertical, 3)
                    }
                    Text("Warm up for 5–8 minutes with easy movement and lighter rehearsal sets. For dumbbells, record kg per hand. Use appropriate safeties or a spotter for barbell pressing. Use a comfortable alternative when equipment or recovery does not fit.")
                        .font(.footnote).foregroundStyle(GoofyTheme.muted)
                }
            }
            Section("What you actually did · \(reviewDay)") {
                TextField("Minutes (optional)", text: $minutes).keyboardType(.numberPad).accessibilityIdentifier("workoutMinutes")
                Picker("Effort", selection: $effort) {
                    Text("Not recorded").tag(-1)
                    ForEach(0...10, id: \.self) { Text("\($0)/10").tag($0) }
                }
                Text("Notes, actual sets, reps, loads and how it felt").font(.caption).foregroundStyle(GoofyTheme.muted)
                TextEditor(text: $notes).frame(minHeight: 110).accessibilityIdentifier("workoutNotes")
                if !session.muscles.isEmpty {
                    Toggle("Also mark these muscles trained", isOn: $markMuscles)
                    if markMuscles { Text(session.muscles.map(\.label).joined(separator: ", ")).font(.caption).foregroundStyle(GoofyTheme.muted) }
                }
                Text("Only confirm muscles you actually trained. Nothing is marked automatically. Workout logs award no task points.")
                    .font(.footnote).foregroundStyle(GoofyTheme.muted)
            }
            if let validation { Section { Text(validation).foregroundStyle(GoofyTheme.danger) } }
            Section {
                if reviewDay > model.today { Text("Preview · Logging unlocks on \(reviewDay).").font(.footnote).foregroundStyle(GoofyTheme.muted) }
                Button("Confirm workout log") { save() }.accessibilityIdentifier("confirmWorkoutLog")
                    .disabled(reviewDay > model.today || GoofyTrainingPlan.completed(session, day: reviewDay, state: model.state))
            }
        }.navigationTitle("Review workout").navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
    }
    private func save() {
        let text = minutes.trimmingCharacters(in: .whitespacesAndNewlines)
        let duration = text.isEmpty ? nil : Int(text)
        guard notes.count <= 2_000 else { validation = "Keep workout notes within 2,000 characters. Your text has not been cut."; return }
        guard text.isEmpty || duration.map({ (1...1_440).contains($0) }) == true else { validation = "Enter minutes from 1 to 1,440."; return }
        guard duration != nil || !notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || tracked?.contains(where: \.hasRecordedWork) == true else { validation = "Record your actual time or a note about what you did."; return }
        let now = Date()
        let today = model.store?.dayKey(now) ?? GoofyStore.dayKey(now, calendar: model.calendar)
        guard reviewDay <= today else { validation = "This workout is scheduled for a future day."; return }
        let receipt = WorkoutReceipt(session: session, day: scheduledDay ?? today, status: .completed, minutes: duration, effort: effort < 0 ? nil : effort, notes: notes, marksMusclesTrained: markMuscles, trackedExercises: tracked)
        if model.perform({ try $0.recordWorkout(receipt, completeRemainingExercises: completesRemainingExercises, now: now) }) { onSaved?(); dismiss() }
    }
}

private struct WorkoutPlanSheet: View {
    @ObservedObject var model: GoofyModel
    let original: WorkoutReceipt?
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var date = Date()
    @State private var movements = ""
    @State private var notes = ""
    @State private var template = "Custom"
    @State private var validation: String?
    @State private var loaded = false
    var body: some View {
        Form {
            Section("Your local plan") {
                Picker("Starting point", selection: $template) {
                    Text("Custom").tag("Custom")
                    Text("Workout A").tag("Workout A")
                    Text("Workout B").tag("Workout B")
                }.pickerStyle(.segmented).accessibilityIdentifier("workoutTemplate")
                .onChange(of: template) { value in if value != "Custom" && original == nil { title = value } }
                TextField("Workout title", text: $title).accessibilityIdentifier("workoutPlanTitle")
                DatePicker("Day", selection: $date, in: Date()..., displayedComponents: .date)
                if template == "Custom" {
                    Text("Exercises or steps (optional), one per line").font(.caption)
                    TextEditor(text: $movements).frame(minHeight: 100).accessibilityIdentifier("workoutPlanExercises")
                } else {
                    Text("Desktop starting-week exercises and prescriptions. Review and adapt before training.").font(.footnote).foregroundStyle(GoofyTheme.muted)
                }
                TextField("Plan note (optional)", text: $notes, axis: .vertical)
                Text("Planning does not mark anything completed or change points. Record your actual workout separately.").font(.footnote).foregroundStyle(GoofyTheme.muted)
            }
            if let validation { Section { Text(validation).foregroundStyle(GoofyTheme.danger) } }
            Button(original == nil ? "Confirm plan" : "Save changes") { savePlan() }
                .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty).accessibilityIdentifier("confirmWorkoutPlan")
        }.navigationTitle(original == nil ? "Plan a workout" : "Edit workout plan").navigationBarTitleDisplayMode(.inline)
        .environment(\.calendar, model.calendar).environment(\.timeZone, model.calendar.timeZone)
        .onAppear {
            guard !loaded else { return }; loaded = true
            if let original {
                title = original.session.title; notes = original.session.summary
                template = original.session.exercises == GoofyTrainingPlan.workoutA.exercises ? "Workout A" : original.session.exercises == GoofyTrainingPlan.workoutB.exercises ? "Workout B" : "Custom"
                movements = original.session.exercises.map(\.title).joined(separator: "\n")
                if let saved = GoofyTrainingPlan.date(forDay: original.day, calendar: model.calendar) { date = saved }
            }
        }
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
    }
    private func savePlan() {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let lines = movements.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        guard !cleanTitle.isEmpty, cleanTitle.count <= 160 else { validation = "Use a workout title of 1–160 characters."; return }
        guard notes.count <= 2_000 else { validation = "Keep the plan note within 2,000 characters. Your text has not been cut."; return }
        let base = template == "Workout A" ? GoofyTrainingPlan.workoutA : template == "Workout B" ? GoofyTrainingPlan.workoutB : nil
        guard base != nil || (lines.count <= 30 && lines.allSatisfy { $0.count <= 160 }) else {
            validation = "Use up to 30 exercises, each within 160 characters. Your text has not been cut."; return
        }
        var remainingOriginalExercises = original?.session.exercises ?? []
        let customExercises = lines.enumerated().map { index, text in
            if let position = remainingOriginalExercises.firstIndex(where: { $0.title == text }) {
                return remainingOriginalExercises.remove(at: position)
            }
            return WorkoutExercise(id: original == nil ? "custom-\(index)" : "custom-\(UUID().uuidString)", title: text, prescription: "Your planned movement")
        }
        let identifier = base?.id ?? (original?.session.id.hasPrefix("custom-") == true ? original!.session.id : "custom-\(UUID().uuidString)")
        let session = WorkoutSession(id: identifier, title: cleanTitle, summary: notes.isEmpty ? (base?.summary ?? "") : notes,
            exercises: base?.exercises ?? customExercises, muscles: base?.muscles ?? [])
        let day = model.store?.dayKey(date) ?? GoofyStore.dayKey(date, calendar: model.calendar)
        let receipt = WorkoutReceipt(session: session, day: day, status: .planned)
        let duplicate = model.state.history.contains { item in
            guard let saved = item.workout, saved.day == day,
                  !(original.map { $0.day == saved.day && $0.session.id == saved.session.id && saved.status == .planned } ?? false) else { return false }
            return saved.session.id == session.id || (saved.session.title == session.title && saved.session.exercises.map(\.title) == session.exercises.map(\.title))
        }
        guard !duplicate else { validation = "This workout is already planned or logged for that day. Edit the existing plan instead."; return }
        let saved = model.perform { store in
            if let original { try store.updateWorkoutPlan(originalSessionID: original.session.id, originalDay: original.day, replacement: receipt) }
            else { try store.recordWorkout(receipt) }
        }
        if saved { dismiss() }
    }

}

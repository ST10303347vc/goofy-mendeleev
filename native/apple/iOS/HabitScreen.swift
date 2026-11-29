import SwiftUI
import LimitBreakCore

@MainActor
final class HabitScreenModel: ObservableObject {
    @Published private(set) var habits: [OfflineHabit] = []
    @Published private(set) var earnedXP = 0
    @Published private(set) var loadError: String?
    @Published var actionError: String?
    private var store: OfflineHabitStore?

    init() { load() }

    func load() {
        do {
            let directory = try FileManager.default.url(for: .applicationSupportDirectory,
                in: .userDomainMask, appropriateFor: nil, create: true)
                .appendingPathComponent("LimitBreakNativePreview", isDirectory: true)
            store = try OfflineHabitStore(fileURL: directory.appendingPathComponent("habits-v1.json"))
            loadError = nil
            refresh()
        } catch { store = nil; loadError = error.localizedDescription }
    }

    func create(title: String, difficulty: Int) -> Bool {
        guard let store else { return false }
        do { try store.create(title: title, difficulty: difficulty); refresh(); return true }
        catch { actionError = error.localizedDescription; return false }
    }

    func checkIn(_ habit: OfflineHabit) {
        guard let store else { return }
        do { try store.checkIn(id: habit.id); refresh() }
        catch { actionError = error.localizedDescription }
    }

    private func refresh() {
        habits = store?.habits ?? []
        earnedXP = store?.earnedXP ?? 0
    }
}

@MainActor
struct HabitScreen: View {
    @ObservedObject var model: HabitScreenModel
    @Environment(\.scenePhase) private var scenePhase
    @State private var showingCreate = false
    @State private var refreshedAt = Date()

    var body: some View {
        NavigationStack {
            Group {
                if let error = model.loadError {
                    VStack(spacing: 20) {
                        Text("Habits could not be opened").font(.title2)
                        Text(error)
                        Text("Your saved file has been kept. Tasks are available in their own tab.")
                        Button("Retry", action: model.load).buttonStyle(.borderedProminent)
                    }.padding()
                } else {
                    // Re-evaluate day-based actions while open and after foregrounding.
                    TimelineView(.periodic(from: refreshedAt, by: 30)) { context in
                        habitList(now: context.date)
                    }
                }
            }
            .navigationTitle("Daily habits")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button { showingCreate = true } label: { Label("Add habit", systemImage: "plus") }
                        .disabled(model.loadError != nil)
                        .accessibilityIdentifier("addHabit")
                }
            }
            .sheet(isPresented: $showingCreate) { CreateHabitScreen(model: model) }
            .onChange(of: scenePhase) { phase in
                if phase == .active { refreshedAt = Date() }
            }
            .alert("Could not save changes", isPresented: Binding(
                get: { !showingCreate && model.actionError != nil },
                set: { if !$0 { model.actionError = nil } }
            )) { Button("OK") { model.actionError = nil } }
            message: { Text(model.actionError ?? "Please try again.") }
        }
    }

    private func habitList(now: Date) -> some View {
        List {
            Section {
                Text("\(model.earnedXP) habit XP earned").font(.title2.bold())
                    .accessibilityIdentifier("habitEarnedXP")
                Text("One check-in per UTC day. The day resets at 00:00 UTC.")
                    .font(.subheadline).foregroundStyle(.secondary)
                Text("Local preview XP is separate from pillar and global progression.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            if model.habits.isEmpty {
                Section {
                    Text("Build a daily rhythm").font(.headline)
                    Text("Create a habit and check in each day to build a streak.")
                    Button("Create your first habit") { showingCreate = true }
                }
            }
            ForEach(model.habits) { habit in
                Section {
                    Text(habit.title).font(.headline)
                    Text("Difficulty \(habit.difficulty) · \(habit.baseXP) base XP")
                        .font(.subheadline).foregroundStyle(.secondary)
                    if habit.checkedIn(on: now) {
                        Label("Checked in today · \(habit.streak)-day streak", systemImage: "checkmark.circle.fill")
                        Text("\(habit.checkIns.last?.earnedXP ?? 0) XP earned today")
                            .font(.subheadline)
                    } else {
                        Text("Next check-in: day \(habit.nextStreak(on: now)) · \(HabitRules.reward(difficulty: habit.difficulty, streak: habit.nextStreak(on: now))) XP")
                            .font(.subheadline)
                        Button("Check in") { model.checkIn(habit) }
                            .buttonStyle(.bordered).frame(minHeight: 44)
                            .accessibilityLabel("Check in for \(habit.title)")
                    }
                }
            }
        }
    }
}

@MainActor
private struct CreateHabitScreen: View {
    @ObservedObject var model: HabitScreenModel
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var difficulty = 5

    var body: some View {
        NavigationStack {
            Form {
                Section("Habit") {
                    TextField("Habit title", text: $title, axis: .vertical)
                        .accessibilityIdentifier("habitTitle")
                    Stepper("Difficulty: \(difficulty)", value: $difficulty, in: 1...10)
                        .accessibilityIdentifier("habitDifficulty")
                    Text("First check-in: \(TaskXP.reward(difficulty: difficulty)) habit XP.")
                }
                Section {
                    Text("Consecutive UTC days add 35% of base XP to the multiplier each day. Missing a day restarts your streak at 1 on the next check-in.")
                    Text("Saved offline in this preview. Existing Tasks and Challenge habits are not imported.")
                }.font(.footnote)
            }
            .navigationTitle("New habit")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        if model.create(title: title, difficulty: difficulty) { dismiss() }
                    }
                    .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityIdentifier("saveHabit")
                }
            }
            .alert("Could not save habit", isPresented: Binding(
                get: { model.actionError != nil }, set: { if !$0 { model.actionError = nil } }
            )) { Button("OK") { model.actionError = nil } }
            message: { Text(model.actionError ?? "Please try again.") }
        }
    }
}

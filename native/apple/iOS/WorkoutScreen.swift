import SwiftUI
import LimitBreakCore

@MainActor
final class WorkoutScreenModel: ObservableObject {
    @Published private(set) var workouts: [OfflineWorkout] = []
    @Published private(set) var sessions: [OfflineWorkoutSession] = []
    @Published private(set) var activeSession: OfflineWorkoutSession?
    @Published private(set) var loadError: String?
    @Published var actionError: String?
    private var store: OfflineWorkoutStore?

    init() { load() }
    func load() {
        do {
            let directory = try FileManager.default.url(for: .applicationSupportDirectory,
                in: .userDomainMask, appropriateFor: nil, create: true)
                .appendingPathComponent("LimitBreakNativePreview", isDirectory: true)
            store = try OfflineWorkoutStore(fileURL: directory.appendingPathComponent("workouts-v1.json"))
            loadError = nil; refresh()
        } catch { store = nil; loadError = error.localizedDescription }
    }
    @discardableResult
    func save(id: UUID?, name: String, exercises: [WorkoutExercise]) -> Bool {
        perform { try $0.saveWorkout(id: id, name: name, exercises: exercises) }
    }
    func start(_ workout: OfflineWorkout) { perform { try $0.start(workoutID: workout.id) } }
    func complete(_ session: OfflineWorkoutSession, exercise: WorkoutExercise, setNumber: Int) {
        perform { try $0.completeSet(sessionID: session.id, exerciseID: exercise.id, setNumber: setNumber) }
    }
    func finish(_ session: OfflineWorkoutSession) { perform { try $0.finish(sessionID: session.id) } }
    func discard(_ session: OfflineWorkoutSession) { perform { try $0.discardSession(id: session.id) } }
    @discardableResult
    private func perform<T>(_ operation: (OfflineWorkoutStore) throws -> T) -> Bool {
        guard let store else { return false }
        do { _ = try operation(store); refresh(); return true }
        catch { actionError = error.localizedDescription; return false }
    }
    private func refresh() {
        workouts = store?.workouts ?? []; sessions = store?.sessions ?? []
        activeSession = store?.activeSession
    }
}

@MainActor
struct WorkoutScreen: View {
    @StateObject private var model = WorkoutScreenModel()
    @State private var showingBuilder = false
    @State private var editingWorkout: OfflineWorkout?
    @State private var confirmingDiscard = false

    var body: some View {
        NavigationStack {
            Group {
                if let error = model.loadError {
                    VStack(spacing: 20) {
                        Text("Workouts could not be opened").font(.title2)
                        Text(error)
                        Button("Retry", action: model.load).buttonStyle(.borderedProminent)
                    }.padding()
                } else { workoutList }
            }
            .navigationTitle("Workouts")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button { editingWorkout = nil; showingBuilder = true } label: {
                        Label("New workout", systemImage: "plus")
                    }.disabled(model.loadError != nil).accessibilityIdentifier("addWorkout")
                }
            }
            .sheet(isPresented: $showingBuilder) {
                WorkoutBuilderScreen(model: model, workout: editingWorkout)
            }
            .alert("Could not save changes", isPresented: Binding(
                get: { !showingBuilder && model.actionError != nil },
                set: { if !$0 { model.actionError = nil } }
            )) { Button("OK") { model.actionError = nil } }
            message: { Text(model.actionError ?? "Please try again.") }
            .confirmationDialog("Discard this session and its completed sets?", isPresented: $confirmingDiscard, titleVisibility: .visible) {
                Button("Discard session", role: .destructive) {
                    if let session = model.activeSession { model.discard(session) }
                }
            }
        }
    }

    private var workoutList: some View {
        List {
            Section {
                Text("Build routines, record each set, and save completed sessions offline.")
                Text("Preview only. Workout XP, guided timers, exercise library, and import from existing apps are not included.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            if let session = model.activeSession {
                Section("Current session: \(session.workoutName)") {
                    Text("Started \(session.startedAt.formatted(date: .abbreviated, time: .shortened))")
                        .font(.subheadline).foregroundStyle(.secondary)
                    Text("Progress is saved after every set. Routine edits apply to future sessions.")
                        .font(.footnote)
                    ForEach(Array(session.exercises.enumerated()), id: \.element.id) { index, exercise in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(exercise.name).font(.headline)
                            Text("\(session.completedSets[index]) of \(exercise.sets) sets complete · \(exercise.reps) reps per set")
                            if session.completedSets[index] < exercise.sets {
                                Button("Complete set \(session.completedSets[index] + 1)") {
                                    model.complete(session, exercise: exercise, setNumber: session.completedSets[index] + 1)
                                }.frame(minHeight: 44)
                                .accessibilityLabel("Complete set \(session.completedSets[index] + 1) of \(exercise.name)")
                            } else { Label("All sets complete", systemImage: "checkmark.circle") }
                        }.padding(.vertical, 4)
                    }
                    Button("Save completed session") { model.finish(session) }
                        .disabled(!session.isReadyToFinish).accessibilityIdentifier("finishWorkout")
                    Button("Discard session", role: .destructive) { confirmingDiscard = true }
                }
            }
            Section("Your routines") {
                if model.workouts.isEmpty { Text("Tap + to build your first workout.") }
                ForEach(model.workouts) { workout in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(workout.name).font(.headline)
                        ForEach(workout.exercises) { exercise in
                            Text("\(exercise.name): \(exercise.sets) × \(exercise.reps)").font(.subheadline)
                        }
                        Button("Edit routine") { editingWorkout = workout; showingBuilder = true }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Edit \(workout.name)")
                        Button("Start session") { model.start(workout) }
                            .buttonStyle(.borderless)
                            .disabled(model.activeSession != nil)
                            .accessibilityLabel("Start \(workout.name)")
                    }.padding(.vertical, 4)
                }
            }
            Section("Completed sessions") {
                if model.sessions.isEmpty { Text("Completed sessions will appear here.") }
                ForEach(model.sessions) { session in
                    DisclosureGroup {
                        Text("Started \(session.startedAt.formatted(date: .abbreviated, time: .shortened))")
                        ForEach(session.exercises) { exercise in
                            Text("\(exercise.name): \(exercise.sets) × \(exercise.reps)")
                        }
                    } label: {
                        VStack(alignment: .leading) {
                            Text(session.workoutName).font(.headline)
                            if let date = session.completedAt {
                                Text(date.formatted(date: .abbreviated, time: .shortened)).font(.subheadline)
                            }
                        }
                    }
                }
            }
        }
    }
}

@MainActor
private struct WorkoutBuilderScreen: View {
    @ObservedObject var model: WorkoutScreenModel
    let workout: OfflineWorkout?
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var exercises: [WorkoutExercise]

    init(model: WorkoutScreenModel, workout: OfflineWorkout?) {
        self.model = model; self.workout = workout
        _name = State(initialValue: workout?.name ?? "")
        _exercises = State(initialValue: workout?.exercises ?? [])
    }
    private var canSave: Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return !trimmed.isEmpty && trimmed.count <= 100 && !exercises.isEmpty && exercises.allSatisfy {
            let title = $0.name.trimmingCharacters(in: .whitespacesAndNewlines)
            return !title.isEmpty && title.count <= 100
        }
    }
    var body: some View {
        NavigationStack {
            Form {
                Section("Routine") {
                    TextField("Workout name", text: $name, axis: .vertical).accessibilityIdentifier("workoutName")
                    Text("Names can have up to 100 characters.").font(.footnote).foregroundStyle(.secondary)
                }
                Section("Exercises in order") {
                    ForEach($exercises) { $exercise in
                        VStack(alignment: .leading, spacing: 8) {
                            TextField("Exercise name", text: $exercise.name, axis: .vertical)
                                .accessibilityLabel("Exercise name")
                            Stepper("Sets: \(exercise.sets)", value: $exercise.sets, in: 1...10)
                            Stepper("Reps per set: \(exercise.reps)", value: $exercise.reps, in: 1...100)
                        }.padding(.vertical, 4)
                    }
                    .onDelete { exercises.remove(atOffsets: $0) }
                    .onMove { exercises.move(fromOffsets: $0, toOffset: $1) }
                    Button("Add exercise") { exercises.append(WorkoutExercise(name: "")) }
                        .disabled(exercises.count >= 50).accessibilityIdentifier("addExercise")
                }
                Section {
                    Text("Use Edit to reorder or remove exercises. Save up to 50 exercises. Existing sessions keep their original routine details.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle(workout == nil ? "New workout" : "Edit workout")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .primaryAction) { EditButton() }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        if model.save(id: workout?.id, name: name, exercises: exercises) { dismiss() }
                    }.disabled(!canSave).accessibilityIdentifier("saveWorkout")
                }
            }
            .alert("Could not save workout", isPresented: Binding(
                get: { model.actionError != nil }, set: { if !$0 { model.actionError = nil } }
            )) { Button("OK") { model.actionError = nil } }
            message: { Text(model.actionError ?? "Please try again.") }
        }
    }
}

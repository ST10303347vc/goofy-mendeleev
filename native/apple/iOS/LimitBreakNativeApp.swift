import SwiftUI
import LimitBreakCore

@main
@MainActor
struct LimitBreakNativeApp: App {
    @StateObject private var model = TaskScreenModel()
    @StateObject private var habits = HabitScreenModel()

    var body: some Scene {
        WindowGroup {
            TabView {
                TaskScreen(model: model).tabItem { Label("Tasks", systemImage: "checklist") }
                HabitScreen(model: habits).tabItem { Label("Habits", systemImage: "repeat") }
                WorkoutScreen().tabItem { Label("Workouts", systemImage: "figure.strengthtraining.traditional") }
                ChallengeScreen().tabItem { Label("Challenge", systemImage: "flag.checkered") }
            }
        }
    }
}

@MainActor
final class TaskScreenModel: ObservableObject {
    @Published private(set) var tasks: [OfflineTask] = []
    @Published private(set) var earnedXP = 0
    @Published private(set) var loadError: String?
    @Published var actionError: String?
    private var store: OfflineTaskStore?

    init() { load() }

    func load() {
        do {
            let directory = try FileManager.default.url(for: .applicationSupportDirectory,
                in: .userDomainMask, appropriateFor: nil, create: true)
                .appendingPathComponent("LimitBreakNativePreview", isDirectory: true)
            store = try OfflineTaskStore(fileURL: directory.appendingPathComponent("tasks-v1.json"))
            loadError = nil
            refresh()
        } catch {
            store = nil
            loadError = error.localizedDescription
        }
    }

    func create(title: String, difficulty: Int) -> Bool {
        guard let store else { return false }
        do {
            try store.create(title: title, difficulty: difficulty)
            refresh()
            return true
        } catch { actionError = error.localizedDescription; return false }
    }

    func complete(_ task: OfflineTask) {
        guard let store else { return }
        do { try store.complete(id: task.id); refresh() }
        catch { actionError = error.localizedDescription }
    }

    func reopen(_ task: OfflineTask) {
        guard let store else { return }
        do { try store.reopen(id: task.id); refresh() }
        catch { actionError = error.localizedDescription }
    }

    func update(_ task: OfflineTask, title: String, difficulty: Int) -> Bool {
        guard let store else { return false }
        do { try store.update(id: task.id, title: title, difficulty: difficulty); refresh(); return true }
        catch { actionError = error.localizedDescription; return false }
    }

    func delete(_ task: OfflineTask) {
        guard let store else { return }
        do { try store.delete(id: task.id); refresh() }
        catch { actionError = error.localizedDescription }
    }

    private func refresh() {
        tasks = store?.tasks ?? []
        earnedXP = store?.earnedXP ?? 0
    }
}

struct TaskScreen: View {
    @ObservedObject var model: TaskScreenModel
    @State private var showingCreate = false
    @State private var editingTask: OfflineTask?
    @State private var deletingTask: OfflineTask?

    var body: some View {
        NavigationStack {
            Group {
                if let error = model.loadError {
                    VStack(spacing: 20) {
                        Text("Tasks could not be opened").font(.title2)
                        Text(error)
                        Text("Your saved file has been kept. You can retry opening it.")
                        Button("Retry", action: model.load).buttonStyle(.borderedProminent)
                    }.padding()
                } else {
                    List {
                        Section {
                            Text("\(model.earnedXP) task XP earned").font(.title2.bold())
                                .accessibilityIdentifier("earnedXP")
                            Text("Native preview · Saved on this device")
                                .font(.subheadline).foregroundStyle(.secondary)
                            Text("Task XP is separate from pillar and global progression.")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                        if model.tasks.isEmpty {
                            Section {
                                Text("Your next step starts here").font(.headline)
                                Text("Add a task, choose its difficulty, and complete it to earn task XP.")
                                Button("Create your first task") { showingCreate = true }
                                    .accessibilityIdentifier("createFirstTask")
                            }
                        }
                        taskSection("To do", completed: false)
                        taskSection("Completed", completed: true)
                    }
                }
            }
            .navigationTitle("Limit Break")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button { showingCreate = true } label: { Label("Add task", systemImage: "plus") }
                        .disabled(model.loadError != nil)
                        .accessibilityIdentifier("addTask")
                }
            }
            .sheet(isPresented: $showingCreate) { CreateTaskScreen(model: model) }
            .sheet(item: $editingTask) { task in EditTaskScreen(model: model, task: task) }
            .confirmationDialog("Delete this task?", isPresented: Binding(
                get: { deletingTask != nil }, set: { if !$0 { deletingTask = nil } }
            ), titleVisibility: .visible, presenting: deletingTask) { task in
                Button("Delete \(task.title)", role: .destructive) { model.delete(task); deletingTask = nil }
                Button("Cancel", role: .cancel) { deletingTask = nil }
            } message: { _ in Text("This removes the task from this device.") }
            .alert("Could not save changes", isPresented: Binding(
                get: { !showingCreate && editingTask == nil && model.actionError != nil }, set: { if !$0 { model.actionError = nil } }
            )) { Button("OK") { model.actionError = nil } }
            message: { Text(model.actionError ?? "Please try again.") }
        }
    }

    @ViewBuilder
    private func taskSection(_ title: String, completed: Bool) -> some View {
        let tasks = model.tasks.filter { ($0.completedAt != nil) == completed }
        if !tasks.isEmpty {
            Section(title) {
                ForEach(tasks) { task in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(task.title).font(.headline)
                        Text("Difficulty \(task.difficulty) · \(task.rewardXP) XP")
                            .font(.subheadline).foregroundStyle(.secondary)
                        if let date = task.completedAt {
                            Label("Completed \(date.formatted(date: .abbreviated, time: .shortened))",
                                  systemImage: "checkmark.circle.fill")
                                .font(.subheadline)
                            Button("Reopen task") { model.reopen(task) }
                                .buttonStyle(.bordered).frame(minHeight: 44)
                                .accessibilityLabel("Reopen \(task.title) and remove its earned task XP")
                        } else {
                            Button("Complete task") { model.complete(task) }
                                .buttonStyle(.bordered).frame(minHeight: 44)
                                .accessibilityLabel("Complete \(task.title), earn \(task.rewardXP) XP")
                            HStack {
                                Button("Edit") { editingTask = task }
                                    .accessibilityLabel("Edit \(task.title)")
                                Button("Delete", role: .destructive) { deletingTask = task }
                                    .accessibilityLabel("Delete \(task.title)")
                            }.buttonStyle(.borderless)
                        }
                    }.padding(.vertical, 4)
                }
            }
        }
    }
}

struct EditTaskScreen: View {
    @ObservedObject var model: TaskScreenModel
    @Environment(\.dismiss) private var dismiss
    let task: OfflineTask
    @State private var title: String
    @State private var difficulty: Int

    init(model: TaskScreenModel, task: OfflineTask) {
        self.model = model
        self.task = task
        _title = State(initialValue: task.title)
        _difficulty = State(initialValue: task.difficulty)
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField("Task title", text: $title, axis: .vertical)
                Stepper("Difficulty: \(difficulty)", value: $difficulty, in: 1...10)
                Text("Completing this task earns \(TaskXP.reward(difficulty: difficulty)) task XP.")
            }
            .navigationTitle("Edit task")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        if model.update(task, title: title, difficulty: difficulty) { dismiss() }
                    }.disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .alert("Could not save task", isPresented: Binding(
                get: { model.actionError != nil }, set: { if !$0 { model.actionError = nil } }
            )) { Button("OK") { model.actionError = nil } }
            message: { Text(model.actionError ?? "Please try again.") }
        }
    }
}

struct CreateTaskScreen: View {
    @ObservedObject var model: TaskScreenModel
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var difficulty = 5

    var body: some View {
        NavigationStack {
            Form {
                Section("Task") {
                    TextField("Task title", text: $title, axis: .vertical)
                        .accessibilityIdentifier("taskTitle")
                    Stepper("Difficulty: \(difficulty)", value: $difficulty, in: 1...10)
                        .accessibilityIdentifier("taskDifficulty")
                    Text("Completing this task earns \(TaskXP.reward(difficulty: difficulty)) task XP.")
                }
                Section {
                    Text("This preview stores tasks offline in its own app container. Existing Tasks and Challenge data are not imported.")
                        .font(.footnote)
                }
            }
            .navigationTitle("New task")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        if model.create(title: title, difficulty: difficulty) { dismiss() }
                    }
                    .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityIdentifier("saveTask")
                }
            }
            .alert("Could not save task", isPresented: Binding(
                get: { model.actionError != nil }, set: { if !$0 { model.actionError = nil } }
            )) { Button("OK") { model.actionError = nil } }
            message: { Text(model.actionError ?? "Please try again.") }
        }
    }
}

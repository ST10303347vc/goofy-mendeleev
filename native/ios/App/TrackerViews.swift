import SwiftUI
import GoofyCore

struct TodayScreen: View {
    @ObservedObject var model: GoofyModel
    @State private var addingTask = false
    @State private var addingHabit = false
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 7) {
                        Text(model.now, format: .dateTime.weekday(.wide).day().month(.abbreviated)).font(.caption.monospaced()).foregroundStyle(.secondary)
                        Text("Today.").font(.system(.largeTitle, design: .serif))
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 3) {
                        Text("\(model.state.points)").font(.system(.largeTitle, design: .monospaced)).foregroundStyle(GoofyTheme.indigo)
                        Text("POINTS").font(.caption2.monospaced()).foregroundStyle(.secondary)
                    }.accessibilityElement(children: .ignore).accessibilityLabel("\(model.state.points) \(model.state.points == 1 ? "point" : "points")").accessibilityIdentifier("pointBalance")
                }
                let priority = model.children().filter { $0.priority && !$0.completed }
                let next = priority.isEmpty ? model.children().filter { !$0.completed } : priority
                HStack { Text(priority.isEmpty ? "Next up" : "Priority").font(.headline); Spacer(); Button("Add task") { addingTask = true }.font(.subheadline) }
                if next.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(model.state.tasks.isEmpty ? "A clear page." : "Your task list is clear.").font(.title3)
                        Text("Add something you want to move forward today.").font(.subheadline).foregroundStyle(.secondary)
                    }.paperCard()
                } else {
                    VStack(spacing: 0) { ForEach(Array(next.prefix(4))) { task in TaskRow(model: model, task: task); if task.id != next.prefix(4).last?.id { Divider() } } }.paperCard()
                }
                WaterCard(model: model)
                HStack { Text("Build habits").font(.headline); Spacer(); NavigationLink("Manage") { HabitsScreen(model: model) }.font(.subheadline) }
                if model.state.habits.isEmpty {
                    Button { addingHabit = true } label: { Label("Add a daily habit", systemImage: "plus").frame(maxWidth: .infinity, alignment: .leading).paperCard() }
                } else {
                    VStack(spacing: 12) { ForEach(model.state.habits) { habit in HabitRow(model: model, habit: habit) } }.paperCard()
                }
                NavigationLink { ReflectionEditor(model: model) } label: {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack { Text("Daily reflection").font(.headline); Spacer(); Image(systemName: "arrow.up.right") }
                        Text(model.state.reflections[model.today].flatMap { $0.isEmpty ? nil : $0 } ?? "What moved forward today?")
                            .font(.subheadline).foregroundStyle(.secondary).lineLimit(3)
                    }.foregroundStyle(.primary).paperCard()
                }.accessibilityIdentifier("dailyReflectionLink")
                Text("Manual entries on this iPhone · Local calendar days").font(.caption).foregroundStyle(.secondary)
            }.padding(22)
        }
        .background(GoofyTheme.paper).navigationTitle("Goofy").navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .primaryAction) { NavigationLink { AboutScreen(model: model) } label: { Image(systemName: "info.circle") }.accessibilityLabel("About Goofy and data") } }
        .sheet(isPresented: $addingTask) { TaskEditor(model: model) }
        .sheet(isPresented: $addingHabit) { HabitEditor(model: model) }
    }
}

struct WaterCard: View {
    @ObservedObject var model: GoofyModel
    private var amount: Int { model.state.waterML[model.today] ?? 0 }
    private var tier: String { amount >= 4_500 ? "Best" : amount >= 3_000 ? "Better" : amount >= 1_500 ? "Minimum" : "No tier yet" }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("Water", systemImage: "drop").font(.headline)
                Spacer()
                Text(tier).font(.caption.monospaced()).foregroundStyle(.secondary)
            }
            HStack(alignment: .firstTextBaseline) {
                Text("\(amount)").font(.system(.largeTitle, design: .monospaced))
                Text("ml logged today").font(.subheadline).foregroundStyle(.secondary)
            }
            ProgressView(value: Double(amount >= 4_500 ? 1_500 : amount % 1_500), total: 1_500).tint(GoofyTheme.indigo)
            Button { model.perform { try $0.logWater() } } label: {
                Label(amount >= 4_500 ? "Best tier logged" : "Log 150 ml", systemImage: amount >= 4_500 ? "checkmark" : "plus")
                    .font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 44)
            }.buttonStyle(.bordered).disabled(amount >= 4_500).accessibilityIdentifier("logWaterButton")
            Text("Tracker tiers: 1,500 / 3,000 / 4,500 ml. Each full 1,500 ml bottle earns 1 point.").font(.caption).foregroundStyle(.secondary)
        }.paperCard()
    }
}

struct TaskRow: View {
    @ObservedObject var model: GoofyModel
    let task: TrackerTask
    var body: some View {
        HStack(spacing: 10) {
            Button { model.perform { try $0.setCompleted(id: task.id, completed: !task.completed) } } label: {
                Image(systemName: task.completed ? "checkmark.circle.fill" : "circle").font(.title2).frame(width: 44, height: 44)
            }.buttonStyle(.plain).foregroundStyle(task.completed ? .secondary : GoofyTheme.indigo)
                .accessibilityLabel(task.completed ? "Reopen \(task.title) and its steps" : "Complete \(task.title) and its steps")
            NavigationLink { TaskDetail(model: model, id: task.id) } label: {
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text(task.title).font(.subheadline.weight(.medium)).strikethrough(task.completed)
                        if task.priority { Image(systemName: "flag.fill").font(.caption).foregroundStyle(GoofyTheme.indigo).accessibilityLabel("Priority") }
                    }
                    if !model.children(task.id).isEmpty {
                        ProgressView(value: Double(model.progress(task)), total: 100).tint(GoofyTheme.indigo)
                        Text("\(model.children(task.id).filter(\.completed).count)/\(model.children(task.id).count) steps · \(model.progress(task))%")
                            .font(.caption).foregroundStyle(.secondary)
                    } else if task.repeatInterval != .never { Text("Repeats \(task.repeatInterval.rawValue)").font(.caption).foregroundStyle(.secondary) }
                }.frame(maxWidth: .infinity, alignment: .leading).foregroundStyle(.primary)
            }.buttonStyle(.plain)
            Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.tertiary).accessibilityHidden(true)
        }.padding(.vertical, 5)
    }
}

struct TasksScreen: View {
    @ObservedObject var model: GoofyModel
    @State private var search = ""
    @State private var filter = 0
    @State private var adding = false
    @State private var deleting: TrackerTask?
    private func matches(_ task: TrackerTask) -> Bool {
        search.isEmpty || task.title.localizedCaseInsensitiveContains(search) || task.notes.localizedCaseInsensitiveContains(search) || model.children(task.id).contains(where: matches)
    }
    private var tasks: [TrackerTask] { model.children().filter { (filter == 2 || $0.completed == (filter == 1)) && matches($0) }.sorted { $0.priority && !$1.priority } }
    var body: some View {
        List {
            Picker("Show tasks", selection: $filter) { Text("Open").tag(0); Text("Completed").tag(1); Text("All").tag(2) }.pickerStyle(.segmented).listRowBackground(Color.clear)
            if tasks.isEmpty { Text(search.isEmpty ? "No tasks here yet. Use + to add one." : "No matching tasks.").foregroundStyle(.secondary).listRowBackground(Color.clear) }
            ForEach(tasks) { task in
                TaskRow(model: model, task: task).listRowBackground(GoofyTheme.paper)
                    .swipeActions { Button("Delete", role: .destructive) { deleting = task } }
            }
            Section { Text("Standalone task: 2 points. Steps: 1 each, plus 1 for their completed parent. Reopening refunds the saved award. Repeats reset by local day or ISO week and retain earned points.").font(.caption).foregroundStyle(.secondary) }
        }
        .scrollContentBackground(.hidden).background(GoofyTheme.paper).navigationTitle("Tasks")
        .searchable(text: $search, prompt: "Search tasks and steps")
        .toolbar { Button { adding = true } label: { Image(systemName: "plus") }.accessibilityLabel("New task") }
        .sheet(isPresented: $adding) { TaskEditor(model: model) }
        .alert("Delete task and its steps?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
            Button("Delete", role: .destructive) { if let task = deleting { model.perform { try $0.deleteTask(id: task.id) } }; deleting = nil }
            Button("Cancel", role: .cancel) { deleting = nil }
        } message: { Text("Earned points and activity receipts are retained.") }
    }
}

struct TaskDetail: View {
    @ObservedObject var model: GoofyModel
    let id: UUID
    @State private var editing = false
    @State private var addingStep = false
    @State private var deleting = false
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        Group {
            if let task = model.state.tasks.first(where: { $0.id == id }) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        Text(task.title).font(.largeTitle.weight(.medium))
                        if !task.notes.isEmpty { Text(task.notes).foregroundStyle(.secondary).textSelection(.enabled) }
                        if task.repeatInterval != .never { Label("Repeats \(task.repeatInterval.rawValue)", systemImage: "repeat").font(.subheadline).foregroundStyle(.secondary) }
                        if let date = task.completedAt { Text("Completed \(date.formatted(date: .abbreviated, time: .shortened))").font(.caption).foregroundStyle(.secondary) }
                        Button { model.perform { try $0.setCompleted(id: id, completed: !task.completed) } } label: {
                            Label(task.completed ? "Reopen task and steps" : "Complete task and steps", systemImage: task.completed ? "arrow.uturn.backward" : "checkmark")
                                .font(.headline).frame(maxWidth: .infinity, minHeight: 44)
                        }.buttonStyle(.borderedProminent)
                        Text(model.children(id).isEmpty && task.parentID == nil ? "2 points on completion" : "1 point for this task, and 1 for each step on completion")
                            .font(.caption).foregroundStyle(.secondary)
                        HStack { Text("Steps").font(.headline); Spacer(); Button("Add step") { addingStep = true } }
                        if model.children(id).isEmpty { Text("Break this task into smaller steps.").font(.subheadline).foregroundStyle(.secondary) }
                        ForEach(model.children(id)) { step in TaskRow(model: model, task: step).paperCard() }
                        Button("Delete task", role: .destructive) { deleting = true }.frame(minHeight: 44)
                    }.padding(22)
                }
                .sheet(isPresented: $editing) { TaskEditor(model: model, existing: task) }
                .sheet(isPresented: $addingStep) { TaskEditor(model: model, parentID: id) }
            } else { Text("This task has been deleted.").foregroundStyle(.secondary) }
        }
        .background(GoofyTheme.paper).navigationTitle("Task").navigationBarTitleDisplayMode(.inline)
        .toolbar { if model.state.tasks.contains(where: { $0.id == id }) { Button("Edit") { editing = true } } }
        .alert("Delete task and its steps?", isPresented: $deleting) {
            Button("Delete", role: .destructive) { if model.perform({ try $0.deleteTask(id: id) }) { dismiss() } }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Earned points and activity receipts are retained.") }
    }
}

struct TaskEditor: View {
    @ObservedObject var model: GoofyModel
    var parentID: UUID? = nil
    var existing: TrackerTask? = nil
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var notes = ""
    @State private var repeatInterval = TaskRepeat.never
    @State private var priority = false
    var body: some View {
        NavigationStack {
            Form {
                Section(existing == nil ? (parentID == nil ? "Task" : "Step") : "Edit task") {
                    TextField("Title", text: $title, axis: .vertical).accessibilityIdentifier("taskTitleField")
                    TextField("Notes", text: $notes, axis: .vertical).lineLimit(3...8)
                    Toggle("Priority", isOn: $priority)
                    Picker("Repeat", selection: $repeatInterval) { ForEach(TaskRepeat.allCases, id: \.self) { Text($0 == .never ? "Never" : $0.rawValue.capitalized).tag($0) } }
                }
                Section { Text("Completing a parent also completes its steps. Daily and weekly repeats reopen automatically on the next local day or ISO week.").font(.footnote).foregroundStyle(.secondary) }
            }
            .navigationTitle(existing == nil ? (parentID == nil ? "New task" : "New step") : "Edit task").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") {
                    if model.perform({ store in
                        if let existing { try store.editTask(id: existing.id, title: title, notes: notes, repeatInterval: repeatInterval, priority: priority) }
                        else { try store.addTask(title: title, notes: notes, parentID: parentID, repeatInterval: repeatInterval, priority: priority) }
                    }) { dismiss() }
                }.disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty).accessibilityIdentifier("saveTaskButton") }
            }
            .onAppear { if let existing { title = existing.title; notes = existing.notes; repeatInterval = existing.repeatInterval; priority = existing.priority } }
        }
    }
}

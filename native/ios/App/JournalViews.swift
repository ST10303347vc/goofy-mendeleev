import SwiftUI
import GoofyCore

struct HabitRow: View {
    @ObservedObject var model: GoofyModel
    let habit: BuildHabit
    var body: some View {
        let checked = habit.checkIns.contains(model.today)
        HStack(spacing: 12) {
            Button { model.perform { try $0.setHabitChecked(id: habit.id, checked: !checked) } } label: {
                Image(systemName: checked ? "checkmark.square.fill" : "square").font(.title2).frame(width: 44, height: 44)
            }.buttonStyle(.plain).foregroundStyle(GoofyTheme.indigo)
                .accessibilityLabel(checked ? "Undo today's \(habit.title) check-in" : "Check in to \(habit.title) today")
            VStack(alignment: .leading, spacing: 4) {
                Text(habit.title).font(.subheadline.weight(.medium))
                let streak = model.streak(habit)
                Text("\(streak) \(streak == 1 ? "day" : "days") in a row\(checked ? " · Checked today" : "")").font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
    }
}
struct HabitsScreen: View {
    @ObservedObject var model: GoofyModel
    @State private var adding = false
    @State private var deleting: BuildHabit?
    var body: some View {
        List {
            Section {
                if model.state.habits.isEmpty { Text("Create a habit and check in each day you do it.").foregroundStyle(.secondary) }
                ForEach(model.state.habits) { habit in
                    HabitRow(model: model, habit: habit).listRowBackground(GoofyTheme.paper)
                        .swipeActions { Button("Delete", role: .destructive) { deleting = habit } }
                }
            } footer: { Text("Build check-ins earn no points, matching the desktop tracker. You can undo today's check-in. Streaks use this device's local calendar days.") }
        }
        .scrollContentBackground(.hidden).background(GoofyTheme.paper).navigationTitle("Build habits")
        .toolbar { Button { adding = true } label: { Image(systemName: "plus") }.accessibilityLabel("New build habit") }
        .sheet(isPresented: $adding) { HabitEditor(model: model) }
        .alert("Delete this habit?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
            Button("Delete", role: .destructive) { if let habit = deleting { model.perform { try $0.deleteHabit(id: habit.id) } }; deleting = nil }
            Button("Cancel", role: .cancel) { deleting = nil }
        } message: { Text("Activity receipts remain in Archive.") }
    }
}
struct HabitEditor: View {
    @ObservedObject var model: GoofyModel
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    var body: some View {
        NavigationStack {
            Form { Section("Daily habit") { TextField("Habit name", text: $title); Text("Check in manually on the days you do it. Build habits earn no points.").font(.footnote).foregroundStyle(.secondary) } }
                .navigationTitle("New build habit").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) { Button("Save") { if model.perform({ try $0.addHabit(title: title) }) { dismiss() } }.disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) }
                }
        }
    }
}
struct ReflectionEditor: View {
    @ObservedObject var model: GoofyModel
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var openedDay = ""
    var body: some View {
        Form {
            Section("What moved forward today?") {
                TextEditor(text: $text).frame(minHeight: 240).accessibilityLabel("Daily reflection")
                Text("\(text.count) / 2,000 characters").font(.caption.monospaced()).foregroundStyle(text.count > 2_000 ? Color.red : Color.secondary)
            }
        }
        .navigationTitle("Daily reflection").navigationBarTitleDisplayMode(.inline)
        .toolbar { Button("Save") {
            guard openedDay == GoofyStore.dayKey(Date()) else { model.error = "The local date changed while you were writing. Copy your note, then reopen today's reflection."; return }
            if model.perform({ try $0.saveReflection(text) }) { dismiss() }
        }.disabled(text.count > 2_000) }
        .onAppear { if openedDay.isEmpty { openedDay = model.today; text = model.state.reflections[openedDay] ?? "" } }
    }
}
struct ArchiveScreen: View {
    @ObservedObject var model: GoofyModel
    @State private var search = ""
    @State private var selected: Activity?
    private var entries: [Activity] { model.state.history.filter { search.isEmpty || $0.title.localizedCaseInsensitiveContains(search) || $0.detail.localizedCaseInsensitiveContains(search) } }
    private var days: [String] { Array(Set(entries.map { GoofyStore.dayKey($0.date) })).sorted(by: >) }
    var body: some View {
        List {
            Section {
                HStack { Text("Point balance"); Spacer(); Text("\(model.state.points)").font(.title2.monospaced()).foregroundStyle(GoofyTheme.indigo) }
                Text("Dated manual entries on this iPhone. Repeats retain earlier rewards. Task and habit deletion retain these receipts.").font(.caption).foregroundStyle(.secondary)
            }.listRowBackground(GoofyTheme.paper)
            if entries.isEmpty { Text(search.isEmpty ? "Your activity will appear here after you add a task, check in, log water or write a reflection." : "No matching activity.").foregroundStyle(.secondary).listRowBackground(Color.clear) }
            ForEach(days, id: \.self) { day in
                Section(day) {
                    ForEach(entries.filter { GoofyStore.dayKey($0.date) == day }) { entry in
                        Button { selected = entry } label: {
                            HStack(alignment: .top, spacing: 12) {
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(entry.title).font(.subheadline.weight(.medium)).foregroundStyle(.primary)
                                    Text(entry.detail).font(.caption).foregroundStyle(.secondary).lineLimit(3)
                                    Text(entry.date, format: .dateTime.hour().minute()).font(.caption2.monospaced()).foregroundStyle(.secondary)
                                }
                                Spacer(minLength: 0)
                                if entry.points != 0 { Text(entry.points > 0 ? "+\(entry.points)" : "\(entry.points)").font(.subheadline.monospaced().weight(.semibold)).foregroundStyle(GoofyTheme.indigo).accessibilityLabel("\(entry.points) points") }
                            }.frame(maxWidth: .infinity, alignment: .leading)
                        }.buttonStyle(.plain).listRowBackground(GoofyTheme.paper)
                    }
                }
            }
        }
        .scrollContentBackground(.hidden).background(GoofyTheme.paper).navigationTitle("Archive")
        .searchable(text: $search, prompt: "Search activity")
        .sheet(item: $selected) { entry in
            NavigationStack {
                ScrollView { VStack(alignment: .leading, spacing: 20) {
                    Text(entry.title).font(.title2)
                    Text(entry.date.formatted(date: .complete, time: .shortened)).font(.subheadline).foregroundStyle(.secondary)
                    Text(entry.detail).textSelection(.enabled)
                    if entry.points != 0 { Text("Point change: \(entry.points > 0 ? "+" : "")\(entry.points)").font(.headline.monospaced()) }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(24) }.background(GoofyTheme.paper)
                    .navigationTitle("Activity").navigationBarTitleDisplayMode(.inline)
                    .toolbar { Button("Done") { selected = nil } }
            }
        }
    }
}
struct AboutScreen: View {
    @ObservedObject var model: GoofyModel
    @State private var backup: BackupDocument?
    @State private var exporting = false
    var body: some View {
        List {
            Section("Goofy for iPhone") {
                Text("A quiet place for tasks, steps, Build habits, water and reflection. Everything here is entered manually and saved on this iPhone.")
                Text("This app has a separate store from the desktop tracker. Desktop activity monitoring, synchronization and importing existing databases are unavailable.").font(.footnote).foregroundStyle(.secondary)
            }
            Section("Desktop point rules") {
                Text("Standalone tasks earn 2 points. Steps earn 1 point each and completing their parent earns 1. Reopening refunds that task's saved completion award.")
                Text("Daily and weekly repeats reopen on the next local day or ISO week. Earlier points remain. Deleting a task retains earned points.")
                Text("Build check-ins have no reward. Water logs earn 1 point at each full 1,500 ml bottle. The 150 ml button stops at the desktop Best tier of 4,500 ml.")
            }.font(.footnote)
            Section("Your data") {
                Button { if model.perform({ backup = BackupDocument(data: try $0.exportData()) }) { exporting = true } } label: { Label("Export iPhone backup", systemImage: "square.and.arrow.up") }
                Text("The export is a versioned copy of this iPhone's tracker. Keep it somewhere private. Import and cross-platform migration are not available in this version.").font(.footnote).foregroundStyle(.secondary)
            }
        }
        .scrollContentBackground(.hidden).background(GoofyTheme.paper).navigationTitle("About and data")
        .fileExporter(isPresented: $exporting, document: backup, contentType: .json, defaultFilename: "goofy-iphone-backup") { result in if case .failure(let error) = result { model.error = error.localizedDescription } }
    }
}

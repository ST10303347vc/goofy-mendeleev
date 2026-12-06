import SwiftUI
import GoofyCore

struct JournalScreen: View {
    @ObservedObject var model: GoofyModel
    @State private var addingHabit = false
    @State private var deleting: BuildHabit?

    var body: some View {
        List {
            Section {
                NavigationLink {
                    ReflectionEditor(model: model)
                } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("What moved forward today?")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(GoofyTheme.ink)
                            Spacer()
                        }
                        Text(model.state.reflections[model.today].flatMap { $0.isEmpty ? nil : $0 } ?? "Write a short note for today.")
                            .font(.caption)
                            .foregroundStyle(GoofyTheme.muted)
                            .lineLimit(3)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 4)
                }
                .accessibilityIdentifier("dailyReflectionLink")
                .listRowBackground(GoofyTheme.paper)
                .listRowSeparatorTint(GoofyTheme.line)
            } header: {
                Text("DAILY REFLECTION")
                    .font(.system(size: 10, weight: .semibold))
                    .tracking(1.0)
                    .foregroundStyle(GoofyTheme.muted)
            }

            if !model.state.reflections.isEmpty {
                Section("Saved reflections") {
                    ForEach(model.state.reflections.keys.sorted(by: >), id: \.self) { day in
                        NavigationLink { SavedReflectionView(model: model, day: day) } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(day).font(.headline)
                                Text(model.state.reflections[day] ?? "").font(.caption).lineLimit(2)
                            }
                        }.accessibilityIdentifier("savedReflection-" + day)
                    }
                }
            }
            if model.state.privacyMigrationNotice {
                Section("Privacy update") {
                    Text("Earlier journal text copies were removed from Archive. Current journal entries and points remain. Legacy activity was linked to current items when unambiguous. Identifying text for deleted or ambiguous items was removed.")
                    Button("Dismiss privacy notice") { model.perform { try $0.acknowledgePrivacyMigration() } }
                }
            }
            Section {
                if model.state.habits.isEmpty {
                    Button { addingHabit = true } label: {
                        Label("Add a daily habit", systemImage: "plus")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(GoofyTheme.ink)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .paperCard()
                    }
                    .buttonStyle(.plain)
                    .listRowBackground(GoofyTheme.paper)
                    .listRowSeparator(.hidden)
                } else {
                    ForEach(model.state.habits) { habit in
                        HabitRow(model: model, habit: habit)
                            .listRowBackground(GoofyTheme.paper)
                            .listRowSeparatorTint(GoofyTheme.line)
                            .swipeActions {
                                Button("Delete", role: .destructive) { deleting = habit }
                            }
                    }
                }
            } header: {
                Text("BUILD HABITS")
                    .font(.system(size: 10, weight: .semibold))
                    .tracking(1.0)
                    .foregroundStyle(GoofyTheme.muted)
            } footer: {
                Text("Build check-ins earn no points, matching the desktop tracker. Streaks use this device's local calendar days.")
                    .font(.caption)
                    .foregroundStyle(GoofyTheme.muted)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(GoofyTheme.paper)
        .navigationTitle("Journal")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { addingHabit = true } label: { Image(systemName: "plus") }
                    .accessibilityLabel("New build habit")
            }
        }
        .sheet(isPresented: $addingHabit) { HabitEditor(model: model) }
        .alert("Delete this habit?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
            Button("Delete", role: .destructive) {
                if let habit = deleting { model.perform { try $0.deleteHabit(id: habit.id) } }
                deleting = nil
            }
            Button("Cancel", role: .cancel) { deleting = nil }
        } message: { Text("Identifying text is removed from live archive receipts. Points are retained." + model.retentionWarning) }
    }
}

struct HabitRow: View {
    @ObservedObject var model: GoofyModel
    let habit: BuildHabit
    var body: some View {
        let checked = habit.checkIns.contains(model.today)
        HStack(spacing: 12) {
            Button { model.perform { try $0.setHabitChecked(id: habit.id, checked: !checked) } } label: {
                Image(systemName: checked ? "checkmark.square.fill" : "square")
                    .font(.title3)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .foregroundStyle(GoofyTheme.accent)
            .accessibilityLabel(checked ? "Undo today's \(habit.title) check-in" : "Check in to \(habit.title) today")

            VStack(alignment: .leading, spacing: 4) {
                Text(habit.title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(GoofyTheme.ink)
                let streak = model.streak(habit)
                Text("\(streak) \(streak == 1 ? "day" : "days") in a row\(checked ? " · Checked today" : "")")
                    .font(.caption)
                    .foregroundStyle(GoofyTheme.muted)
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
                if model.state.habits.isEmpty {
                    Text("Create a habit and check in each day you do it.")
                        .foregroundStyle(GoofyTheme.muted)
                        .listRowBackground(GoofyTheme.paper)
                }
                ForEach(model.state.habits) { habit in
                    HabitRow(model: model, habit: habit)
                        .listRowBackground(GoofyTheme.paper)
                        .listRowSeparatorTint(GoofyTheme.line)
                        .swipeActions { Button("Delete", role: .destructive) { deleting = habit } }
                }
            } footer: {
                Text("Build check-ins earn no points, matching the desktop tracker. You can undo today's check-in. Streaks use this device's local calendar days.")
                    .font(.caption)
                    .foregroundStyle(GoofyTheme.muted)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(GoofyTheme.paper)
        .navigationTitle("Build habits")
        .toolbar { Button { adding = true } label: { Image(systemName: "plus") }.accessibilityLabel("New build habit") }
        .sheet(isPresented: $adding) { HabitEditor(model: model) }
        .alert("Delete this habit?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
            Button("Delete", role: .destructive) { if let habit = deleting { model.perform { try $0.deleteHabit(id: habit.id) } }; deleting = nil }
            Button("Cancel", role: .cancel) { deleting = nil }
        } message: { Text("Identifying text is removed from live archive receipts. Points are retained." + model.retentionWarning) }
    }
}

struct HabitEditor: View {
    @ObservedObject var model: GoofyModel
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    var body: some View {
        NavigationStack {
            Form {
                Section("Daily habit") {
                    TextField("Habit name", text: $title)
                    Text("Check in manually on the days you do it. Build habits earn no points.")
                        .font(.footnote)
                        .foregroundStyle(GoofyTheme.muted)
                }
            }
            .scrollContentBackground(.hidden)
            .background(GoofyTheme.paper)
            .navigationTitle("New build habit")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        if model.perform({ try $0.addHabit(title: title) }) { dismiss() }
                    }
                    .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .preferredColorScheme(.light)
        .tint(GoofyTheme.accent)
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
                TextEditor(text: $text).frame(minHeight: 240).accessibilityLabel("Daily reflection").accessibilityIdentifier("reflectionTextEditor")
                Text("\(text.count) / 2,000 characters")
                    .font(.caption.monospaced())
                    .foregroundStyle(text.count > 2_000 ? GoofyTheme.danger : GoofyTheme.muted)
            }
        }
        .scrollContentBackground(.hidden)
        .background(GoofyTheme.paper)
        .navigationTitle("Daily reflection")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button("Save") {
                guard openedDay == (model.store?.dayKey(Date()) ?? GoofyStore.dayKey(Date(), calendar: model.calendar)) else {
                    model.error = "The local date changed while you were writing. Copy your note, then reopen today's reflection."
                    return
                }
                if model.perform({ try $0.saveReflection(text) }) { dismiss() }
            }.disabled(text.count > 2_000).accessibilityIdentifier("saveReflectionButton")
        }
        .onAppear { if openedDay.isEmpty { openedDay = model.today; text = model.state.reflections[openedDay] ?? "" } }
    }
}

private struct ArchiveScrollBehavior: ViewModifier {
    @ViewBuilder func body(content: Content) -> some View {
        if #available(iOS 16.4, *) { content.scrollBounceBehavior(.basedOnSize) }
        else { content }
    }
}

struct ArchiveScreen: View {
    @ObservedObject var model: GoofyModel
    @State private var search = ""
    @State private var selected: Activity?
    private var entries: [Activity] { model.state.history.filter { search.isEmpty || $0.title.localizedCaseInsensitiveContains(search) || $0.detail.localizedCaseInsensitiveContains(search) } }
    private var groupedEntries: [(day: String, entries: [Activity])] {
        let groups = Dictionary(grouping: entries) { model.store?.dayKey($0.date) ?? GoofyStore.dayKey($0.date, calendar: model.calendar) }
        return groups.keys.sorted(by: >).map { (day: $0, entries: groups[$0] ?? []) }
    }
    var body: some View {
        GeometryReader { geometry in
            ZStack {
                ScrollView { archiveContent }
                    .modifier(ArchiveScrollBehavior())
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .allowsHitTesting(selected == nil).accessibilityHidden(selected != nil)
                if let entry = selected {
                    Color.black.opacity(0.2).onTapGesture { selected = nil }.accessibilityHidden(true)
                    ViewThatFits(in: .vertical) {
                        activityPanel(entry).fixedSize(horizontal: false, vertical: true)
                        ScrollView { activityPanel(entry) }
                    }.frame(maxWidth: .infinity).padding(12)
                        .accessibilityAddTraits(.isModal).accessibilityAction(.escape) { selected = nil }
                }
            }
        }
        .background(GoofyTheme.paper).navigationTitle("Archive")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                NavigationLink { AboutScreen(model: model) } label: { Image(systemName: "info.circle") }
                    .accessibilityLabel("About Goofy and data")
            }
        }
    }

    private var archiveContent: some View {
        LazyVStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Point balance").font(.subheadline.weight(.medium))
                Spacer()
                Text("\(model.state.points)").font(.title2.monospaced()).foregroundStyle(GoofyTheme.accent)
            }
            Text("Dated manual entries on this iPhone. Repeats retain earlier rewards. Task and habit deletion remove identifying details from these receipts. The point balance may include erased activity.")
                .font(.caption).foregroundStyle(GoofyTheme.muted)
            TextField("Search activity", text: $search).textFieldStyle(.plain).padding(10).overlay(Rectangle().stroke(GoofyTheme.line))
                .accessibilityIdentifier("archiveSearch")
            if entries.isEmpty {
                Text(search.isEmpty ? "Your activity will appear here after you log water, muscles, tasks, check-ins, or reflections." : "No matching activity.")
                    .font(.subheadline).foregroundStyle(GoofyTheme.muted)
            }
            ForEach(groupedEntries, id: \.day) { group in
                Text(group.day).font(.caption.monospaced()).foregroundStyle(GoofyTheme.muted)
                ForEach(group.entries) { entry in
                    Button { selected = entry } label: {
                        HStack(alignment: .top, spacing: 12) {
                            VStack(alignment: .leading, spacing: 5) {
                                Text(entry.title).font(.subheadline.weight(.medium)).foregroundStyle(GoofyTheme.ink)
                                Text(entry.detail).font(.caption).foregroundStyle(GoofyTheme.muted).lineLimit(3)
                                Text(entry.date.formatted(Date.FormatStyle(date: .omitted, time: .shortened, calendar: model.calendar, timeZone: model.calendar.timeZone)))
                                    .font(.caption2.monospaced()).foregroundStyle(GoofyTheme.muted)
                            }
                            Spacer(minLength: 0)
                            if entry.points != 0 {
                                Text(entry.points > 0 ? "+\(entry.points)" : "\(entry.points)").font(.subheadline.monospaced().weight(.semibold))
                                    .foregroundStyle(GoofyTheme.accent).accessibilityLabel("\(entry.points) points")
                            }
                        }.frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityIdentifier("archiveEntry-\(entry.id)")
                    Rectangle().fill(GoofyTheme.line).frame(height: 1)
                }
            }
        }.padding(16).foregroundStyle(GoofyTheme.ink)
    }

    private func activityPanel(_ entry: Activity) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(entry.title).font(.headline)
                Spacer()
                Button("Done") { selected = nil }.frame(minWidth: 44, minHeight: 44).accessibilityIdentifier("archiveActivityDone")
            }
            Text(entry.date.formatted(Date.FormatStyle(date: .complete, time: .shortened, calendar: model.calendar, timeZone: model.calendar.timeZone)))
                .font(.caption).foregroundStyle(GoofyTheme.muted)
            Text(entry.detail).foregroundStyle(GoofyTheme.soft).textSelection(.enabled)
            if entry.points != 0 {
                Text("Point change: \(entry.points > 0 ? "+" : "")\(entry.points)").font(.headline.monospaced())
            }
        }.padding(16).background(GoofyTheme.paper).overlay(Rectangle().stroke(GoofyTheme.ink))
    }
}

struct AboutScreen: View {
    @ObservedObject var model: GoofyModel
    @State private var backup: BackupDocument?
    @State private var exporting = false
    @State private var erasingArchive = false
    @State private var erasingRecovery = false
    var body: some View {
        List {
            Section("Goofy for iPhone") {
                Text("A quiet place for your year progress, body recovery, water, tasks, habits and reflection. Everything here is entered manually and saved on this iPhone.")
                Text("This app has a separate store from the desktop tracker. Desktop activity monitoring, synchronization and importing existing databases are unavailable.")
                    .font(.footnote)
                    .foregroundStyle(GoofyTheme.muted)
            }
            .listRowBackground(GoofyTheme.paper)
            .listRowSeparatorTint(GoofyTheme.line)

            Section("Progress display") {
                Toggle("Show fitness progress", isOn: Binding(get: { model.state.fitnessVisible }, set: { visible in
                    model.perform { try $0.setFitnessVisible(visible) }
                })).accessibilityIdentifier("fitnessVisibilityToggle")
                Text("Shows fitness on Home, progress details and widgets. Hiding it keeps every workout and fitness record.").font(.footnote).foregroundStyle(GoofyTheme.muted)
            }
            Section("Desktop point rules") {
                Text("Standalone tasks earn 2 points. Steps earn 1 point each and completing their parent earns 1. Reopening refunds that task's saved completion award.")
                Text("Daily and weekly repeats reopen on the next local day or ISO week. Earlier points remain. Deleting a task retains earned points.")
                Text("Build check-ins and muscle recovery logs have no reward. Water logs earn 1 point at each full 1,500 ml bottle. The logging display stops at 4,500 ml. Bottle markers are game milestones, not hydration recommendations. Undo removes 150 ml and reverses any crossed bottle award.")
            }
            .font(.footnote)
            .listRowBackground(GoofyTheme.paper)
            .listRowSeparatorTint(GoofyTheme.line)

            Section("Your data") {
                Button {
                    if model.perform({ backup = BackupDocument(data: try $0.exportData()) }) { exporting = true }
                } label: {
                    Label("Export iPhone backup", systemImage: "square.and.arrow.up")
                }
                RestoreBackupControl(model: model)
                Text("Self-contained versioned backup of this iPhone's tracker. Keep exports private. Backups up to 64 MB are supported. Restore supports validated Goofy iPhone backups only, not desktop databases or sync.")
                    .font(.footnote)
                    .foregroundStyle(GoofyTheme.muted)
                Text("Tracker days use the pinned Gregorian time zone: \(model.store?.trackerTimeZone ?? model.calendar.timeZone.identifier). Travel does not change earlier check-ins or day boundaries.")
                    .font(.footnote).foregroundStyle(GoofyTheme.muted)
                Text("The live store is excluded from automatic device/cloud backups and protected while this iPhone is locked. Create a private export for your own backup.")
                    .font(.footnote).foregroundStyle(GoofyTheme.muted)
                if model.store?.hasRecoveryCopies == true {
                    Text("Internal recovery copies may retain prior text even after individual deletion.").font(.footnote).foregroundStyle(GoofyTheme.danger)
                    Button("Erase recovery copies", role: .destructive) { erasingRecovery = true }.accessibilityIdentifier("eraseRecoveryCopiesButton")
                }
                if let warning = model.store?.cleanupWarning { Text(warning).foregroundStyle(GoofyTheme.danger) }
                Button("Erase archive and workout records", role: .destructive) { erasingArchive = true }.accessibilityIdentifier("eraseArchiveButton")
                EraseAllControl(model: model)
                NavigationLink { PrivacyPolicyView() } label: { Label("Privacy policy", systemImage: "hand.raised") }.accessibilityIdentifier("privacyPolicyLink")
            }
            .listRowBackground(GoofyTheme.paper)
            .listRowSeparatorTint(GoofyTheme.line)
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(GoofyTheme.paper)
        .navigationTitle("About and data")
        .alert("Erase internal recovery copies?", isPresented: $erasingRecovery) {
            Button("Cancel", role: .cancel) {}
            Button("Erase recovery copies", role: .destructive) { model.perform { $0.eraseRecoveryCopies() } }
        } message: { Text("Permanently removes earlier internal copies while keeping your active tracker. External exports are not deleted.") }
        .alert("Erase archive and workout records?", isPresented: $erasingArchive) {
            Button("Cancel", role: .cancel) {}
            Button("Erase archive", role: .destructive) { model.perform { try $0.eraseActivityHistory() } }
        } message: { Text("Removes archive receipts, planned and completed workouts, guided sessions, tracked sets and fitness progress. Tasks, habits, points, journal entries, water, muscle logs, weight measurements and weight target remain." + model.retentionWarning) }
        .fileExporter(isPresented: $exporting, document: backup, contentType: .json, defaultFilename: "goofy-iphone-backup") { result in
            if case .failure(let error) = result { model.error = error.localizedDescription }
        }
    }
}

struct SavedReflectionView: View {
    @ObservedObject var model: GoofyModel
    let day: String
    @Environment(\.dismiss) private var dismiss
    @State private var deleting = false
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text(day).font(.headline)
                Text(model.state.reflections[day] ?? "This reflection has been deleted.").textSelection(.enabled)
                Text("Only the current text is retained. Editing does not keep earlier text in Archive.").font(.footnote).foregroundStyle(GoofyTheme.muted)
                Button("Delete reflection", role: .destructive) { deleting = true }.accessibilityIdentifier("deleteReflectionButton")
            }.padding(24).frame(maxWidth: .infinity, alignment: .leading)
        }.navigationTitle("Saved reflection")
        .alert("Delete this reflection permanently?", isPresented: $deleting) {
            Button("Cancel", role: .cancel) {}
            Button("Delete reflection", role: .destructive) {
                if model.perform({ try $0.deleteReflection(day: day) }) { dismiss() }
            }
        } message: { Text("Removes the current entry and its live archive receipt." + model.retentionWarning) }
    }
}

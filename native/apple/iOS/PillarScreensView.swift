import SwiftUI
import Combine
import LimitBreakCore

struct PhysicalPillarView: View {
    @ObservedObject var appModel: LimitBreakAppModel

    @State private var showingAddTask = false
    @State private var editingTask: QuestTask?
    @State private var showingWorkoutSession = false
    @State private var showingWorkoutBuilder = false
    @State private var timerActive = false
    @State private var elapsedSeconds = 0

    private let ticker = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    private var activeTasks: [QuestTask] {
        appModel.state.tasks.filter { $0.scope == .physical && !$0.isCompleted }
    }

    private var completedTasks: [QuestTask] {
        appModel.state.tasks.filter { $0.scope == .physical && $0.isCompleted }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                headerView(title: "THE VANGUARD", subtitle: "Manage your physical quests and workouts", icon: "dumbbell.fill", color: Pillar.physical.color)

                // Session Stopwatch Card
                VStack(alignment: .leading, spacing: 14) {
                    Text("CURRENT SESSION")
                        .font(.caption.weight(.heavy))
                        .tracking(2.5)
                        .foregroundColor(Pillar.physical.color)

                    HStack(spacing: 12) {
                        Text(formatTime(elapsedSeconds))
                            .font(.system(size: 36, weight: .black, design: .monospaced))
                            .foregroundColor(.white)
                        Spacer()
                        Button {
                            timerActive.toggle()
                        } label: {
                            Image(systemName: timerActive ? "pause.fill" : "play.fill")
                                .foregroundColor(.white)
                                .frame(width: 44, height: 44)
                                .background(timerActive ? Color.red : LBTheme.emerald)
                                .clipShape(Circle())
                        }
                        if elapsedSeconds > 0 && !timerActive {
                            Button {
                                elapsedSeconds = 0
                            } label: {
                                Image(systemName: "arrow.counterclockwise")
                                    .foregroundColor(.white)
                                    .frame(width: 44, height: 44)
                                    .background(LBTheme.border)
                                    .clipShape(Circle())
                            }
                        }
                    }

                    HStack(spacing: 10) {
                        Button {
                            showingWorkoutSession = true
                        } label: {
                            Label("START WORKOUT", systemImage: "play.fill")
                                .font(.caption.weight(.black))
                                .tracking(1.2)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .background(Pillar.physical.color)
                                .foregroundColor(.white)
                                .cornerRadius(10)
                        }

                        Button {
                            showingWorkoutBuilder = true
                        } label: {
                            Label("BUILD ROUTINE", systemImage: "plus")
                                .font(.caption.weight(.black))
                                .tracking(1.2)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .lbCard(border: Pillar.physical.color.opacity(0.6))
                                .foregroundColor(Pillar.physical.color)
                        }
                    }
                }
                .padding(18)
                .lbCard(border: Pillar.physical.color.opacity(0.45), background: Color(hex: "#190a0f"))

                // Active Quests
                HStack {
                    Text("ACTIVE QUESTS (\(activeTasks.count))")
                        .font(.caption.weight(.bold))
                        .tracking(2)
                        .foregroundColor(Pillar.physical.color)
                    Spacer()
                    Button {
                        showingAddTask = true
                    } label: {
                        Label("Add Quest", systemImage: "plus.circle.fill")
                            .font(.caption.weight(.bold))
                            .foregroundColor(Pillar.physical.color)
                    }
                }

                if activeTasks.isEmpty {
                    emptyCard(message: "No active physical quests. Add one or start a workout.")
                } else {
                    ForEach(activeTasks) { task in
                        taskRow(task: task, accent: Pillar.physical.color)
                    }
                }

                if !completedTasks.isEmpty {
                    Text("COMPLETED (\(completedTasks.count))")
                        .font(.caption.weight(.bold))
                        .tracking(2)
                        .foregroundColor(LBTheme.textSecondary)
                        .padding(.top, 6)

                    ForEach(completedTasks.prefix(5)) { task in
                        completedTaskRow(task: task)
                    }
                }

                if !appModel.state.battleLog.isEmpty {
                    Text("BATTLE LOG")
                        .font(.caption.weight(.bold))
                        .tracking(2)
                        .foregroundColor(LBTheme.textSecondary)
                        .padding(.top, 6)

                    ForEach(appModel.state.battleLog.prefix(8)) { entry in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(entry.workoutName)
                                    .font(.subheadline.weight(.bold))
                                    .foregroundColor(.white)
                                Text(entry.date.formatted(date: .abbreviated, time: .shortened))
                                    .font(.caption)
                                    .foregroundColor(LBTheme.textMuted)
                            }
                            Spacer()
                            Text("+\(entry.xpEarned) XP")
                                .font(.subheadline.weight(.black))
                                .foregroundColor(LBTheme.gold)
                        }
                        .padding(14)
                        .lbCard()
                    }
                }
            }
            .padding(20)
        }
        .background(LBTheme.deepBackground.ignoresSafeArea())
        .onReceive(ticker) { _ in
            if timerActive { elapsedSeconds += 1 }
        }
        .sheet(isPresented: $showingAddTask) {
            AddEditQuestSheet(appModel: appModel, defaultScope: .physical, existingTask: nil)
        }
        .sheet(item: $editingTask) { task in
            AddEditQuestSheet(appModel: appModel, defaultScope: .physical, existingTask: task)
        }
        .fullScreenCover(isPresented: $showingWorkoutSession) {
            WorkoutSessionView(appModel: appModel)
        }
        .sheet(isPresented: $showingWorkoutBuilder) {
            WorkoutBuilderView(appModel: appModel)
        }
    }

    private func taskRow(task: QuestTask, accent: Color) -> some View {
        HStack(spacing: 14) {
            Button {
                appModel.completeTask(id: task.id)
            } label: {
                Circle()
                    .stroke(accent, lineWidth: 2)
                    .frame(width: 24, height: 24)
            }
            .accessibilityLabel("Complete \(task.title)")

            VStack(alignment: .leading, spacing: 3) {
                Text(task.title)
                    .font(.subheadline.weight(.bold))
                    .foregroundColor(.white)
                Text("+\(task.xpReward) XP • Difficulty \(task.difficulty)")
                    .font(.caption.weight(.semibold))
                    .foregroundColor(accent)
            }
            Spacer()
            Button {
                editingTask = task
            } label: {
                Image(systemName: "pencil")
                    .foregroundColor(LBTheme.textSecondary)
            }
            Button(role: .destructive) {
                appModel.deleteTask(id: task.id)
            } label: {
                Image(systemName: "trash")
                    .foregroundColor(LBTheme.textMuted)
            }
        }
        .padding(14)
        .lbCard(border: accent.opacity(0.25))
    }

    private func completedTaskRow(task: QuestTask) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundColor(LBTheme.emerald)
            Text(task.title)
                .strikethrough()
                .foregroundColor(LBTheme.textMuted)
                .font(.subheadline)
            Spacer()
            if task.chapters.isEmpty {
                Button("Undo") {
                    appModel.reopenTask(id: task.id)
                }
                .font(.caption.weight(.bold))
                .foregroundColor(LBTheme.textSecondary)
            }
        }
        .padding(12)
        .lbCard()
        .opacity(0.6)
    }

    private func formatTime(_ seconds: Int) -> String {
        String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }
}

struct MentalPillarView: View {
    @ObservedObject var appModel: LimitBreakAppModel

    @State private var showingAddForm = false
    @State private var expandedSections: Set<String> = []
    @State private var timerTarget: TimerSelection?
    @State private var readerTarget: ReaderSelection?

    private struct TimerSelection: Identifiable {
        let id = UUID()
        let task: QuestTask
        let chapter: TaskChapter?
    }

    private struct ReaderSelection: Identifiable {
        let id = UUID()
        let taskID: String
        let chapter: BookChapter
        let isCompleted: Bool
    }

    private var mentalTasks: [QuestTask] {
        appModel.state.tasks.filter { $0.scope == .mental && !$0.isCompleted }
    }

    private var atomicHabitsTask: QuestTask? {
        mentalTasks.first { $0.title == AtomicHabitsCatalog.bookTitle }
    }

    private var otherTasks: [QuestTask] {
        mentalTasks.filter { $0.title != AtomicHabitsCatalog.bookTitle }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    headerView(title: "THE SAGE", subtitle: "Train your mind, focus deep, achieve clarity", icon: "lightbulb.fill", color: Pillar.mental.color)
                    Spacer()
                    Button {
                        showingAddForm = true
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .font(.title2)
                            .foregroundColor(Pillar.mental.color)
                    }
                    .accessibilityLabel("Add mental quest")
                }

                // Atomic Habits Section
                if let bookTask = atomicHabitsTask {
                    atomicHabitsCard(task: bookTask)
                } else {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Image(systemName: "book.closed.fill")
                                .foregroundColor(Pillar.mental.color)
                            Text("Atomic Habits — James Clear")
                                .font(.headline.weight(.bold))
                                .foregroundColor(.white)
                        }
                        Text("Read 21 chapters across 6 sections inside the built-in distraction-free reader for \(AtomicHabitsCatalog.totalBookXP) XP.")
                            .font(.caption)
                            .foregroundColor(LBTheme.textSecondary)
                        Button {
                            appModel.startAtomicHabitsBook()
                        } label: {
                            Label("START ATOMIC HABITS", systemImage: "book.fill")
                                .font(.caption.weight(.black))
                                .tracking(1.5)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .background(Pillar.mental.color)
                                .foregroundColor(.black)
                                .cornerRadius(10)
                        }
                    }
                    .padding(18)
                    .lbCard(border: Pillar.mental.color.opacity(0.45), background: LBTheme.surfaceElevated)
                }

                // Custom Mental Quests
                Text("SAGE QUESTS (\(otherTasks.count))")
                    .font(.caption.weight(.bold))
                    .tracking(2)
                    .foregroundColor(LBTheme.textSecondary)

                if otherTasks.isEmpty {
                    emptyCard(message: "Tap + to add a deep-work quest, chapter checklist, or focus timer task.")
                } else {
                    ForEach(otherTasks) { task in
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 12) {
                                Button {
                                    appModel.completeTask(id: task.id)
                                } label: {
                                    Circle()
                                        .stroke(Pillar.mental.color, lineWidth: 2)
                                        .frame(width: 22, height: 22)
                                }
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(task.title)
                                        .font(.subheadline.weight(.bold))
                                        .foregroundColor(.white)
                                    Text("+\(task.xpReward) XP")
                                        .font(.caption.weight(.bold))
                                        .foregroundColor(Pillar.mental.color)
                                }
                                Spacer()
                                Button {
                                    timerTarget = TimerSelection(task: task, chapter: nil)
                                } label: {
                                    Image(systemName: "timer")
                                        .foregroundColor(.white)
                                        .padding(8)
                                        .background(Pillar.mental.color.opacity(0.18))
                                        .clipShape(Circle())
                                }
                                Button {
                                    appModel.deleteTask(id: task.id)
                                } label: {
                                    Image(systemName: "trash")
                                        .foregroundColor(LBTheme.textMuted)
                                }
                            }

                            if !task.chapters.isEmpty {
                                Divider().background(LBTheme.border)
                                ForEach(task.chapters) { chapter in
                                    HStack(spacing: 10) {
                                        Button {
                                            if !chapter.isCompleted {
                                                appModel.completeChapter(taskID: task.id, chapterID: chapter.id)
                                            }
                                        } label: {
                                            Image(systemName: chapter.isCompleted ? "checkmark.square.fill" : "square")
                                                .foregroundColor(chapter.isCompleted ? Pillar.mental.color : LBTheme.textMuted)
                                        }
                                        Text(chapter.title)
                                            .font(.caption)
                                            .strikethrough(chapter.isCompleted)
                                            .foregroundColor(chapter.isCompleted ? LBTheme.textMuted : .white)
                                        Spacer()
                                        if !chapter.isCompleted {
                                            Button {
                                                timerTarget = TimerSelection(task: task, chapter: chapter)
                                            } label: {
                                                Image(systemName: "play.fill")
                                                    .font(.caption2)
                                                    .foregroundColor(Pillar.mental.color)
                                                    .padding(6)
                                                    .background(Pillar.mental.color.opacity(0.15))
                                                    .cornerRadius(6)
                                            }
                                        }
                                    }
                                }
                            }
                        }
                        .padding(14)
                        .lbCard()
                    }
                }
            }
            .padding(20)
        }
        .background(LBTheme.background.ignoresSafeArea())
        .sheet(isPresented: $showingAddForm) {
            AddMentalQuestSheet(appModel: appModel)
        }
        .sheet(item: $timerTarget) { selection in
            TaskTimerSheet(task: selection.task, chapter: selection.chapter) { notes in
                if let chapter = selection.chapter {
                    appModel.completeChapter(taskID: selection.task.id, chapterID: chapter.id, notes: notes)
                } else {
                    appModel.completeTask(id: selection.task.id, notes: notes)
                }
            }
        }
        .fullScreenCover(item: $readerTarget) { item in
            ChapterReaderSheet(
                chapterTitle: item.chapter.title,
                pdfFile: item.chapter.pdfFile,
                xpReward: item.chapter.xpReward,
                isAlreadyCompleted: item.isCompleted
            ) {
                appModel.completeChapter(taskID: item.taskID, chapterID: item.chapter.id)
            }
        }
    }

    private func atomicHabitsCard(task: QuestTask) -> some View {
        let completed = task.chapters.filter(\.isCompleted).count
        let total = max(1, task.chapters.count)
        let earned = task.chapters.filter(\.isCompleted).reduce(0) { $0 + ($1.xpReward ?? 0) }
        let totalXP = task.chapters.reduce(0) { $0 + ($1.xpReward ?? 0) }
        let pct = Double(completed) / Double(total)

        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("ATOMIC HABITS")
                        .font(.headline.weight(.black))
                        .tracking(2)
                        .foregroundColor(.white)
                    Text("James Clear")
                        .font(.caption)
                        .foregroundColor(LBTheme.textMuted)
                }
                Spacer()
                Button {
                    appModel.deleteTask(id: task.id)
                } label: {
                    Image(systemName: "trash")
                        .foregroundColor(LBTheme.textMuted)
                }
            }

            ProgressView(value: pct)
                .tint(Pillar.mental.color)

            HStack {
                Text("\(completed)/\(total) chapters")
                    .font(.caption)
                    .foregroundColor(LBTheme.textSecondary)
                Spacer()
                Text("\(earned)/\(totalXP) XP")
                    .font(.caption.weight(.bold))
                    .foregroundColor(Pillar.mental.color)
            }

            ForEach(AtomicHabitsCatalog.sections) { section in
                let isExpanded = expandedSections.contains(section.id)
                let sectionDone = section.chapters.filter { ch in
                    task.chapters.first(where: { $0.id == ch.id })?.isCompleted == true
                }.count

                VStack(alignment: .leading, spacing: 8) {
                    Button {
                        if isExpanded {
                            expandedSections.remove(section.id)
                        } else {
                            expandedSections.insert(section.id)
                        }
                    } label: {
                        HStack {
                            Text(section.title)
                                .font(.caption.weight(.bold))
                                .foregroundColor(sectionDone == section.chapters.count ? Pillar.mental.color : .white)
                            Spacer()
                            Text("\(sectionDone)/\(section.chapters.count)")
                                .font(.caption2.weight(.bold))
                                .foregroundColor(LBTheme.textMuted)
                            Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                                .font(.caption2)
                                .foregroundColor(LBTheme.textMuted)
                        }
                        .padding(.vertical, 6)
                    }

                    if isExpanded {
                        ForEach(section.chapters) { chapter in
                            let done = task.chapters.first(where: { $0.id == chapter.id })?.isCompleted == true
                            HStack(spacing: 10) {
                                Button {
                                    if !done {
                                        appModel.completeChapter(taskID: task.id, chapterID: chapter.id)
                                    }
                                } label: {
                                    Image(systemName: done ? "checkmark.square.fill" : "square")
                                        .foregroundColor(done ? Pillar.mental.color : LBTheme.textMuted)
                                }

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(chapter.title)
                                        .font(.caption)
                                        .strikethrough(done)
                                        .foregroundColor(done ? LBTheme.textMuted : .white)
                                    Text("+\(chapter.xpReward) XP")
                                        .font(.caption2.weight(.bold))
                                        .foregroundColor(Pillar.mental.color.opacity(0.8))
                                }

                                Spacer()

                                Button("READ") {
                                    readerTarget = ReaderSelection(taskID: task.id, chapter: chapter, isCompleted: done)
                                }
                                .font(.caption2.weight(.black))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(Pillar.mental.color.opacity(0.15))
                                .foregroundColor(Pillar.mental.color)
                                .cornerRadius(6)
                            }
                            .padding(.vertical, 4)
                        }
                    }
                    Divider().background(LBTheme.border)
                }
            }
        }
        .padding(18)
        .lbCard(border: Pillar.mental.color.opacity(0.35), background: LBTheme.surfaceElevated)
    }
}

struct WealthPillarView: View {
    @ObservedObject var appModel: LimitBreakAppModel
    @State private var newTitle = ""
    @State private var difficulty = 5
    @State private var editingTask: QuestTask?

    private var tasks: [QuestTask] {
        appModel.state.tasks.filter { $0.scope == .wealth }
    }

    private var activeTasks: [QuestTask] { tasks.filter { !$0.isCompleted } }
    private var completedTasks: [QuestTask] { tasks.filter(\.isCompleted) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                headerView(title: "THE MERCHANT", subtitle: "Manage your wealth quests", icon: "dollarsign.circle.fill", color: Pillar.wealth.color)

                VStack(alignment: .leading, spacing: 12) {
                    TextField("New wealth quest...", text: $newTitle)
                        .padding(12)
                        .background(LBTheme.inputBackground)
                        .foregroundColor(.white)
                        .cornerRadius(10)
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(LBTheme.border, lineWidth: 1))

                    Stepper("Difficulty \(difficulty) • +\(TaskXP.reward(difficulty: difficulty)) XP", value: $difficulty, in: 1...10)
                        .foregroundColor(.white)
                        .font(.subheadline.weight(.semibold))

                    Button {
                        if appModel.addTask(title: newTitle, scope: .wealth, difficulty: difficulty) {
                            newTitle = ""
                            difficulty = 5
                        }
                    } label: {
                        Text("+ ADD QUEST")
                            .font(.subheadline.weight(.black))
                            .tracking(1.5)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(newTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? LBTheme.border : Pillar.wealth.color)
                            .foregroundColor(.black)
                            .cornerRadius(10)
                    }
                    .disabled(newTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                .padding(16)
                .lbCard()

                Text("ACTIVE (\(activeTasks.count))")
                    .font(.caption.weight(.bold))
                    .tracking(2)
                    .foregroundColor(LBTheme.textSecondary)

                if activeTasks.isEmpty {
                    emptyCard(message: "No active wealth quests yet.")
                } else {
                    ForEach(activeTasks) { task in
                        HStack(spacing: 12) {
                            Button {
                                appModel.completeTask(id: task.id)
                            } label: {
                                Circle().stroke(Pillar.wealth.color, lineWidth: 2).frame(width: 22, height: 22)
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                Text(task.title).font(.subheadline.weight(.bold)).foregroundColor(.white)
                                Text("+\(task.xpReward) XP • Difficulty \(task.difficulty)")
                                    .font(.caption).foregroundColor(Pillar.wealth.color)
                            }
                            Spacer()
                            Button { editingTask = task } label: {
                                Image(systemName: "pencil").foregroundColor(LBTheme.textSecondary)
                            }
                            Button { appModel.deleteTask(id: task.id) } label: {
                                Image(systemName: "trash").foregroundColor(LBTheme.textMuted)
                            }
                        }
                        .padding(14)
                        .lbCard()
                    }
                }

                if !completedTasks.isEmpty {
                    Text("COMPLETED (\(completedTasks.count))")
                        .font(.caption.weight(.bold))
                        .tracking(2)
                        .foregroundColor(LBTheme.textSecondary)

                    ForEach(completedTasks.prefix(5)) { task in
                        HStack {
                            Image(systemName: "checkmark.circle.fill").foregroundColor(LBTheme.emerald)
                            Text(task.title).strikethrough().foregroundColor(LBTheme.textMuted)
                            Spacer()
                            Button("Undo") { appModel.reopenTask(id: task.id) }
                                .font(.caption.weight(.bold))
                                .foregroundColor(LBTheme.textSecondary)
                        }
                        .padding(12)
                        .lbCard()
                        .opacity(0.6)
                    }
                }
            }
            .padding(20)
        }
        .background(LBTheme.background.ignoresSafeArea())
        .sheet(item: $editingTask) { task in
            AddEditQuestSheet(appModel: appModel, defaultScope: .wealth, existingTask: task)
        }
    }
}

struct VitalityPillarView: View {
    @ObservedObject var appModel: LimitBreakAppModel
    @State private var newHabitTitle = ""
    @State private var difficulty = 3
    @State private var refreshedAt = Date()

    private var buildHabits: [TrackedHabit] {
        appModel.state.habits.filter { $0.kind == .build }
    }

    var body: some View {
        TimelineView(.periodic(from: refreshedAt, by: 30)) { context in
            let todayKey = LimitBreakClock.dayKey(for: context.date)
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    headerView(title: "THE GUARDIAN", subtitle: "Daily habits for vitality & energy", icon: "heart.fill", color: Pillar.vitality.color)

                    VStack(alignment: .leading, spacing: 12) {
                        TextField("New daily habit...", text: $newHabitTitle)
                            .padding(12)
                            .background(LBTheme.inputBackground)
                            .foregroundColor(.white)
                            .cornerRadius(10)
                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(LBTheme.border, lineWidth: 1))

                        Stepper("Difficulty \(difficulty) • Base \(TaskXP.reward(difficulty: difficulty)) XP", value: $difficulty, in: 1...10)
                            .foregroundColor(.white)
                            .font(.subheadline.weight(.semibold))

                        Button {
                            if appModel.addHabit(title: newHabitTitle, scope: .vitality, kind: .build, difficulty: difficulty) {
                                newHabitTitle = ""
                                difficulty = 3
                            }
                        } label: {
                            Text("+ ADD HABIT")
                                .font(.subheadline.weight(.black))
                                .tracking(1.5)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .background(newHabitTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? LBTheme.border : Pillar.vitality.color)
                                .foregroundColor(.white)
                                .cornerRadius(10)
                        }
                        .disabled(newHabitTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                    .padding(16)
                    .lbCard()

                    if buildHabits.isEmpty {
                        emptyCard(message: "Add daily habits such as hydration, sleep, or mobility stretching.")
                    } else {
                        ForEach(buildHabits) { habit in
                            let doneToday = habit.lastAction(on: todayKey)?.status == .completed
                            let nextReward = habit.nextReward(on: todayKey)
                            HStack(spacing: 12) {
                                Button {
                                    if !doneToday { appModel.completeHabit(id: habit.id) }
                                } label: {
                                    Image(systemName: doneToday ? "checkmark.circle.fill" : "circle")
                                        .font(.title3)
                                        .foregroundColor(Pillar.vitality.color)
                                }
                                .disabled(doneToday)

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(habit.title)
                                        .font(.subheadline.weight(.bold))
                                        .foregroundColor(doneToday ? LBTheme.textMuted : .white)
                                    Text(doneToday ? "Checked in today • \(habit.streak)-day streak" : "Streak \(habit.streak)d • +\(nextReward) XP today")
                                        .font(.caption)
                                        .foregroundColor(Pillar.vitality.color)
                                }
                                Spacer()
                                Button {
                                    appModel.deleteHabit(id: habit.id)
                                } label: {
                                    Image(systemName: "trash").foregroundColor(LBTheme.textMuted)
                                }
                            }
                            .padding(14)
                            .lbCard()
                            .opacity(doneToday ? 0.6 : 1.0)
                        }
                    }
                }
                .padding(20)
            }
            .background(LBTheme.background.ignoresSafeArea())
        }
    }
}

// MARK: - Shared Helpers & Sheets

private func headerView(title: String, subtitle: String, icon: String, color: Color) -> some View {
    VStack(alignment: .leading, spacing: 4) {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.title2)
                .foregroundColor(color)
            Text(title)
                .font(.title2.weight(.black))
                .tracking(3)
                .foregroundColor(color)
        }
        Text(subtitle)
            .font(.caption)
            .foregroundColor(LBTheme.textSecondary)
    }
}

private func emptyCard(message: String) -> some View {
    Text(message)
        .font(.subheadline)
        .foregroundColor(LBTheme.textMuted)
        .frame(maxWidth: .infinity, alignment: .center)
        .padding(24)
        .lbCard()
}

struct AddEditQuestSheet: View {
    @ObservedObject var appModel: LimitBreakAppModel
    let defaultScope: TaskScope
    let existingTask: QuestTask?

    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var difficulty: Int

    init(appModel: LimitBreakAppModel, defaultScope: TaskScope, existingTask: QuestTask?) {
        self.appModel = appModel
        self.defaultScope = defaultScope
        self.existingTask = existingTask
        _title = State(initialValue: existingTask?.title ?? "")
        _difficulty = State(initialValue: existingTask?.difficulty ?? 5)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Quest") {
                    TextField("Quest title", text: $title, axis: .vertical)
                    Stepper("Difficulty: \(difficulty)", value: $difficulty, in: 1...10)
                    Text("Reward: +\(TaskXP.reward(difficulty: difficulty)) XP")
                        .foregroundColor(.secondary)
                }
            }
            .navigationTitle(existingTask == nil ? "New Quest" : "Edit Quest")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        let ok: Bool
                        if let existingTask {
                            ok = appModel.updateTask(id: existingTask.id, title: title, scope: defaultScope, difficulty: difficulty)
                        } else {
                            ok = appModel.addTask(title: title, scope: defaultScope, difficulty: difficulty)
                        }
                        if ok { dismiss() }
                    }
                    .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}

struct AddMentalQuestSheet: View {
    @ObservedObject var appModel: LimitBreakAppModel
    @Environment(\.dismiss) private var dismiss

    private struct ChapterDraft: Identifiable {
        let id = UUID()
        var title: String
    }

    @State private var title = ""
    @State private var difficulty = 5
    @State private var chapters: [ChapterDraft] = []

    var body: some View {
        NavigationStack {
            Form {
                Section("Mental Quest") {
                    TextField("What will you learn or build?", text: $title, axis: .vertical)
                    Stepper("Difficulty: \(difficulty)", value: $difficulty, in: 1...10)
                }

                Section("Chapters (Optional)") {
                    ForEach($chapters) { $chapter in
                        TextField("Chapter title", text: $chapter.title)
                    }
                    .onDelete { chapters.remove(atOffsets: $0) }

                    Button("Add Chapter") {
                        chapters.append(ChapterDraft(title: "Chapter \(chapters.count + 1)"))
                    }
                }
            }
            .navigationTitle("New Sage Quest")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        let built = chapters
                            .map { $0.title.trimmingCharacters(in: .whitespacesAndNewlines) }
                            .filter { !$0.isEmpty }
                            .map { TaskChapter(title: $0) }
                        if appModel.addTask(title: title, scope: .mental, difficulty: difficulty, chapters: built) {
                            dismiss()
                        }
                    }
                    .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}

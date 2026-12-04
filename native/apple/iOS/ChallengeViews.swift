import SwiftUI
import LimitBreakCore

struct ChallengeHubView: View {
    @ObservedObject var appModel: LimitBreakAppModel
    let onProfileTap: () -> Void

    var body: some View {
        if let profile = appModel.profile {
            let progress = ProgressionEngine.avatarLevelProgress(totalXP: profile.globalXP)
            let day = LimitBreakClock.challengeDay(startDayKey: profile.challengeStartDayKey, now: Date())
            let levelColor = LBTheme.levelColor(for: progress.currentLevel)

            ScrollView {
                VStack(spacing: 20) {
                    VStack(spacing: 4) {
                        Text("DAY \(min(max(1, day), ProgressionEngine.challengeDurationDays))")
                            .font(.caption.weight(.heavy))
                            .tracking(3)
                            .foregroundColor(LBTheme.textSecondary)
                        if day > ProgressionEngine.challengeDurationDays {
                            Text("CHALLENGE COMPLETE!")
                                .font(.subheadline.weight(.black))
                                .foregroundColor(LBTheme.gold)
                        }
                    }
                    .padding(.top, 8)

                    Button(action: onProfileTap) {
                        Image(progress.currentAssetName)
                            .resizable()
                            .scaledToFill()
                            .frame(maxWidth: .infinity)
                            .aspectRatio(1, contentMode: .fit)
                            .clipped()
                            .cornerRadius(16)
                            .overlay(
                                RoundedRectangle(cornerRadius: 16)
                                    .stroke(levelColor, lineWidth: 2)
                            )
                            .shadow(color: levelColor.opacity(0.45), radius: 14)
                    }
                    .accessibilityLabel("Open challenge profile")

                    VStack(spacing: 4) {
                        Text(profile.displayName.uppercased())
                            .font(.title2.weight(.black))
                            .tracking(4)
                            .foregroundColor(.white)
                        Text("LEVEL \(progress.currentLevel) / \(ProgressionEngine.totalAvatarLevels)")
                            .font(.caption.weight(.heavy))
                            .tracking(2)
                            .foregroundColor(levelColor)
                        Text(progress.message)
                            .font(.caption.italic())
                            .foregroundColor(LBTheme.textMuted)
                    }

                    // Evolution Progress Card
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(spacing: 12) {
                            Text("\(progress.currentLevel)")
                                .font(.headline.weight(.black))
                                .foregroundColor(.white)
                                .frame(width: 36, height: 36)
                                .background(levelColor)
                                .cornerRadius(10)
                            Text("EVOLUTION PROGRESS")
                                .font(.subheadline.weight(.heavy))
                                .tracking(1.5)
                                .foregroundColor(.white)
                            Spacer()
                            if !progress.isMaxLevel {
                                Text(String(format: "%.1f%%", progress.progressPercent))
                                    .font(.headline.weight(.black))
                                    .foregroundColor(levelColor)
                            }
                        }

                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(LBTheme.inputBackground)
                                Capsule()
                                    .fill(levelColor)
                                    .frame(width: max(8, geo.size.width * CGFloat(progress.progressPercent / 100.0)))
                            }
                        }
                        .frame(height: 10)

                        if progress.isMaxLevel {
                            Text("MAX EVOLUTION REACHED")
                                .font(.caption.weight(.bold))
                                .foregroundColor(levelColor)
                        } else if let nextLevel = progress.nextLevel {
                            Text("\(progress.xpInLevel) / \(progress.xpToNextLevel) XP to Level \(nextLevel)")
                                .font(.caption)
                                .foregroundColor(LBTheme.textMuted)
                        }
                    }
                    .padding(20)
                    .lbCard(border: levelColor.opacity(0.75))

                    // Evolution Timeline
                    VStack(alignment: .leading, spacing: 10) {
                        Text("EVOLUTION TIMELINE")
                            .font(.caption.weight(.heavy))
                            .tracking(2)
                            .foregroundColor(LBTheme.textSecondary)

                        HStack(spacing: 4) {
                            ForEach(ProgressionEngine.avatarLevels) { item in
                                let reached = progress.currentLevel >= item.level
                                let isCurrent = progress.currentLevel == item.level
                                VStack(spacing: 4) {
                                    Circle()
                                        .fill(reached ? LBTheme.levelColor(for: item.level) : LBTheme.border)
                                        .frame(width: isCurrent ? 14 : 9, height: isCurrent ? 14 : 9)
                                        .overlay(
                                            Circle().stroke(isCurrent ? Color.white : Color.clear, lineWidth: 2)
                                        )
                                    if isCurrent {
                                        Text("\(item.level)")
                                            .font(.system(size: 9, weight: .black))
                                            .foregroundColor(LBTheme.levelColor(for: item.level))
                                    }
                                }
                                .frame(maxWidth: .infinity)
                            }
                        }
                        .padding(.vertical, 14)
                        .padding(.horizontal, 8)
                        .lbCard(border: levelColor.opacity(0.6), cornerRadius: 12)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 32)
            }
            .background(LBTheme.background.ignoresSafeArea())
        }
    }
}

struct DailyChallengesView: View {
    @ObservedObject var appModel: LimitBreakAppModel
    @State private var isAddingHabit = false
    @State private var newHabitTitle = ""
    @State private var refreshedAt = Date()

    private var quitHabits: [TrackedHabit] {
        appModel.state.habits.filter { $0.kind == .quit }
    }

    var body: some View {
        TimelineView(.periodic(from: refreshedAt, by: 30)) { context in
            let now = context.date
            let todayKey = LimitBreakClock.dayKey(for: now)

            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("DAILY TASKS")
                            .font(.title.weight(.black))
                            .tracking(3)
                            .foregroundColor(.white)
                        Text("Complete core quests & track daily habits")
                            .font(.caption)
                            .foregroundColor(LBTheme.textSecondary)
                    }

                    // 4 Core Quests
                    VStack(alignment: .leading, spacing: 10) {
                        Text("15-DAY CHALLENGE CORE QUESTS")
                            .font(.caption.weight(.bold))
                            .tracking(2)
                            .foregroundColor(LBTheme.textSecondary)

                        ForEach(LimitBreakCatalog.coreQuests) { quest in
                            let done = appModel.isCoreQuestCompletedToday(questID: quest.id, now: now)
                            Button {
                                if !done { appModel.completeCoreQuest(questID: quest.id) }
                            } label: {
                                HStack(spacing: 12) {
                                    Circle()
                                        .fill(quest.pillar.color)
                                        .frame(width: 10, height: 10)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(quest.questDescription)
                                            .font(.subheadline.weight(.bold))
                                            .strikethrough(done)
                                            .foregroundColor(done ? LBTheme.textMuted : .white)
                                            .multilineTextAlignment(.leading)
                                        Text("+\(quest.xpReward) XP")
                                            .font(.caption.weight(.bold))
                                            .foregroundColor(quest.pillar.color)
                                    }
                                    Spacer()
                                    if done {
                                        Image(systemName: "checkmark.circle.fill")
                                            .foregroundColor(LBTheme.emerald)
                                            .font(.title3)
                                    }
                                }
                                .padding(14)
                                .lbCard(border: done ? LBTheme.emerald.opacity(0.4) : LBTheme.border)
                                .opacity(done ? 0.65 : 1.0)
                            }
                            .disabled(done)
                        }
                    }

                    // Quit Habit Streak Tracker
                    VStack(alignment: .leading, spacing: 10) {
                        Text("QUITTING A HABIT (STREAK TRACKER)")
                            .font(.caption.weight(.bold))
                            .tracking(2)
                            .foregroundColor(LBTheme.textSecondary)
                        Text("Add up to 2 habits to avoid. Checking off builds a streak bonus; slipping up resets your streak to 0.")
                            .font(.caption)
                            .foregroundColor(LBTheme.textMuted)

                        ForEach(quitHabits) { habit in
                            let todayAction = habit.lastAction(on: todayKey)
                            let nextXP = habit.nextReward(on: todayKey)

                            VStack(alignment: .leading, spacing: 12) {
                                HStack {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(habit.title)
                                            .font(.headline.weight(.bold))
                                            .foregroundColor(.white)
                                        Text("\(habit.streak) Day Streak")
                                            .font(.caption.weight(.bold))
                                            .foregroundColor(LBTheme.gold)
                                        Text(todayAction != nil ? "Acted today! Come back tomorrow." : "Avoid today for +\(nextXP) XP")
                                            .font(.caption.weight(.semibold))
                                            .foregroundColor(Color(hex: "#f4d03f"))
                                    }
                                    Spacer()
                                    Button {
                                        appModel.deleteHabit(id: habit.id)
                                    } label: {
                                        Image(systemName: "trash").foregroundColor(LBTheme.textMuted)
                                    }
                                }

                                if let todayAction {
                                    HStack(spacing: 8) {
                                        Image(systemName: todayAction.status == .completed ? "checkmark.circle.fill" : "xmark.circle.fill")
                                            .foregroundColor(todayAction.status == .completed ? LBTheme.emerald : LBTheme.crimson)
                                        Text(todayAction.status == .completed ? "Avoided today" : "Slipped up today")
                                            .font(.caption.weight(.bold))
                                            .foregroundColor(LBTheme.textSecondary)
                                    }
                                } else {
                                    HStack(spacing: 10) {
                                        Button {
                                            appModel.completeHabit(id: habit.id)
                                        } label: {
                                            Label("I AVOIDED IT", systemImage: "shield.checkmark.fill")
                                                .font(.caption.weight(.black))
                                                .frame(maxWidth: .infinity)
                                                .padding(.vertical, 10)
                                                .background(LBTheme.emerald)
                                                .foregroundColor(.black)
                                                .cornerRadius(8)
                                        }

                                        Button {
                                            appModel.failHabit(id: habit.id)
                                        } label: {
                                            Label("I SLIPPED UP", systemImage: "xmark.circle.fill")
                                                .font(.caption.weight(.black))
                                                .frame(maxWidth: .infinity)
                                                .padding(.vertical, 10)
                                                .background(LBTheme.crimson)
                                                .foregroundColor(.white)
                                                .cornerRadius(8)
                                        }
                                    }
                                }
                            }
                            .padding(16)
                            .lbCard()
                        }

                        if quitHabits.count < 2 && !isAddingHabit {
                            Button {
                                isAddingHabit = true
                            } label: {
                                Label(quitHabits.isEmpty ? "ADD HABIT TO QUIT" : "ADD ANOTHER HABIT", systemImage: "plus")
                                    .font(.caption.weight(.black))
                                    .tracking(1.2)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 14)
                                    .background(Color(hex: "#f4d03f"))
                                    .foregroundColor(.black)
                                    .cornerRadius(12)
                            }
                        }

                        if isAddingHabit && quitHabits.count < 2 {
                            VStack(spacing: 12) {
                                TextField("I will not...", text: $newHabitTitle)
                                    .padding(12)
                                    .background(LBTheme.inputBackground)
                                    .foregroundColor(.white)
                                    .cornerRadius(10)
                                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(LBTheme.border, lineWidth: 1))

                                HStack(spacing: 10) {
                                    Button {
                                        if appModel.addHabit(title: newHabitTitle, scope: .general, kind: .quit, difficulty: 10) {
                                            newHabitTitle = ""
                                            isAddingHabit = false
                                        }
                                    } label: {
                                        Text("START TRACKING")
                                            .font(.caption.weight(.black))
                                            .frame(maxWidth: .infinity)
                                            .padding(.vertical, 12)
                                            .background(Color(hex: "#f4d03f"))
                                            .foregroundColor(.black)
                                            .cornerRadius(10)
                                    }
                                    .disabled(newHabitTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                                    Button {
                                        newHabitTitle = ""
                                        isAddingHabit = false
                                    } label: {
                                        Text("CANCEL")
                                            .font(.caption.weight(.black))
                                            .padding(.horizontal, 18)
                                            .padding(.vertical, 12)
                                            .background(LBTheme.border)
                                            .foregroundColor(.white)
                                            .cornerRadius(10)
                                    }
                                }
                            }
                            .padding(16)
                            .lbCard()
                        }
                    }
                }
                .padding(20)
            }
            .background(LBTheme.background.ignoresSafeArea())
        }
    }
}

struct ReadingTabView: View {
    @ObservedObject var appModel: LimitBreakAppModel
    @State private var expandedSections: Set<String> = []
    @State private var readerItem: ReaderSelection?

    private struct ReaderSelection: Identifiable {
        let id = UUID()
        let taskID: String
        let chapter: BookChapter
        let isCompleted: Bool
    }

    private var bookTask: QuestTask? {
        appModel.state.tasks.first { $0.scope == .mental && $0.title == AtomicHabitsCatalog.bookTitle && !$0.isCompleted }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("READING")
                        .font(.title.weight(.black))
                        .tracking(3)
                        .foregroundColor(.white)
                    Text("Knowledge is the ultimate power-up")
                        .font(.caption)
                        .foregroundColor(LBTheme.textSecondary)
                }

                if let task = bookTask {
                    let completed = task.chapters.filter(\.isCompleted).count
                    let total = max(1, task.chapters.count)
                    let earned = task.chapters.filter(\.isCompleted).reduce(0) { $0 + ($1.xpReward ?? 0) }
                    let totalXP = task.chapters.reduce(0) { $0 + ($1.xpReward ?? 0) }

                    VStack(alignment: .leading, spacing: 14) {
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
                                Image(systemName: "trash").foregroundColor(LBTheme.textMuted)
                            }
                        }

                        ProgressView(value: Double(completed) / Double(total))
                            .tint(LBTheme.cyan)

                        HStack {
                            Text("\(completed)/\(total) chapters")
                                .font(.caption)
                                .foregroundColor(LBTheme.textSecondary)
                            Spacer()
                            Text("\(earned)/\(totalXP) XP")
                                .font(.caption.weight(.bold))
                                .foregroundColor(LBTheme.cyan)
                        }

                        ForEach(AtomicHabitsCatalog.sections) { section in
                            let isExpanded = expandedSections.contains(section.id)
                            let sectionDone = section.chapters.filter { ch in
                                task.chapters.first(where: { $0.id == ch.id })?.isCompleted == true
                            }.count

                            VStack(alignment: .leading, spacing: 8) {
                                Button {
                                    if isExpanded { expandedSections.remove(section.id) }
                                    else { expandedSections.insert(section.id) }
                                } label: {
                                    HStack {
                                        Text(section.title)
                                            .font(.subheadline.weight(.bold))
                                            .foregroundColor(sectionDone == section.chapters.count ? LBTheme.cyan : .white)
                                        Spacer()
                                        Text("\(sectionDone)/\(section.chapters.count)")
                                            .font(.caption.weight(.bold))
                                            .foregroundColor(LBTheme.textMuted)
                                        Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                                            .font(.caption)
                                            .foregroundColor(LBTheme.textMuted)
                                    }
                                    .padding(.vertical, 6)
                                }

                                if isExpanded {
                                    ForEach(section.chapters) { chapter in
                                        let done = task.chapters.first(where: { $0.id == chapter.id })?.isCompleted == true
                                        HStack(spacing: 10) {
                                            Button {
                                                if !done { appModel.completeChapter(taskID: task.id, chapterID: chapter.id) }
                                            } label: {
                                                Image(systemName: done ? "checkmark.square.fill" : "square")
                                                    .foregroundColor(done ? LBTheme.cyan : LBTheme.textMuted)
                                            }

                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(chapter.title)
                                                    .font(.caption)
                                                    .strikethrough(done)
                                                    .foregroundColor(done ? LBTheme.textMuted : .white)
                                                Text("+\(chapter.xpReward) XP")
                                                    .font(.caption2.weight(.bold))
                                                    .foregroundColor(LBTheme.cyan.opacity(0.8))
                                            }

                                            Spacer()

                                            Button("READ") {
                                                readerItem = ReaderSelection(taskID: task.id, chapter: chapter, isCompleted: done)
                                            }
                                            .font(.caption2.weight(.black))
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 6)
                                            .background(LBTheme.cyan.opacity(0.14))
                                            .foregroundColor(LBTheme.cyan)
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
                    .lbCard(border: LBTheme.cyan.opacity(0.35), background: LBTheme.surfaceElevated)
                } else {
                    VStack(spacing: 14) {
                        Image(systemName: "book.closed.fill")
                            .font(.system(size: 46))
                            .foregroundColor(LBTheme.cyan)
                        Text("ATOMIC HABITS")
                            .font(.title3.weight(.black))
                            .tracking(3)
                            .foregroundColor(.white)
                        Text("James Clear")
                            .font(.caption)
                            .foregroundColor(LBTheme.textMuted)
                        Text("Read 21 chapters across 6 sections and earn \(AtomicHabitsCatalog.totalBookXP) XP.")
                            .font(.subheadline)
                            .foregroundColor(LBTheme.textSecondary)
                            .multilineTextAlignment(.center)
                        Button {
                            appModel.startAtomicHabitsBook()
                        } label: {
                            Label("START READING", systemImage: "book.fill")
                                .font(.subheadline.weight(.black))
                                .tracking(1.5)
                                .padding(.horizontal, 26)
                                .padding(.vertical, 14)
                                .background(LBTheme.cyan)
                                .foregroundColor(.black)
                                .cornerRadius(12)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(28)
                    .lbCard(border: LBTheme.cyan.opacity(0.35), background: LBTheme.surfaceElevated)
                }
            }
            .padding(20)
        }
        .background(LBTheme.background.ignoresSafeArea())
        .fullScreenCover(item: $readerItem) { item in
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
}

struct MainTasksView: View {
    @ObservedObject var appModel: LimitBreakAppModel
    @State private var selectedPillar: Pillar?

    var body: some View {
        if let profile = appModel.profile {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("MAIN TASKS")
                            .font(.title.weight(.black))
                            .tracking(3)
                            .foregroundColor(.white)
                        Text("Complete milestones to advance your skill trees")
                            .font(.caption)
                            .foregroundColor(LBTheme.textSecondary)
                    }

                    ForEach(Pillar.allCases) { pillar in
                        let currentIndex = profile.progress(for: pillar)
                        let isMaxed = currentIndex >= 15
                        let tasks = LimitBreakCatalog.mainTasks[pillar] ?? []
                        let currentTaskText = isMaxed
                            ? "You have mastered this pillar's foundational tasks!"
                            : (tasks.indices.contains(currentIndex) ? tasks[currentIndex] : "")

                        VStack(alignment: .leading, spacing: 14) {
                            HStack {
                                Image(systemName: pillar.symbolName).foregroundColor(pillar.color)
                                Text("THE \(pillar.displayName.uppercased()) PILLAR")
                                    .font(.headline.weight(.black))
                                    .tracking(1.5)
                                    .foregroundColor(pillar.color)
                                Spacer()
                                Button("View Tree") {
                                    selectedPillar = pillar
                                }
                                .font(.caption.weight(.bold))
                                .foregroundColor(pillar.color)
                            }

                            VStack(alignment: .leading, spacing: 8) {
                                if !isMaxed {
                                    Text("TASK \(currentIndex + 1) OF 15")
                                        .font(.caption2.weight(.black))
                                        .tracking(1.5)
                                        .foregroundColor(pillar.color)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 4)
                                        .background(pillar.color.opacity(0.18))
                                        .clipShape(Capsule())
                                }
                                Text(currentTaskText)
                                    .font(.subheadline.weight(.medium))
                                    .foregroundColor(.white)
                            }
                            .padding(14)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.black.opacity(0.35))
                            .cornerRadius(12)

                            if isMaxed {
                                HStack {
                                    Image(systemName: "trophy.fill").foregroundColor(LBTheme.gold)
                                    Text("MASTERED")
                                        .font(.subheadline.weight(.black))
                                        .tracking(2)
                                        .foregroundColor(LBTheme.gold)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .background(LBTheme.gold.opacity(0.12))
                                .cornerRadius(10)
                            } else {
                                Button {
                                    appModel.completeMainTask(pillar: pillar)
                                } label: {
                                    Label("COMPLETE TASK (+50 XP)", systemImage: "checkmark.circle.fill")
                                        .font(.subheadline.weight(.black))
                                        .tracking(1)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 14)
                                        .background(pillar.color)
                                        .foregroundColor(.white)
                                        .cornerRadius(10)
                                }
                            }
                        }
                        .padding(18)
                        .lbCard(border: pillar.color.opacity(0.4))
                    }
                }
                .padding(20)
            }
            .background(LBTheme.background.ignoresSafeArea())
            .sheet(item: $selectedPillar) { pillar in
                SkillTreeDetailView(appModel: appModel, pillar: pillar)
            }
        }
    }
}

struct SkillTreeDetailView: View {
    @ObservedObject var appModel: LimitBreakAppModel
    let pillar: Pillar
    @Environment(\.dismiss) private var dismiss
    @State private var tab = 0

    var body: some View {
        let profile = appModel.profile
        let currentIndex = profile?.progress(for: pillar) ?? 0
        let tasks = LimitBreakCatalog.mainTasks[pillar] ?? []
        let pillarLevel = ProgressionEngine.calculatePillarLevel(xp: profile?.pillarXP[pillar] ?? 0)
        let trees = LimitBreakCatalog.skillTrees.filter { $0.pillar == pillar }

        NavigationStack {
            VStack(spacing: 12) {
                Picker("Section", selection: $tab) {
                    Text("15 Milestones").tag(0)
                    Text("Skill Trees").tag(1)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)

                ScrollView {
                    if tab == 0 {
                        VStack(spacing: 14) {
                            ForEach(Array(tasks.enumerated()), id: \.offset) { index, taskText in
                                let isCompleted = index < currentIndex
                                let isActive = index == currentIndex
                                HStack(alignment: .top, spacing: 12) {
                                    Image(systemName: isCompleted ? "checkmark.circle.fill" : (isActive ? "smallcircle.filled.circle.fill" : "lock.fill"))
                                        .foregroundColor(isCompleted || isActive ? pillar.color : LBTheme.textMuted)
                                        .padding(.top, 2)

                                    VStack(alignment: .leading, spacing: 6) {
                                        HStack {
                                            Text("TASK \(index + 1)")
                                                .font(.caption2.weight(.black))
                                                .foregroundColor(isCompleted || isActive ? pillar.color : LBTheme.textMuted)
                                            Spacer()
                                            if isActive {
                                                Button("COMPLETE") {
                                                    appModel.completeMainTask(pillar: pillar)
                                                }
                                                .font(.caption2.weight(.black))
                                                .padding(.horizontal, 12)
                                                .padding(.vertical, 5)
                                                .background(pillar.color)
                                                .foregroundColor(.white)
                                                .clipShape(Capsule())
                                            }
                                        }
                                        Text(taskText)
                                            .font(.subheadline)
                                            .strikethrough(isCompleted)
                                            .foregroundColor(isCompleted ? LBTheme.textMuted : (isActive ? .white : LBTheme.textSecondary))
                                    }
                                }
                                .padding(14)
                                .lbCard(border: isActive ? pillar.color : LBTheme.border)
                                .opacity(index > currentIndex ? 0.55 : 1.0)
                            }
                        }
                        .padding(16)
                    } else {
                        VStack(spacing: 16) {
                            ForEach(trees) { tree in
                                VStack(alignment: .leading, spacing: 10) {
                                    Text(tree.name.uppercased())
                                        .font(.headline.weight(.black))
                                        .foregroundColor(Color(hex: tree.accentHex))
                                    Text("Current \(pillar.displayName) Level: \(pillarLevel)")
                                        .font(.caption)
                                        .foregroundColor(LBTheme.textSecondary)

                                    ForEach(tree.nodes) { node in
                                        let unlocked = pillarLevel >= node.requiredLevel
                                        HStack {
                                            Image(systemName: unlocked ? "checkmark.seal.fill" : "lock.fill")
                                                .foregroundColor(unlocked ? Color(hex: tree.accentHex) : LBTheme.textMuted)
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(node.name).font(.subheadline.weight(.bold)).foregroundColor(.white)
                                                Text(node.description).font(.caption).foregroundColor(LBTheme.textSecondary)
                                            }
                                            Spacer()
                                            Text("Lv.\(node.requiredLevel)")
                                                .font(.caption.weight(.black))
                                                .foregroundColor(unlocked ? Color(hex: tree.accentHex) : LBTheme.textMuted)
                                        }
                                        .padding(12)
                                        .lbCard()
                                        .opacity(unlocked ? 1.0 : 0.55)
                                    }
                                }
                                .padding(16)
                                .lbCard()
                            }
                        }
                        .padding(16)
                    }
                }
            }
            .background(LBTheme.background.ignoresSafeArea())
            .navigationTitle("The \(pillar.displayName) Tree")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}

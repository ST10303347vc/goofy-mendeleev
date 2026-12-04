import SwiftUI
import Combine
import LimitBreakCore

struct WorkoutBuilderView: View {
    @ObservedObject var appModel: LimitBreakAppModel
    @Environment(\.dismiss) private var dismiss

    @State private var routineName = "New Training Routine"
    @State private var exercises: [RoutineExercise] = []
    @State private var searchText = ""
    @State private var showingLibrary = false

    private var filteredCatalog: [CatalogExercise] {
        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return LimitBreakCatalog.exercises }
        return LimitBreakCatalog.exercises.filter {
            $0.name.localizedCaseInsensitiveContains(trimmed) ||
            $0.muscleGroup.localizedCaseInsensitiveContains(trimmed)
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                TextField("Routine name", text: $routineName)
                    .padding(12)
                    .background(LBTheme.inputBackground)
                    .foregroundColor(.white)
                    .cornerRadius(10)
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Pillar.physical.color.opacity(0.6), lineWidth: 1))
                    .padding(.horizontal, 16)

                Picker("View", selection: $showingLibrary) {
                    Text("ROUTINE FLOW").tag(false)
                    Text("EXERCISE LIBRARY").tag(true)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)

                if showingLibrary {
                    VStack(spacing: 12) {
                        TextField("Search or type custom exercise...", text: $searchText)
                            .padding(12)
                            .background(LBTheme.surface)
                            .foregroundColor(.white)
                            .cornerRadius(10)
                            .padding(.horizontal, 16)

                        ScrollView {
                            VStack(spacing: 10) {
                                ForEach(filteredCatalog) { ex in
                                    Button {
                                        exercises.append(RoutineExercise(exerciseID: ex.id, sets: 3, reps: 10, order: exercises.count))
                                        searchText = ""
                                        showingLibrary = false
                                    } label: {
                                        HStack {
                                            VStack(alignment: .leading, spacing: 3) {
                                                Text(ex.name).font(.subheadline.weight(.bold)).foregroundColor(.white)
                                                Text("\(ex.muscleGroup.uppercased()) • RANK \(ex.difficultyRank.rawValue)")
                                                    .font(.caption2.weight(.bold)).foregroundColor(LBTheme.textSecondary)
                                            }
                                            Spacer()
                                            Image(systemName: "plus.circle.fill").foregroundColor(Pillar.physical.color)
                                        }
                                        .padding(14)
                                        .lbCard()
                                    }
                                }

                                let custom = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
                                if !custom.isEmpty {
                                    Button {
                                        exercises.append(RoutineExercise(exerciseID: "custom", customName: custom, sets: 3, reps: 10, order: exercises.count))
                                        searchText = ""
                                        showingLibrary = false
                                    } label: {
                                        HStack {
                                            VStack(alignment: .leading, spacing: 3) {
                                                Text("\"\(custom)\"").font(.subheadline.weight(.bold)).foregroundColor(.white)
                                                Text("CUSTOM EXERCISE").font(.caption2.weight(.bold)).foregroundColor(Pillar.physical.color)
                                            }
                                            Spacer()
                                            Image(systemName: "plus.circle.fill").foregroundColor(Pillar.physical.color)
                                        }
                                        .padding(14)
                                        .lbCard(border: Pillar.physical.color)
                                    }
                                }
                            }
                            .padding(.horizontal, 16)
                        }
                    }
                } else if exercises.isEmpty {
                    Spacer()
                    VStack(spacing: 14) {
                        Image(systemName: "dumbbell").font(.largeTitle).foregroundColor(LBTheme.textMuted)
                        Text("Add exercises from the library")
                            .font(.subheadline.weight(.bold))
                            .foregroundColor(LBTheme.textSecondary)
                        Button("OPEN LIBRARY") { showingLibrary = true }
                            .font(.caption.weight(.black))
                            .padding(.horizontal, 20)
                            .padding(.vertical, 10)
                            .lbCard(border: Pillar.physical.color)
                            .foregroundColor(Pillar.physical.color)
                    }
                    Spacer()
                } else {
                    List {
                        ForEach($exercises) { $item in
                            let title = item.exerciseID == "custom"
                                ? (item.customName ?? "Custom Exercise")
                                : (LimitBreakCatalog.exercise(id: item.exerciseID)?.name ?? "Exercise")
                            VStack(alignment: .leading, spacing: 10) {
                                Text(title)
                                    .font(.subheadline.weight(.bold))
                                    .foregroundColor(.white)
                                Stepper("Sets: \(item.sets)", value: $item.sets, in: 1...10)
                                Stepper("Reps: \(item.reps)", value: $item.reps, in: 1...100)
                            }
                            .listRowBackground(LBTheme.surface)
                        }
                        .onDelete { exercises.remove(atOffsets: $0) }
                        .onMove { exercises.move(fromOffsets: $0, toOffset: $1) }
                    }
                    .scrollContentBackground(.hidden)
                }
            }
            .padding(.top, 12)
            .background(LBTheme.background.ignoresSafeArea())
            .navigationTitle("Routine Builder")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    if !showingLibrary && !exercises.isEmpty {
                        EditButton()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        if appModel.saveCustomWorkout(name: routineName, exercises: exercises) {
                            dismiss()
                        }
                    }
                    .disabled(exercises.isEmpty || routineName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}

struct WorkoutSessionView: View {
    @ObservedObject var appModel: LimitBreakAppModel
    @Environment(\.dismiss) private var dismiss

    private enum Phase {
        case select, exerciseIntro, ready, performing, resting, encounter, finished
    }

    private struct ResolvedExercise {
        let routineExercise: RoutineExercise
        let name: String
        let description: String
        let rank: ExerciseRank
    }

    @State private var phase: Phase = .select
    @State private var selectedRoutine: WorkoutRoutine?
    @State private var resolvedExercises: [ResolvedExercise] = []
    @State private var currentExIndex = 0
    @State private var setsCompleted = 0
    @State private var restDurationSeconds = 90
    @State private var restTimeLeft = 90
    @State private var setSeconds = 0
    @State private var totalElapsedSeconds = 0
    @State private var totalXPEarned = 0
    @State private var comboCount = 0
    @State private var encounterBonus = 0
    @State private var currentQuote = LimitBreakCatalog.workoutQuotes.first ?? "Keep pushing."

    private let ticker = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    private var allRoutines: [WorkoutRoutine] {
        LimitBreakCatalog.presetWorkouts + appModel.state.customWorkouts
    }

    var body: some View {
        ZStack {
            LBTheme.background.ignoresSafeArea()
            switch phase {
            case .select:
                selectRoutineView
            case .exerciseIntro:
                introView
            case .ready:
                activeLoopWrapper { readyView }
            case .performing:
                activeLoopWrapper { performingView }
            case .resting:
                activeLoopWrapper { restingView }
            case .encounter:
                activeLoopWrapper { encounterView }
            case .finished:
                finishedView
            }
        }
        .onReceive(ticker) { _ in
            guard phase != .select && phase != .finished else { return }
            totalElapsedSeconds += 1
            if phase == .performing {
                setSeconds += 1
            } else if phase == .resting {
                if restTimeLeft > 1 {
                    restTimeLeft -= 1
                } else {
                    restTimeLeft = 0
                    finishRest()
                }
            }
        }
    }

    private var selectRoutineView: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Label("REST BETWEEN SETS", systemImage: "timer")
                                .font(.caption.weight(.bold))
                                .tracking(1.5)
                                .foregroundColor(LBTheme.cyan)
                            Spacer()
                            Text("\(restDurationSeconds)s")
                                .font(.headline.weight(.black))
                                .foregroundColor(LBTheme.cyan)
                        }
                        Slider(
                            value: Binding(
                                get: { Double(restDurationSeconds) },
                                set: { restDurationSeconds = Int($0) }
                            ),
                            in: 15...300,
                            step: 15
                        )
                        .tint(LBTheme.cyan)
                    }
                    .padding(16)
                    .lbCard()

                    ForEach(allRoutines) { routine in
                        let totalSets = routine.exercises.reduce(0) { $0 + $1.sets }
                        Button {
                            startRoutine(routine)
                        } label: {
                            HStack(spacing: 14) {
                                Image(systemName: "dumbbell.fill")
                                    .foregroundColor(Pillar.physical.color)
                                    .frame(width: 44, height: 44)
                                    .background(Pillar.physical.color.opacity(0.15))
                                    .cornerRadius(10)

                                VStack(alignment: .leading, spacing: 4) {
                                    Text(routine.name.uppercased())
                                        .font(.subheadline.weight(.black))
                                        .foregroundColor(.white)
                                    Text("\(routine.exercises.count) exercises • \(totalSets) sets")
                                        .font(.caption)
                                        .foregroundColor(LBTheme.textSecondary)
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .foregroundColor(LBTheme.textMuted)
                            }
                            .padding(16)
                            .lbCard()
                        }
                    }
                }
                .padding(20)
            }
            .background(LBTheme.background.ignoresSafeArea())
            .navigationTitle("Select Routine")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
        }
    }

    private var introView: some View {
        let current = resolvedExercises[safe: currentExIndex]
        return VStack(spacing: 20) {
            Spacer()
            if let current {
                Text("RANK \(current.rank.rawValue)")
                    .font(.caption.weight(.black))
                    .tracking(2)
                    .foregroundColor(LBTheme.cyan)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .background(LBTheme.cyan.opacity(0.14))
                    .cornerRadius(12)

                Text(current.name.uppercased())
                    .font(.largeTitle.weight(.black))
                    .foregroundColor(.white)
                    .multilineTextAlignment(.center)

                Text(current.description)
                    .font(.subheadline)
                    .foregroundColor(LBTheme.textSecondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)

                Text("\(current.routineExercise.sets) SETS × \(current.routineExercise.reps) REPS")
                    .font(.headline.weight(.black))
                    .tracking(2)
                    .foregroundColor(LBTheme.textSecondary)

                Button {
                    phase = .ready
                } label: {
                    Text("LET'S GO")
                        .font(.headline.weight(.black))
                        .tracking(2)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                        .background(Color.white)
                        .foregroundColor(.black)
                        .cornerRadius(12)
                }
                .padding(.top, 16)
            }
            Spacer()
        }
        .padding(24)
    }

    private func activeLoopWrapper<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        let total = max(1, resolvedExercises.count)
        let currentSets = Double(resolvedExercises[safe: currentExIndex]?.routineExercise.sets ?? 1)
        let pct = ((Double(currentExIndex) + (Double(setsCompleted) / max(1, currentSets))) / Double(total))

        return VStack(spacing: 18) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(selectedRoutine?.name.uppercased() ?? "WORKOUT")
                        .font(.subheadline.weight(.black))
                        .foregroundColor(.white)
                    Text("Exercise \(min(currentExIndex + 1, total)) / \(total)")
                        .font(.caption.weight(.bold))
                        .foregroundColor(LBTheme.textSecondary)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text("+\(totalXPEarned) XP")
                        .font(.subheadline.weight(.black))
                        .foregroundColor(LBTheme.gold)
                    Text(formatTime(totalElapsedSeconds))
                        .font(.caption.monospacedDigit())
                        .foregroundColor(LBTheme.textMuted)
                }
            }
            .padding(.horizontal, 20)

            ProgressView(value: min(1, max(0, pct)))
                .tint(LBTheme.cyan)
                .padding(.horizontal, 20)

            Spacer()
            content()
            Spacer()
        }
        .padding(.top, 20)
    }

    private var readyView: some View {
        let current = resolvedExercises[safe: currentExIndex]
        return VStack(spacing: 22) {
            if let current {
                Text(current.name.uppercased())
                    .font(.title2.weight(.black))
                    .foregroundColor(.white)
                    .multilineTextAlignment(.center)
                Text(current.description)
                    .font(.caption)
                    .foregroundColor(LBTheme.textSecondary)
                    .multilineTextAlignment(.center)

                Spacer()
                VStack(spacing: 4) {
                    Text("\(current.routineExercise.reps)")
                        .font(.system(size: 76, weight: .black))
                        .foregroundColor(LBTheme.cyan)
                    Text("TARGET REPS")
                        .font(.caption.weight(.black))
                        .tracking(2)
                        .foregroundColor(LBTheme.textMuted)
                }
                Spacer()

                Text("SET \(setsCompleted + 1) OF \(current.routineExercise.sets)")
                    .font(.caption.weight(.black))
                    .tracking(2)
                    .foregroundColor(LBTheme.textSecondary)

                Button {
                    setSeconds = 0
                    phase = .performing
                } label: {
                    Label("START SET", systemImage: "play.fill")
                        .font(.headline.weight(.black))
                        .tracking(2)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                        .background(LBTheme.cyan)
                        .foregroundColor(.black)
                        .cornerRadius(14)
                }
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, minHeight: 420)
        .lbCard(cornerRadius: 24)
        .padding(.horizontal, 20)
    }

    private var performingView: some View {
        let current = resolvedExercises[safe: currentExIndex]
        return VStack(spacing: 22) {
            if let current {
                Text(current.name.uppercased())
                    .font(.title2.weight(.black))
                    .foregroundColor(.white)
                Text("SET \(setsCompleted + 1)")
                    .font(.caption.weight(.black))
                    .tracking(2)
                    .foregroundColor(LBTheme.textSecondary)

                Spacer()
                VStack(spacing: 4) {
                    Text(formatTime(setSeconds))
                        .font(.system(size: 72, weight: .black, design: .monospaced))
                        .foregroundColor(LBTheme.cyan)
                    Text("TIME UNDER TENSION")
                        .font(.caption.weight(.black))
                        .tracking(2)
                        .foregroundColor(LBTheme.textMuted)
                }
                Spacer()

                Button {
                    completeSet()
                } label: {
                    Label("COMPLETE SET", systemImage: "checkmark.circle.fill")
                        .font(.headline.weight(.black))
                        .tracking(2)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                        .background(LBTheme.emerald)
                        .foregroundColor(.white)
                        .cornerRadius(14)
                }
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, minHeight: 420)
        .lbCard(cornerRadius: 24)
        .padding(.horizontal, 20)
    }

    private var restingView: some View {
        VStack(spacing: 22) {
            Text("RECOVER")
                .font(.title2.weight(.black))
                .tracking(4)
                .foregroundColor(.white)
            Text("\"\(currentQuote)\"")
                .font(.caption.italic())
                .foregroundColor(LBTheme.textSecondary)
                .multilineTextAlignment(.center)

            Spacer()
            Text(formatTime(restTimeLeft))
                .font(.system(size: 68, weight: .black, design: .monospaced))
                .foregroundColor(LBTheme.cyan)
            ProgressView(value: Double(restTimeLeft) / Double(max(1, restDurationSeconds)))
                .tint(LBTheme.cyan)
            Spacer()

            Button {
                finishRest()
            } label: {
                Text("SKIP REST")
                    .font(.headline.weight(.black))
                    .tracking(2)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(LBTheme.cyan, lineWidth: 1.5))
                    .foregroundColor(LBTheme.cyan)
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, minHeight: 420)
        .lbCard(cornerRadius: 24)
        .padding(.horizontal, 20)
    }

    private var encounterView: some View {
        VStack(spacing: 24) {
            Text("ELITE FOE")
                .font(.title.weight(.black))
                .tracking(3)
                .foregroundColor(Pillar.physical.color)

            Spacer()
            Text("Do 2 MORE REPS for DOUBLE XP!")
                .font(.title3.weight(.bold))
                .foregroundColor(.white)
                .multilineTextAlignment(.center)
            Spacer()

            HStack(spacing: 12) {
                Button {
                    setsCompleted += 1
                    comboCount = 0
                    startRest()
                } label: {
                    Text("FLEE")
                        .font(.subheadline.weight(.black))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Pillar.physical.color.opacity(0.5), lineWidth: 1))
                        .foregroundColor(LBTheme.textSecondary)
                }

                Button {
                    totalXPEarned += encounterBonus
                    comboCount += 2
                    setsCompleted += 1
                    startRest()
                } label: {
                    Label("FIGHT (+\(encounterBonus) XP)", systemImage: "bolt.fill")
                        .font(.subheadline.weight(.black))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                        .background(Pillar.physical.color)
                        .foregroundColor(.black)
                        .cornerRadius(12)
                }
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, minHeight: 420)
        .lbCard(border: Pillar.physical.color, background: Color(hex: "#2a0011"), cornerRadius: 24)
        .padding(.horizontal, 20)
    }

    private var finishedView: some View {
        let totalSets = resolvedExercises.reduce(0) { $0 + $1.routineExercise.sets }
        return VStack(spacing: 22) {
            Image(systemName: "trophy.fill")
                .font(.system(size: 60))
                .foregroundColor(LBTheme.gold)
            Text("SESSION CLEAR")
                .font(.title2.weight(.black))
                .tracking(3)
                .foregroundColor(.white)
            Text(selectedRoutine?.name.uppercased() ?? "")
                .font(.caption.weight(.bold))
                .tracking(2)
                .foregroundColor(LBTheme.textSecondary)

            VStack(spacing: 6) {
                Text("XP GAINED")
                    .font(.caption2.weight(.black))
                    .tracking(2)
                    .foregroundColor(LBTheme.textMuted)
                Text("+\(totalXPEarned)")
                    .font(.system(size: 46, weight: .black))
                    .foregroundColor(LBTheme.gold)
            }
            .frame(maxWidth: .infinity)
            .padding(18)
            .lbCard(border: LBTheme.gold.opacity(0.35), background: LBTheme.background)

            HStack(spacing: 10) {
                statBox(label: "TIME", value: formatTime(totalElapsedSeconds))
                statBox(label: "SETS", value: "\(totalSets)")
                statBox(label: "COMBO", value: "\(comboCount)x")
            }

            Button {
                appModel.logWorkoutSession(workoutName: selectedRoutine?.name ?? "Workout", xpEarned: totalXPEarned)
                dismiss()
            } label: {
                Text("COLLECT & FINISH")
                    .font(.headline.weight(.black))
                    .tracking(2)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                    .background(Color.white)
                    .foregroundColor(.black)
                    .cornerRadius(12)
            }
        }
        .padding(28)
        .lbCard(border: LBTheme.gold.opacity(0.4), cornerRadius: 24)
        .padding(24)
    }

    private func statBox(label: String, value: String) -> some View {
        VStack(spacing: 4) {
            Text(label).font(.caption2.weight(.black)).foregroundColor(LBTheme.textMuted)
            Text(value).font(.headline.weight(.black)).foregroundColor(.white)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .lbCard(background: LBTheme.background, cornerRadius: 12)
    }

    private func startRoutine(_ routine: WorkoutRoutine) {
        selectedRoutine = routine
        resolvedExercises = routine.exercises.sorted(by: { $0.order < $1.order }).map { item in
            if item.exerciseID == "custom" {
                return ResolvedExercise(
                    routineExercise: item,
                    name: item.customName ?? "Custom Exercise",
                    description: "Custom exercise routine block.",
                    rank: .C
                )
            }
            let detail = LimitBreakCatalog.exercise(id: item.exerciseID)
            return ResolvedExercise(
                routineExercise: item,
                name: detail?.name ?? "Exercise",
                description: detail?.description ?? "",
                rank: detail?.difficultyRank ?? .C
            )
        }
        currentExIndex = 0
        setsCompleted = 0
        totalElapsedSeconds = 0
        totalXPEarned = 0
        comboCount = 0
        phase = .exerciseIntro
    }

    private func completeSet() {
        guard let current = resolvedExercises[safe: currentExIndex] else { return }
        let streak = appModel.profile?.currentStreak ?? 0
        let setXP = ProgressionEngine.workoutSetXP(rank: current.rank, streak: streak, comboCount: comboCount)
        totalXPEarned += setXP
        comboCount += 1

        let isLastSet = setsCompleted >= current.routineExercise.sets - 1
        let isLastExercise = currentExIndex >= resolvedExercises.count - 1

        if !(isLastSet && isLastExercise) && Int.random(in: 1...100) <= 15 {
            encounterBonus = setXP
            phase = .encounter
        } else if isLastSet && isLastExercise {
            setsCompleted += 1
            phase = .finished
        } else {
            setsCompleted += 1
            startRest()
        }
    }

    private func startRest() {
        currentQuote = LimitBreakCatalog.workoutQuotes.randomElement() ?? currentQuote
        restTimeLeft = restDurationSeconds
        phase = .resting
    }

    private func finishRest() {
        guard let current = resolvedExercises[safe: currentExIndex] else { return }
        if setsCompleted >= current.routineExercise.sets {
            currentExIndex += 1
            setsCompleted = 0
            phase = currentExIndex < resolvedExercises.count ? .exerciseIntro : .finished
        } else {
            phase = .ready
        }
    }

    private func formatTime(_ total: Int) -> String {
        String(format: "%d:%02d", total / 60, total % 60)
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}

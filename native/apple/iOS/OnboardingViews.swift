import SwiftUI
import LimitBreakCore

struct OnboardingFlowView: View {
    @ObservedObject var appModel: LimitBreakAppModel

    @State private var step: Step = .name
    @State private var displayName = ""
    @State private var selectedSenseiID = "sensei_2"
    @State private var selectedExperience: ExperienceMode = .challenge
    @State private var selectedAppMode: AppMode = .full
    @State private var selectedPillars: [Pillar] = [.physical, .mental]

    private enum Step {
        case name
        case path
        case mode
    }

    var body: some View {
        ZStack {
            LBTheme.background.ignoresSafeArea()
            switch step {
            case .name:
                WelcomeNameView(
                    displayName: $displayName,
                    onContinue: { step = .path }
                )
            case .path:
                ChoosePathView(
                    displayName: displayName,
                    onSelectChallenge: { senseiID in
                        appModel.completeOnboarding(
                            displayName: displayName,
                            senseiID: senseiID,
                            experienceMode: .challenge,
                            appMode: .full,
                            enabledPillars: Pillar.allCases
                        )
                    },
                    onSelectFullApp: { senseiID in
                        selectedSenseiID = senseiID
                        selectedExperience = .tasks
                        step = .mode
                    },
                    onBack: { step = .name }
                )
            case .mode:
                AppModeSelectionView(
                    selectedMode: $selectedAppMode,
                    selectedPillars: $selectedPillars,
                    onConfirm: { pillars in
                        appModel.completeOnboarding(
                            displayName: displayName,
                            senseiID: selectedSenseiID,
                            experienceMode: selectedExperience,
                            appMode: selectedAppMode,
                            enabledPillars: pillars
                        )
                    },
                    onBack: { step = .path }
                )
            }
        }
    }
}

struct WelcomeNameView: View {
    @Binding var displayName: String
    let onContinue: () -> Void
    @FocusState private var focused: Bool

    private var trimmedName: String {
        displayName.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        VStack(spacing: 28) {
            Spacer()

            VStack(spacing: 10) {
                Text("LIMIT BREAK")
                    .font(.system(size: 34, weight: .black, design: .rounded))
                    .tracking(5)
                    .foregroundColor(.white)
                Text("LEVEL UP YOUR REAL LIFE")
                    .font(.caption.weight(.bold))
                    .tracking(3)
                    .foregroundColor(LBTheme.crimson)
            }

            VStack(alignment: .leading, spacing: 12) {
                Text("WARRIOR NAME")
                    .font(.caption.weight(.bold))
                    .tracking(2)
                    .foregroundColor(LBTheme.textSecondary)

                TextField("Enter your name", text: $displayName)
                    .textInputAutocapitalization(.words)
                    .autocorrectionDisabled()
                    .focused($focused)
                    .submitLabel(.continue)
                    .onSubmit {
                        if !trimmedName.isEmpty { onContinue() }
                    }
                    .padding(16)
                    .background(LBTheme.inputBackground)
                    .foregroundColor(.white)
                    .cornerRadius(12)
                    .overlay(
                        RoundedRectangle(cornerRadius: 12)
                            .stroke(trimmedName.isEmpty ? LBTheme.border : LBTheme.cyan, lineWidth: 1.5)
                    )
                    .accessibilityIdentifier("warriorNameField")

                Text("Stored privately on your device. No account required.")
                    .font(.footnote)
                    .foregroundColor(LBTheme.textMuted)
            }
            .padding(20)
            .lbCard()
            .padding(.horizontal, 24)

            Button {
                onContinue()
            } label: {
                Text("CONTINUE")
                    .font(.headline.weight(.black))
                    .tracking(2)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                    .background(trimmedName.isEmpty ? LBTheme.border : Color.white)
                    .foregroundColor(trimmedName.isEmpty ? LBTheme.textMuted : .black)
                    .cornerRadius(12)
            }
            .disabled(trimmedName.isEmpty)
            .padding(.horizontal, 24)
            .accessibilityIdentifier("continueNameButton")

            Spacer()
        }
        .onAppear { focused = true }
    }
}

struct ChoosePathView: View {
    let displayName: String
    let onSelectChallenge: (String) -> Void
    let onSelectFullApp: (String) -> Void
    let onBack: (() -> Void)?

    @State private var showingPasscodeSheet = false
    @State private var passcodeInput = ""
    @State private var passcodeError = ""
    @State private var showingLockedAlert = false
    @State private var lockedChapterName = ""

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                HStack {
                    if let onBack {
                        Button(action: onBack) {
                            Image(systemName: "chevron.left")
                                .font(.title3.weight(.bold))
                                .foregroundColor(.white)
                                .padding(10)
                                .background(LBTheme.surface)
                                .clipShape(Circle())
                        }
                    }
                    Spacer()
                }
                .padding(.horizontal, 20)

                VStack(spacing: 4) {
                    Text("CHOOSE YOUR")
                        .font(.system(size: 28, weight: .black))
                        .tracking(5)
                        .foregroundColor(.white)
                    Text("PATH")
                        .font(.system(size: 38, weight: .black))
                        .tracking(7)
                        .foregroundColor(LBTheme.crimson)
                    Text("Welcome, \(displayName). Select how you want to train.")
                        .font(.subheadline)
                        .foregroundColor(LBTheme.textSecondary)
                        .multilineTextAlignment(.center)
                        .padding(.top, 4)
                }
                .padding(.horizontal, 24)

                VStack(spacing: 16) {
                    // Chapter 1: 15-Day Challenge
                    if let xander = LimitBreakCatalog.senseis.first(where: { $0.id == "sensei_2" }) {
                        senseiCard(
                            sensei: xander,
                            badge: "CHAPTER 1 · 15-DAY CHALLENGE",
                            subtitle: "Daily core quests, Atomic Habits reader, quit streak & avatar evolution",
                            locked: false
                        ) {
                            onSelectChallenge(xander.id)
                        }
                    }

                    // Full 4-Pillar RPG Mode
                    Button {
                        onSelectFullApp("sensei_2")
                    } label: {
                        HStack(spacing: 16) {
                            ZStack {
                                Circle()
                                    .fill(LBTheme.cyan.opacity(0.15))
                                    .frame(width: 56, height: 56)
                                Image(systemName: "shield.lefthalf.filled")
                                    .font(.title2)
                                    .foregroundColor(LBTheme.cyan)
                            }
                            VStack(alignment: .leading, spacing: 4) {
                                Text("FULL 4-PILLAR RPG")
                                    .font(.headline.weight(.black))
                                    .tracking(1.5)
                                    .foregroundColor(LBTheme.cyan)
                                Text("Physical workouts, Mental deep work & timers, Wealth quests, and Vitality habits.")
                                    .font(.caption)
                                    .foregroundColor(LBTheme.textSecondary)
                                    .multilineTextAlignment(.leading)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .foregroundColor(LBTheme.cyan)
                        }
                        .padding(20)
                        .lbCard(border: LBTheme.cyan.opacity(0.6), background: LBTheme.surfaceElevated)
                    }

                    // Chapter 2 & 3 Preview Cards
                    ForEach(LimitBreakCatalog.senseis.filter { !$0.isAvailable }) { sensei in
                        senseiCard(
                            sensei: sensei,
                            badge: "CHAPTER \(sensei.chapterNumber) · COMING SOON",
                            subtitle: sensei.quote,
                            locked: true
                        ) {
                            lockedChapterName = sensei.name
                            showingLockedAlert = true
                        }
                    }

                    // Invite Only
                    if let secret = LimitBreakCatalog.senseis.first(where: { $0.requiresPasscode }) {
                        VStack(spacing: 14) {
                            HStack {
                                Rectangle().fill(LBTheme.border).frame(height: 1)
                                Text("INVITE ONLY")
                                    .font(.caption2.weight(.black))
                                    .tracking(3)
                                    .foregroundColor(LBTheme.crimson)
                                Rectangle().fill(LBTheme.border).frame(height: 1)
                            }
                            .padding(.top, 8)

                            Button {
                                passcodeInput = ""
                                passcodeError = ""
                                showingPasscodeSheet = true
                            } label: {
                                VStack(spacing: 10) {
                                    ZStack {
                                        Circle()
                                            .fill(LBTheme.gold)
                                            .frame(width: 64, height: 64)
                                        Text("?")
                                            .font(.title.weight(.black))
                                            .foregroundColor(.black)
                                    }
                                    Text(secret.name)
                                        .font(.title3.weight(.black))
                                        .tracking(3)
                                        .foregroundColor(LBTheme.gold)
                                    Text(secret.title)
                                        .font(.caption)
                                        .foregroundColor(LBTheme.textSecondary)
                                    Text(secret.quote)
                                        .font(.caption.italic())
                                        .foregroundColor(LBTheme.textMuted)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(24)
                                .background(Color(hex: "#111111"))
                                .cornerRadius(16)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 16)
                                        .stroke(style: StrokeStyle(lineWidth: 2, dash: [6]))
                                        .foregroundColor(LBTheme.gold.opacity(0.5))
                                )
                            }
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 40)
            }
            .padding(.top, 16)
        }
        .background(LBTheme.background.ignoresSafeArea())
        .alert("Chapter Locked", isPresented: $showingLockedAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("\(lockedChapterName) unlocks in a future chapter update. Start with Chapter 1 or Full 4-Pillar RPG today.")
        }
        .sheet(isPresented: $showingPasscodeSheet) {
            NavigationStack {
                VStack(spacing: 20) {
                    Text("LOCKED IN MODE")
                        .font(.title2.weight(.black))
                        .tracking(3)
                        .foregroundColor(LBTheme.gold)
                    Text("Enter passcode to unlock full classified mode")
                        .font(.subheadline)
                        .foregroundColor(LBTheme.textSecondary)

                    SecureField("Passcode", text: $passcodeInput)
                        .textInputAutocapitalization(.characters)
                        .multilineTextAlignment(.center)
                        .font(.title3.weight(.bold))
                        .padding(16)
                        .background(LBTheme.inputBackground)
                        .foregroundColor(.white)
                        .cornerRadius(10)
                        .overlay(
                            RoundedRectangle(cornerRadius: 10)
                                .stroke(passcodeError.isEmpty ? LBTheme.border : LBTheme.crimson, lineWidth: 1.5)
                        )

                    if !passcodeError.isEmpty {
                        Text(passcodeError)
                            .font(.caption.weight(.bold))
                            .foregroundColor(LBTheme.crimson)
                    }

                    Button {
                        if passcodeInput.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() == LimitBreakCatalog.secretModePasscode {
                            showingPasscodeSheet = false
                            onSelectFullApp("sensei_3")
                        } else {
                            passcodeError = "ACCESS DENIED"
                        }
                    } label: {
                        Text("UNLOCK")
                            .font(.headline.weight(.black))
                            .tracking(2)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(LBTheme.gold)
                            .foregroundColor(.black)
                            .cornerRadius(10)
                    }
                    Spacer()
                }
                .padding(24)
                .background(LBTheme.background.ignoresSafeArea())
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { showingPasscodeSheet = false }
                    }
                }
            }
            .presentationDetents([.medium])
        }
    }

    private func senseiCard(sensei: SenseiInfo, badge: String, subtitle: String, locked: Bool, action: @escaping () -> Void) -> some View {
        let accent = Color(hex: sensei.accentHex)
        return Button(action: action) {
            ZStack(alignment: .topLeading) {
                if let wallpaper = sensei.wallpaperAsset {
                    Image(wallpaper)
                        .resizable()
                        .scaledToFill()
                        .frame(maxWidth: .infinity, minHeight: 190, maxHeight: 220)
                        .clipped()
                        .overlay(Color.black.opacity(locked ? 0.65 : 0.45))
                } else {
                    LBTheme.surface
                        .frame(minHeight: 190)
                }

                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text(badge)
                            .font(.caption2.weight(.black))
                            .tracking(1.5)
                            .foregroundColor(accent)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Color.black.opacity(0.65))
                            .cornerRadius(8)
                        Spacer()
                        if locked {
                            Image(systemName: "lock.fill")
                                .foregroundColor(accent)
                                .padding(8)
                                .background(Color.black.opacity(0.6))
                                .clipShape(Circle())
                        }
                    }

                    Spacer()

                    Text(sensei.name.uppercased())
                        .font(.title2.weight(.black))
                        .tracking(3)
                        .foregroundColor(accent)
                    Text(sensei.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(.white)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundColor(.white.opacity(0.8))
                        .multilineTextAlignment(.leading)
                        .lineLimit(2)
                }
                .padding(20)
            }
            .frame(maxWidth: .infinity, minHeight: 190)
            .cornerRadius(16)
            .overlay(
                RoundedRectangle(cornerRadius: 16)
                    .stroke(accent.opacity(locked ? 0.3 : 0.8), lineWidth: locked ? 1 : 2)
            )
            .opacity(locked ? 0.8 : 1.0)
        }
    }
}

struct AppModeSelectionView: View {
    @Binding var selectedMode: AppMode
    @Binding var selectedPillars: [Pillar]
    let onConfirm: ([Pillar]) -> Void
    let onBack: (() -> Void)?

    private var canContinue: Bool {
        selectedMode != .custom || selectedPillars.count == 2
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                HStack {
                    if let onBack {
                        Button(action: onBack) {
                            Image(systemName: "chevron.left")
                                .font(.title3.weight(.bold))
                                .foregroundColor(.white)
                                .padding(10)
                                .background(LBTheme.surface)
                                .clipShape(Circle())
                        }
                    }
                    Spacer()
                }

                VStack(spacing: 6) {
                    Text("CONFIGURE")
                        .font(.title.weight(.black))
                        .tracking(4)
                        .foregroundColor(.white)
                    Text("Choose which life pillars you want active")
                        .font(.subheadline)
                        .foregroundColor(LBTheme.textSecondary)
                }

                VStack(spacing: 14) {
                    modeCard(
                        mode: .full,
                        title: "FULL MMORPG",
                        description: "Unlock all 4 pillars: Physical, Mental, Wealth, and Vitality.",
                        icon: "sparkles",
                        accent: LBTheme.cyan
                    )
                    modeCard(
                        mode: .tasksOnly,
                        title: "TASKS ONLY",
                        description: "Clean focus on Physical & Mental quests and workouts.",
                        icon: "checklist",
                        accent: .white
                    )
                    modeCard(
                        mode: .custom,
                        title: "CUSTOM BUILD",
                        description: "Pick any two pillars to focus your energy.",
                        icon: "slider.horizontal.3",
                        accent: LBTheme.gold
                    )
                }

                if selectedMode == .custom {
                    VStack(spacing: 12) {
                        Text("SELECT TWO PILLARS (\(selectedPillars.count)/2)")
                            .font(.caption.weight(.black))
                            .tracking(2)
                            .foregroundColor(LBTheme.gold)

                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                            ForEach(Pillar.allCases) { pillar in
                                let isSelected = selectedPillars.contains(pillar)
                                let isDisabled = !isSelected && selectedPillars.count >= 2
                                Button {
                                    if isSelected {
                                        selectedPillars.removeAll { $0 == pillar }
                                    } else if selectedPillars.count < 2 {
                                        selectedPillars.append(pillar)
                                    }
                                } label: {
                                    VStack(spacing: 8) {
                                        Image(systemName: pillar.symbolName)
                                            .font(.title2)
                                            .foregroundColor(isSelected ? pillar.color : LBTheme.textMuted)
                                        Text(pillar.displayName.uppercased())
                                            .font(.caption.weight(.black))
                                            .tracking(1.5)
                                            .foregroundColor(isSelected ? pillar.color : LBTheme.textSecondary)
                                    }
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 18)
                                    .lbCard(
                                        border: isSelected ? pillar.color : LBTheme.border,
                                        background: isSelected ? pillar.color.opacity(0.18) : LBTheme.surface,
                                        cornerRadius: 12
                                    )
                                    .opacity(isDisabled ? 0.35 : 1.0)
                                }
                                .disabled(isDisabled)
                            }
                        }
                    }
                }

                Button {
                    let finalPillars: [Pillar]
                    switch selectedMode {
                    case .tasksOnly: finalPillars = [.physical, .mental]
                    case .full: finalPillars = Pillar.allCases
                    case .custom: finalPillars = selectedPillars
                    }
                    onConfirm(finalPillars)
                } label: {
                    Text("CONFIRM PATH")
                        .font(.headline.weight(.black))
                        .tracking(2)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                        .background(canContinue ? Color.white : LBTheme.border)
                        .foregroundColor(canContinue ? .black : LBTheme.textMuted)
                        .cornerRadius(12)
                }
                .disabled(!canContinue)
                .padding(.top, 8)
            }
            .padding(24)
        }
        .background(LBTheme.background.ignoresSafeArea())
    }

    private func modeCard(mode: AppMode, title: String, description: String, icon: String, accent: Color) -> some View {
        let isSelected = selectedMode == mode
        return Button {
            selectedMode = mode
        } label: {
            HStack(spacing: 16) {
                ZStack {
                    Circle()
                        .fill(Color.white.opacity(0.06))
                        .frame(width: 48, height: 48)
                    Image(systemName: icon)
                        .font(.title3)
                        .foregroundColor(isSelected ? accent : LBTheme.textMuted)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(.headline.weight(.black))
                        .tracking(1.5)
                        .foregroundColor(isSelected ? accent : LBTheme.textSecondary)
                    Text(description)
                        .font(.caption)
                        .foregroundColor(LBTheme.textSecondary)
                        .multilineTextAlignment(.leading)
                }
                Spacer()
            }
            .padding(18)
            .lbCard(
                border: isSelected ? accent : LBTheme.border,
                background: isSelected ? LBTheme.surfaceElevated : LBTheme.surface
            )
        }
    }
}

import SwiftUI
import LimitBreakCore

@main
struct LimitBreakNativeApp: App {
    @StateObject private var appModel = LimitBreakAppModel()

    var body: some Scene {
        WindowGroup {
            RootRouterView(appModel: appModel)
                .preferredColorScheme(.dark)
        }
    }
}

struct RootRouterView: View {
    @ObservedObject var appModel: LimitBreakAppModel

    var body: some View {
        ZStack {
            LBTheme.background.ignoresSafeArea()

            if let error = appModel.loadError {
                loadErrorView(message: error)
            } else if appModel.profile == nil {
                OnboardingFlowView(appModel: appModel)
            } else if let profile = appModel.profile {
                MainShellView(appModel: appModel, profile: profile)
            }

            if let nextLevel = appModel.levelUpQueue.first {
                LevelUpOverlay(level: nextLevel) {
                    appModel.dismissCurrentLevelUp()
                }
                .zIndex(50)
            }

            if !appModel.unlockedBannerTitles.isEmpty {
                VStack {
                    HStack(spacing: 10) {
                        Image(systemName: "trophy.fill").foregroundColor(LBTheme.gold)
                        Text("Unlocked: \(appModel.unlockedBannerTitles.joined(separator: ", "))")
                            .font(.caption.weight(.bold))
                            .foregroundColor(.white)
                        Spacer()
                        Button("OK") { appModel.dismissAchievementBanner() }
                            .font(.caption.weight(.black))
                            .foregroundColor(LBTheme.gold)
                    }
                    .padding(14)
                    .lbCard(border: LBTheme.gold)
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    Spacer()
                }
                .zIndex(40)
            }
        }
        .alert("Could not save changes", isPresented: Binding(
            get: { appModel.actionError != nil },
            set: { if !$0 { appModel.actionError = nil } }
        )) {
            Button("OK") { appModel.actionError = nil }
        } message: {
            Text(appModel.actionError ?? "Please try again.")
        }
    }

    private func loadErrorView(message: String) -> some View {
        VStack(spacing: 18) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 44))
                .foregroundColor(LBTheme.gold)
            Text("Data could not be opened")
                .font(.title2.weight(.bold))
                .foregroundColor(.white)
            Text(message)
                .font(.subheadline)
                .foregroundColor(LBTheme.textSecondary)
                .multilineTextAlignment(.center)
            Text("Your saved file has been preserved untouched.")
                .font(.footnote)
                .foregroundColor(LBTheme.textMuted)
            Button("Retry") { appModel.load() }
                .buttonStyle(.borderedProminent)
        }
        .padding(28)
    }
}

struct MainShellView: View {
    @ObservedObject var appModel: LimitBreakAppModel
    let profile: UserProfile

    @State private var selectedModeForEdit: AppMode = .full
    @State private var selectedPillarsForEdit: [Pillar] = Pillar.allCases

    var body: some View {
        VStack(spacing: 0) {
            // Top Hub / Active / Profile Navigation Bar
            HStack(spacing: 8) {
                shellNavButton(title: "HUB", page: .hub)
                shellNavButton(
                    title: profile.experienceMode == .challenge ? "CHALLENGE" : "PILLARS",
                    page: .tabs
                )
                shellNavButton(title: "PROFILE", page: .profile)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(LBTheme.background)

            TabView(selection: $appModel.activeShellPage) {
                Group {
                    if profile.experienceMode == .challenge {
                        ChallengeHubView(appModel: appModel) {
                            appModel.activeShellPage = .profile
                        }
                    } else {
                        HubView(appModel: appModel) {
                            appModel.activeShellPage = .profile
                        }
                    }
                }
                .tag(ShellPage.hub)

                Group {
                    if profile.experienceMode == .challenge {
                        challengeTabView
                    } else {
                        pillarsTabView
                    }
                }
                .tag(ShellPage.tabs)

                ProfileView(appModel: appModel) {
                    appModel.activeShellPage = .tabs
                }
                .tag(ShellPage.profile)
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
        }
        .background(LBTheme.background.ignoresSafeArea())
        .sheet(isPresented: $appModel.showingPathPicker) {
            ChoosePathView(
                displayName: profile.displayName,
                onSelectChallenge: { senseiID in
                    appModel.updateProfile(senseiID: senseiID, experienceMode: .challenge, appMode: .full, enabledPillars: Pillar.allCases)
                    appModel.showingPathPicker = false
                    appModel.activeShellPage = .hub
                },
                onSelectFullApp: { senseiID in
                    appModel.updateProfile(senseiID: senseiID, experienceMode: .tasks)
                    appModel.showingPathPicker = false
                    selectedModeForEdit = profile.appMode
                    selectedPillarsForEdit = profile.enabledPillars
                    appModel.showingModePicker = true
                },
                onBack: { appModel.showingPathPicker = false }
            )
        }
        .sheet(isPresented: $appModel.showingModePicker) {
            AppModeSelectionView(
                selectedMode: $selectedModeForEdit,
                selectedPillars: $selectedPillarsForEdit,
                onConfirm: { pillars in
                    appModel.updateProfile(experienceMode: .tasks, appMode: selectedModeForEdit, enabledPillars: pillars)
                    appModel.showingModePicker = false
                    appModel.activeShellPage = .tabs
                },
                onBack: { appModel.showingModePicker = false }
            )
        }
        .onChange(of: appModel.showingModePicker) { isShowing in
            if isShowing {
                selectedModeForEdit = profile.appMode
                selectedPillarsForEdit = profile.enabledPillars
            }
        }
    }

    private func shellNavButton(title: String, page: ShellPage) -> some View {
        let isSelected = appModel.activeShellPage == page
        return Button {
            LBHaptics.selection(enabled: appModel.hapticsEnabled)
            withAnimation(.easeInOut(duration: 0.2)) {
                appModel.activeShellPage = page
            }
        } label: {
            Text(title)
                .font(.caption2.weight(.black))
                .tracking(1.5)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .background(isSelected ? LBTheme.surface : Color.clear)
                .foregroundColor(isSelected ? .white : LBTheme.textMuted)
                .cornerRadius(8)
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(isSelected ? LBTheme.border : Color.clear, lineWidth: 1)
                )
        }
    }

    private var challengeTabView: some View {
        TabView {
            DailyChallengesView(appModel: appModel)
                .tabItem { Label("Daily Quests", systemImage: "checklist") }
            ReadingTabView(appModel: appModel)
                .tabItem { Label("Reading", systemImage: "book.fill") }
            MainTasksView(appModel: appModel)
                .tabItem { Label("Main Tasks", systemImage: "star.fill") }
        }
        .tint(LBTheme.crimson)
    }

    private var pillarsTabView: some View {
        let activePillars = profile.enabledPillars.isEmpty ? Pillar.allCases : profile.enabledPillars
        return TabView {
            if activePillars.contains(.physical) {
                PhysicalPillarView(appModel: appModel)
                    .tabItem { Label("Physical", systemImage: Pillar.physical.symbolName) }
            }
            if activePillars.contains(.mental) {
                MentalPillarView(appModel: appModel)
                    .tabItem { Label("Mental", systemImage: Pillar.mental.symbolName) }
            }
            if activePillars.contains(.wealth) {
                WealthPillarView(appModel: appModel)
                    .tabItem { Label("Wealth", systemImage: Pillar.wealth.symbolName) }
            }
            if activePillars.contains(.vitality) {
                VitalityPillarView(appModel: appModel)
                    .tabItem { Label("Vitality", systemImage: Pillar.vitality.symbolName) }
            }
        }
        .tint(LBTheme.cyan)
    }
}

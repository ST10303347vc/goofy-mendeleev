import SwiftUI
import LimitBreakCore

@MainActor
final class ChallengeScreenModel: ObservableObject {
    @Published private(set) var challenge: OfflineChallenge?
    @Published private(set) var loadError: String?
    @Published var actionError: String?
    private var store: OfflineChallengeStore?

    init() { load() }
    func load() {
        do {
            let directory = try FileManager.default.url(for: .applicationSupportDirectory,
                in: .userDomainMask, appropriateFor: nil, create: true)
                .appendingPathComponent("LimitBreakNativePreview", isDirectory: true)
            store = try OfflineChallengeStore(fileURL: directory.appendingPathComponent("challenge-v1.json"))
            challenge = store?.challenge
            loadError = nil
        } catch { store = nil; loadError = error.localizedDescription }
    }
    func start() {
        do { try store?.start(); challenge = store?.challenge }
        catch { actionError = error.localizedDescription }
    }
    func complete(_ quest: ChallengeQuest) {
        do { try store?.complete(questID: quest.id); challenge = store?.challenge }
        catch { actionError = error.localizedDescription }
    }
}

@MainActor
struct ChallengeScreen: View {
    @StateObject private var model = ChallengeScreenModel()
    @Environment(\.scenePhase) private var scenePhase
    @State private var refreshedAt = Date()

    var body: some View {
        NavigationStack {
            Group {
                if let error = model.loadError {
                    VStack(spacing: 20) {
                        Text("Challenge could not be opened").font(.title2)
                        Text(error)
                        Button("Retry", action: model.load).buttonStyle(.borderedProminent)
                    }.padding()
                } else {
                    TimelineView(.periodic(from: refreshedAt, by: 30)) { context in
                        challengeList(now: context.date)
                    }
                }
            }
            .navigationTitle("15-day challenge")
            .onChange(of: scenePhase) { phase in
                if phase == .active { refreshedAt = Date() }
            }
            .alert("Could not save progress", isPresented: Binding(
                get: { model.actionError != nil }, set: { if !$0 { model.actionError = nil } }
            )) { Button("OK") { model.actionError = nil } }
            message: { Text(model.actionError ?? "Please try again.") }
        }
    }

    private func challengeList(now: Date) -> some View {
        List {
            Section {
                Text("Complete four core quests each day. Days reset at 00:00 UTC; missed days are not backfilled.")
                Text("Saved offline in this preview. Existing Challenge progress is not imported. Reading, skill trees and pillar XP are not included.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            if let challenge = model.challenge {
                let day = ChallengeRules.day(startedAt: challenge.startedAt, now: now)
                let clockBack = now < (challenge.completions.last?.completedAt ?? challenge.startedAt)
                Section("Progress") {
                    Text("\(challenge.earnedXP) local challenge XP · Avatar level \(ChallengeRules.avatarLevel(xp: challenge.earnedXP))")
                        .font(.headline).accessibilityIdentifier("challengeXP")
                    Text("\(challenge.completedDays) of 15 days with all quests complete")
                    ProgressView(value: Double(challenge.completedDays), total: 15)
                        .accessibilityLabel("Days with all quests complete")
                    if clockBack {
                        Text("Your device clock is before saved progress. Check the device date.")
                    } else if day > 15 {
                        Text("Your 15-day challenge has ended. Your progress remains saved.")
                    } else {
                        Text("Day \(max(1, day)) of 15")
                    }
                }
                if (1...15).contains(day) && !clockBack {
                    Section("Today's core quests") {
                        ForEach(ChallengeRules.quests) { quest in
                            VStack(alignment: .leading, spacing: 8) {
                                Text(quest.title).font(.headline)
                                Text("\(quest.reward) challenge XP").font(.subheadline)
                                if challenge.completed(questID: quest.id, on: day) {
                                    Label("Completed today", systemImage: "checkmark.circle.fill")
                                } else {
                                    Button("Complete quest") { model.complete(quest) }
                                        .frame(minHeight: 44)
                                        .accessibilityLabel("Complete \(quest.title)")
                                        .accessibilityIdentifier("completeChallenge_\(quest.id)")
                                }
                            }.padding(.vertical, 4)
                        }
                    }
                }
                Section("Daily history") {
                    ForEach(1...15, id: \.self) { number in
                        let count = challenge.completions.filter { $0.day == number }.count
                        Text("Day \(number): \(count)/4 quests · \(count == 4 ? "Complete" : number < day ? "Missed or partial" : number == day ? "Today" : "Upcoming")")
                    }
                }
            } else {
                Section {
                    Text("Start today").font(.headline)
                    Text("Starting counts today as day 1, even near UTC midnight. Your challenge runs through day 15.")
                    Button("Start 15-day challenge", action: model.start)
                        .buttonStyle(.borderedProminent).frame(minHeight: 44)
                        .accessibilityIdentifier("startChallenge")
                }
            }
        }
    }
}

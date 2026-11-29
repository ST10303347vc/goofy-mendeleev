import SwiftUI
import AppKit

private struct TrackerTask: Identifiable {
    let id: Int
    let title: String
    let completed: Bool
    let children: [TrackerTask]

    init(_ object: [String: Any]) throws {
        guard let id = object["id"] as? Int, let title = object["title"] as? String,
              let completed = object["completed"] as? NSNumber else {
            throw TrackerError.invalidResponse
        }
        self.id = id
        self.title = title
        self.completed = completed.boolValue
        self.children = try (object["sub_tasks"] as? [[String: Any]] ?? []).map(TrackerTask.init)
    }
}

private struct TrackerHabit: Identifiable {
    let id: Int
    let title: String
    let kind: String
    let streak: Int
    let checked: Bool
    let lapsed: Bool

    init(_ object: [String: Any]) throws {
        guard let id = object["id"] as? Int, let title = object["title"] as? String,
              let kind = object["kind"] as? String else {
            throw TrackerError.invalidResponse
        }
        self.id = id
        self.title = title
        self.kind = kind
        self.streak = (object["streak"] as? Int) ?? 0
        self.checked = (object["checked_today"] as? NSNumber)?.boolValue ?? false
        self.lapsed = (object["lapsed_today"] as? NSNumber)?.boolValue ?? false
    }
}

private enum TrackerError: LocalizedError {
    case invalidResponse
    case server(String)
    var errorDescription: String? {
        switch self {
        case .invalidResponse: return "The tracker returned an unexpected response."
        case .server(let message): return message
        }
    }
}

@MainActor
private final class TrackerModel: ObservableObject {
    @Published var tasks: [TrackerTask] = []
    @Published var habits: [TrackerHabit] = []
    @Published var waterML = 0
    private var loadedDay: String?
    @Published var waterCanTap = false
    @Published var habitTitle = ""
    @Published var habitKind = "build"
    @Published var repository = UserDefaults.standard.string(forKey: "nativePreviewRepository") ?? ""
    @Published var python = UserDefaults.standard.string(forKey: "nativePreviewPython") ?? ""
    @Published var title = ""
    @Published var message: String?
    @Published var busy = false
    @Published var connected = false
    private let backend = BackendHost.shared
    var backendRunning: Bool { backend.running }
    private let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.connectionProxyDictionary = [:]
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: configuration)
    }()

    init() {
        backend.onExit = { [weak self] in
            self?.connected = false
            self?.message = "The preview backend stopped. Start it again to continue."
        }
    }

    func chooseRepository() {
        let panel = NSOpenPanel()
        panel.title = "Choose the Goofy repository"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url { repository = url.path }
    }

    func choosePython() {
        let panel = NSOpenPanel()
        panel.title = "Choose a Python 3 executable with requirements.txt installed"
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.showsHiddenFiles = true
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url { python = url.path }
    }

    func start() async {
        guard !busy else { return }
        busy = true
        connected = false
        tasks = []; habits = []; waterML = 0; waterCanTap = false; loadedDay = nil
        defer { busy = false }
        do {
            guard !repository.isEmpty, !python.isEmpty else {
                throw TrackerError.server("Choose a repository and Python interpreter first.")
            }
            try await backend.start(BackendConfiguration(
                repository: URL(fileURLWithPath: repository, isDirectory: true),
                python: URL(fileURLWithPath: python), database: BackendConfiguration.previewDatabase))
            UserDefaults.standard.set(repository, forKey: "nativePreviewRepository")
            UserDefaults.standard.set(python, forKey: "nativePreviewPython")
            try await fetch()
            message = nil
        } catch { backend.stop(); message = error.localizedDescription }
    }

    func stop() {
        backend.stop()
        connected = false
        tasks = []; habits = []; waterML = 0; waterCanTap = false
    }

    private func request(_ path: String, method: String = "GET", body: [String: Any]? = nil) async throws -> Any {
        guard backend.running, let number = backend.port,
              let url = URL(string: "http://127.0.0.1:\(number)\(path)") else {
            throw TrackerError.server("Start the preview backend first.")
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 10
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw TrackerError.invalidResponse }
        let value = try JSONSerialization.jsonObject(with: data)
        guard (200..<300).contains(http.statusCode) else {
            let detail = (value as? [String: Any])?["error"] as? String ?? "Tracker request failed (\(http.statusCode))."
            throw TrackerError.server(detail)
        }
        return value
    }

    private func fetch() async throws {
        guard let values = try await request("/api/tasks") as? [[String: Any]] else {
            throw TrackerError.invalidResponse
        }
        guard let habitValues = try await request("/api/habits") as? [[String: Any]],
              let water = try await request("/api/water/today") as? [String: Any],
              let total = water["total_ml"] as? Int,
              let day = water["date"] as? String else { throw TrackerError.invalidResponse }
        let newTasks = try values.map(TrackerTask.init)
        let newHabits = try habitValues.map(TrackerHabit.init)
        tasks = newTasks
        habits = newHabits
        waterML = total
        waterCanTap = water["next_tier"] is [String: Any]
        loadedDay = day
        connected = true
    }

    private func localDay() -> String {
        BackendConfiguration.localDay(Date())
    }

    func refreshIfDayChanged() async {
        guard connected, !busy, loadedDay != localDay() else { return }
        await refresh()
    }

    /// Avoid applying a stale check-in or completion state to a new local day.
    private func ensureCurrentDay() async -> Bool {
        guard loadedDay == localDay() else {
            await refresh()
            if connected { message = "A new day has started. Review today's data and try again." }
            return false
        }
        return true
    }

    func refresh() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do { try await fetch(); message = nil }
        catch { connected = false; message = error.localizedDescription }
    }

    func create() async {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !busy, connected, !trimmed.isEmpty else { return }
        busy = true
        defer { busy = false }
        do {
            _ = try await request("/api/tasks", method: "POST", body: ["title": trimmed])
            title = ""
            try await fetch()
            message = nil
        } catch { connected = false; message = error.localizedDescription + " Reconnect and check saved changes before retrying." }
    }

    func setCompleted(_ task: TrackerTask) async {
        guard !busy, connected else { return }
        guard await ensureCurrentDay(), !busy, connected else { return }
        busy = true
        defer { busy = false }
        do {
            _ = try await request("/api/tasks/\(task.id)", method: "PUT", body: ["completed": !task.completed])
            try await fetch()
            message = nil
        } catch { connected = false; message = error.localizedDescription + " Reconnect and check saved changes before retrying." }
    }

    func createHabit() async {
        let trimmed = habitTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !busy, connected, !trimmed.isEmpty else { return }
        busy = true
        defer { busy = false }
        do {
            _ = try await request("/api/habits", method: "POST", body: ["title": trimmed, "kind": habitKind])
            habitTitle = ""
            try await fetch()
            message = nil
        } catch { connected = false; message = error.localizedDescription + " Reconnect and check saved changes before retrying." }
    }

    func updateHabit(_ habit: TrackerHabit) async {
        guard !busy, connected else { return }
        guard await ensureCurrentDay(), !busy, connected else { return }
        busy = true
        defer { busy = false }
        do {
            if habit.kind == "build" {
                _ = try await request("/api/habits/\(habit.id)/check-in", method: "PUT", body: ["checked": !habit.checked])
            } else {
                _ = try await request("/api/habits/\(habit.id)/fumble", method: "POST")
            }
            try await fetch()
            message = nil
        } catch { connected = false; message = error.localizedDescription + " Reconnect and check saved changes before retrying." }
    }

    func addWater() async {
        guard !busy, connected else { return }
        guard await ensureCurrentDay(), !busy, connected else { return }
        busy = true
        defer { busy = false }
        do {
            _ = try await request("/api/water/tap", method: "POST")
            try await fetch()
            message = nil
        } catch { connected = false; message = error.localizedDescription + " Reconnect and check saved changes before retrying." }
    }
}

private struct TaskRow: View {
    let task: TrackerTask
    @ObservedObject var model: TrackerModel
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Button { Task { await model.setCompleted(task) } } label: {
                    Image(systemName: task.completed ? "checkmark.circle.fill" : "circle")
                }
                .buttonStyle(.plain)
                .accessibilityLabel(task.completed ? "Mark \(task.title) incomplete" : "Complete \(task.title)")
                .disabled(model.busy || !model.connected)
                Text(task.title).strikethrough(task.completed)
            }
            ForEach(task.children) { child in
                TaskRow(task: child, model: model).padding(.leading, 20)
            }
        }
    }
}

private struct ContentView: View {
    @StateObject private var model = TrackerModel()
    @State private var lapseHabit: TrackerHabit?
    @Environment(\.scenePhase) private var scenePhase
    private let refreshTimer = Timer.publish(every: 30, on: .main, in: .common).autoconnect()
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Tasks").font(.largeTitle.bold())
            Text("Native preview · Separate local database")
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Button("Repository…") { model.chooseRepository() }
                    Text(model.repository.isEmpty ? "Choose this repository" : model.repository)
                        .lineLimit(1).truncationMode(.middle).textSelection(.enabled)
                }
                HStack {
                    Button("Python…") { model.choosePython() }
                    Text(model.python.isEmpty ? "Choose Python 3 with Flask installed" : model.python)
                        .lineLimit(1).truncationMode(.middle).textSelection(.enabled)
                }
            }.disabled(model.busy || model.backendRunning)
            HStack {
                Button(model.backendRunning ? "Restart preview" : "Start preview") { Task { await model.start() } }
                Button("Refresh") { Task { await model.refresh() } }.disabled(!model.backendRunning)
                Button("Stop") { model.stop() }.disabled(!model.backendRunning)
                if model.busy { ProgressView().controlSize(.small) }
            }.disabled(model.busy)
            Text("Preview data: \(BackendConfiguration.previewDatabase.path)")
                .font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
            if let message = model.message {
                Text(message).foregroundStyle(.red).textSelection(.enabled)
            }
            TabView {
                VStack {
                    HStack {
                        TextField("New task", text: $model.title).onSubmit { Task { await model.create() } }
                        Button("Add") { Task { await model.create() } }
                            .disabled(!model.connected || model.busy || model.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }.disabled(!model.connected)
                    List(model.tasks) { task in TaskRow(task: task, model: model) }
                }.tabItem { Label("Tasks", systemImage: "checklist") }
                VStack {
                    HStack {
                        TextField("New habit", text: $model.habitTitle)
                        Picker("Habit kind", selection: $model.habitKind) {
                            Text("Build").tag("build")
                            Text("Quit").tag("quit")
                        }.frame(width: 130)
                        Button("Add") { Task { await model.createHabit() } }
                            .disabled(model.habitTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }.disabled(!model.connected || model.busy)
                    List(model.habits) { habit in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(habit.title)
                                Text("\(habit.kind == "build" ? "Build" : "Quit") · \(habit.streak) days")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if habit.kind == "build" {
                                Button(habit.checked ? "Undo today" : "Check in") { Task { await model.updateHabit(habit) } }
                            } else {
                                Button(habit.lapsed ? "Lapse recorded" : "Record lapse") { lapseHabit = habit }
                                    .disabled(habit.lapsed)
                            }
                        }.disabled(!model.connected || model.busy)
                    }
                }.tabItem { Label("Habits", systemImage: "calendar.badge.checkmark") }
                VStack(alignment: .leading, spacing: 16) {
                    Text("Today's water").font(.title2)
                    Text(model.connected ? "\(model.waterML) mL" : "Connect to see today's total")
                        .font(.largeTitle)
                    Button(model.connected && !model.waterCanTap ? "Daily target reached" : "Add 150 mL") { Task { await model.addWater() } }
                        .disabled(!model.connected || model.busy || !model.waterCanTap)
                    Spacer()
                }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .padding().tabItem { Label("Water", systemImage: "drop") }
            }
        }
        .padding(20)
        .frame(minWidth: 500, minHeight: 400)
        .onReceive(refreshTimer) { _ in Task { await model.refreshIfDayChanged() } }
        .onChange(of: scenePhase) { phase in
            if phase == .active { Task { await model.refreshIfDayChanged() } }
        }
        .alert("Record a lapse?", isPresented: Binding(
            get: { lapseHabit != nil }, set: { if !$0 { lapseHabit = nil } }
        ), presenting: lapseHabit) { habit in
            Button("Record lapse", role: .destructive) { Task { await model.updateHabit(habit) }; lapseHabit = nil }
            Button("Cancel", role: .cancel) { lapseHabit = nil }
        } message: { habit in
            Text("This resets the streak for \(habit.title).")
        }
    }
}

@main
private struct GoofyNativeMac: App {
    @NSApplicationDelegateAdaptor(PreviewAppDelegate.self) private var delegate
    var body: some Scene { Window("Goofy Mendeleev Tasks", id: "preview") { ContentView() } }
}

@MainActor
private final class PreviewAppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationWillTerminate(_ notification: Notification) { BackendHost.shared.stop() }
}

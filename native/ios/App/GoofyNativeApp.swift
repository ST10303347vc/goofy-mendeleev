import SwiftUI
import Combine
import GoofyCore
import UniformTypeIdentifiers

@main struct GoofyNativeApp: App {
    @StateObject private var model = GoofyModel()
    @Environment(\.scenePhase) private var scenePhase
    private let timer = Timer.publish(every: 30, on: .main, in: .common).autoconnect()
    var body: some Scene {
        WindowGroup {
            Group {
                if let loadError = model.loadError {
                    VStack(spacing: 20) {
                        Image(systemName: "externaldrive.badge.exclamationmark").font(.largeTitle)
                        Text("Your tracker could not open").font(.title2)
                        Text(loadError).foregroundStyle(.secondary)
                        Text("The saved file has been preserved.").font(.footnote)
                        Button("Retry") { model.load() }.buttonStyle(.borderedProminent)
                    }.padding(28)
                } else {
                    TabView {
                        NavigationStack { TodayScreen(model: model) }.tabItem { Label("Today", systemImage: "sun.max") }
                        NavigationStack { TasksScreen(model: model) }.tabItem { Label("Tasks", systemImage: "checklist") }
                        NavigationStack { ArchiveScreen(model: model) }.tabItem { Label("Archive", systemImage: "clock.arrow.circlepath") }
                    }
                }
            }
            .tint(GoofyTheme.indigo)
            .alert("Could not save", isPresented: Binding(get: { model.error != nil }, set: { if !$0 { model.error = nil } })) {
                Button("OK") { model.error = nil }
            } message: { Text(model.error ?? "Please try again.") }
            .onChange(of: scenePhase) { phase in if phase == .active { model.refresh() } }
            .onReceive(timer) { _ in if scenePhase == .active { model.refresh() } }
        }
    }
}

@MainActor final class GoofyModel: ObservableObject {
    @Published private(set) var state = TrackerState()
    @Published private(set) var now = Date()
    @Published var error: String?
    @Published var loadError: String?
    private(set) var store: GoofyStore?
    init() { load() }
    func load() {
        do {
            let support = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            var file = support.appendingPathComponent("Goofy iPhone", isDirectory: true).appendingPathComponent("tracker-v1.json")
            #if DEBUG
            let arguments = ProcessInfo.processInfo.arguments
            if let index = arguments.firstIndex(of: "-goofy-ui-testing"), arguments.indices.contains(index + 1), let token = UUID(uuidString: arguments[index + 1]) {
                // UI tests can only select their own UUID-named sandbox store.
                let caches = try FileManager.default.url(for: .cachesDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
                file = caches.appendingPathComponent("Goofy UI Tests").appendingPathComponent(token.uuidString).appendingPathComponent("tracker.json")
            }
            #endif
            let store = try GoofyStore(fileURL: file)
            self.store = store; state = store.state; now = Date(); loadError = nil
        } catch { loadError = error.localizedDescription; store = nil }
    }
    @discardableResult func perform(_ action: (GoofyStore) throws -> Void) -> Bool {
        guard let store else { return false }
        do { try action(store); state = store.state; now = Date(); return true }
        catch { self.error = error.localizedDescription; return false }
    }
    func refresh() { if store != nil && error == nil { perform { try $0.refresh() } } }
    var today: String { store?.dayKey(now) ?? GoofyStore.dayKey(now) }
    func children(_ id: UUID? = nil) -> [TrackerTask] { state.tasks.filter { $0.parentID == id } }
    func progress(_ task: TrackerTask) -> Int { store?.progress(for: task) ?? 0 }
    func streak(_ habit: BuildHabit) -> Int { store?.habitStreak(habit, now: now) ?? 0 }
}

enum GoofyTheme {
    static let paper = Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(red: 27/255, green: 26/255, blue: 25/255, alpha: 1) : UIColor(red: 248/255, green: 247/255, blue: 243/255, alpha: 1) })
    static let indigo = Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(red: 166/255, green: 177/255, blue: 1, alpha: 1) : UIColor(red: 57/255, green: 75/255, blue: 182/255, alpha: 1) })
}
struct PaperCard: ViewModifier {
    func body(content: Content) -> some View { content.padding(18).frame(maxWidth: .infinity, alignment: .leading).background(GoofyTheme.paper).overlay(RoundedRectangle(cornerRadius: 6).stroke(.primary.opacity(0.14))).cornerRadius(6) }
}
extension View { func paperCard() -> some View { modifier(PaperCard()) } }
struct BackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

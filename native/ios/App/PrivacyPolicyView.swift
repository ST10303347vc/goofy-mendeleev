import SwiftUI
import WebKit
import UniformTypeIdentifiers
import GoofyCore

struct PrivacyPolicyView: View {
    var body: some View {
        Group {
            if let url = Bundle.main.url(forResource: "Privacy", withExtension: "html") {
                LocalPrivacyDocument(url: url).accessibilityIdentifier("privacyPolicyDocument")
            } else { ScrollView { Text("The bundled privacy policy could not be opened. Your data stays on this iPhone. No account or server is required. You can export a private backup or erase all app data in About and data.").padding() } }
        }.navigationTitle("Privacy policy").navigationBarTitleDisplayMode(.inline)
    }
}
private struct LocalPrivacyDocument: UIViewRepresentable {
    let url: URL
    func makeCoordinator() -> Coordinator { Coordinator(url: url) }
    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.navigationDelegate = context.coordinator
        view.loadFileURL(url, allowingReadAccessTo: url)
        return view
    }
    func updateUIView(_ view: WKWebView, context: Context) {}
    final class Coordinator: NSObject, WKNavigationDelegate {
        let url: URL
        init(url: URL) { self.url = url }
        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            let target = navigationAction.request.url
            decisionHandler(target?.isFileURL == true && target?.standardizedFileURL.path == url.standardizedFileURL.path ? .allow : .cancel)
        }
    }
}

struct RestoreBackupControl: View {
    @ObservedObject var model: GoofyModel
    @State private var importing = false
    @State private var pending: Data?
    var body: some View {
        Button { importing = true } label: { Label("Restore iPhone backup", systemImage: "square.and.arrow.down") }
            .accessibilityIdentifier("restoreBackupButton")
            .fileImporter(isPresented: $importing, allowedContentTypes: [.json], allowsMultipleSelection: false) { result in
                do {
                    guard let url = try result.get().first else { return }
                    let access = url.startAccessingSecurityScopedResource(); defer { if access { url.stopAccessingSecurityScopedResource() } }
                    let handle = try FileHandle(forReadingFrom: url); defer { try? handle.close() }
                    guard let data = try handle.read(upToCount: 64 * 1_024 * 1_024 + 1), data.count <= 64 * 1_024 * 1_024 else { throw TrackerError.invalidData }
                    pending = data
                } catch { model.error = error.localizedDescription }
            }
            .alert("Replace this iPhone's tracker?", isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }), presenting: pending) { data in
                Button("Cancel", role: .cancel) { pending = nil }
                Button("Restore backup", role: .destructive) { model.restoreBackup(data); pending = nil }
            } message: { _ in
                Text("Restore replaces all current tracker records after validation. The previous files are preserved privately for recovery and may retain deleted text. Individual deletion will not erase those recovery copies. Erase all data removes them. External exports remain under your control.")
            }
    }
}
struct EraseAllControl: View {
    @ObservedObject var model: GoofyModel
    @State private var confirming = false
    var body: some View {
        Button("Erase all data", role: .destructive) { confirming = true }.accessibilityIdentifier("eraseAllDataButton")
            .alert("Erase all Goofy data on this iPhone?", isPresented: $confirming) {
                Button("Cancel", role: .cancel) {}
                Button("Erase all data", role: .destructive) { model.eraseAll() }.accessibilityIdentifier("confirmEraseAllData")
            } message: { Text("Deletes tasks, habits, water, points, journal text, archive, plans, guided workouts, fitness and muscle logs, and internal recovery copies. This cannot be undone. Exported backups outside the app are not deleted.") }
    }
}
struct DataRecoveryView: View {
    @ObservedObject var model: GoofyModel
    let error: String
    var body: some View {
        NavigationStack {
            List {
                Section {
                    Label("Your tracker could not open", systemImage: "externaldrive.badge.exclamationmark").font(.headline)
                    Text(error)
                    Text("The original saved files are preserved. A backup is validated before replacing anything. An unreadable store is never reset automatically.").font(.footnote)
                    Button("Retry") { model.load() }
                }
                Section("Recovery") { RestoreBackupControl(model: model); EraseAllControl(model: model) }
                Section { NavigationLink("Privacy policy") { PrivacyPolicyView() } }
            }.navigationTitle("Recover tracker")
        }
    }
}

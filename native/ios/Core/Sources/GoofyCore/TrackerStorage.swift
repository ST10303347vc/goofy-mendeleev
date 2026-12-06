import Foundation
import Darwin

public struct PersistenceMetrics: Sendable {
    public let bytesWritten: Int
    public let elapsedMilliseconds: Double
}

/// Portable backups are self-contained TrackerState JSON. Local history uses immutable chunks.
/// The manifest is the sole commit point. New chunks never replace an existing chunk.
final class TrackerStorage {
    struct Manifest: Codable {
        var schemaVersion = 2
        var storageVersion = 1
        var state: TrackerState
        var chunkIDs: [UUID]
        var namespace: UUID
    }
    let url: URL
    private var expected: Data?
    private var namespace = UUID()
    private var chunks: [UUID: [Activity]] = [:]
    private var previousHistory: [Activity] = []
    var beforeManifestCommit: (() throws -> Void)?
    private(set) var cleanupWarning: String?
    init(url: URL) { self.url = url }
    private var directory: URL { url.deletingLastPathComponent().appendingPathComponent("history-" + namespace.uuidString, isDirectory: true) }
    private func chunkURL(_ id: UUID) -> URL { directory.appendingPathComponent(id.uuidString + ".json") }

    func load() throws -> (TrackerState, Bool)? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let data = try Data(contentsOf: url); expected = data
        let raw = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        if raw?["storageVersion"] != nil {
            guard let raw else { throw TrackerError.invalidData }
            try BackupValidation.keys(raw, allowed: ["schemaVersion", "storageVersion", "state", "chunkIDs", "namespace"])
            let manifest = try JSONDecoder().decode(Manifest.self, from: data)
            guard manifest.schemaVersion == 2, manifest.storageVersion == 1, manifest.state.schemaVersion == 2,
                  manifest.state.history.isEmpty,
                  Set(manifest.chunkIDs).count == manifest.chunkIDs.count else { throw TrackerError.invalidData }
            try BackupValidation.checkState(try JSONSerialization.data(withJSONObject: raw["state"] as Any))
            namespace = manifest.namespace
            var byID: [UUID: Activity] = [:]
            for id in manifest.chunkIDs {
                let bytes = try Data(contentsOf: chunkURL(id))
                guard let array = try JSONSerialization.jsonObject(with: bytes) as? [[String: Any]] else { throw TrackerError.invalidData }
                for item in array { try BackupValidation.activity(item) }
                let entries = try JSONDecoder().decode([Activity].self, from: bytes)
                guard !entries.isEmpty, entries.count <= 128 else { throw TrackerError.invalidData }
                for entry in entries {
                    guard byID.updateValue(entry, forKey: entry.id) == nil else { throw TrackerError.invalidData }
                }
                chunks[id] = entries
            }
            var state = manifest.state; state.history = manifest.chunkIDs.flatMap { chunks[$0] ?? [] }
            previousHistory = state.history
            try Self.protectDirectory(url.deletingLastPathComponent())
            return (state, false)
        }
        try BackupValidation.checkState(data)
        return (try JSONDecoder().decode(TrackerState.self, from: data), true)
    }

    func save(_ state: TrackerState) throws -> PersistenceMetrics {
        let began = Date()
        let fm = FileManager.default
        if fm.fileExists(atPath: url.path) {
            guard let expected, try Data(contentsOf: url) == expected else { throw TrackerError.storeChanged }
        } else if expected != nil { throw TrackerError.storeChanged }
        try Self.protectDirectory(url.deletingLastPathComponent())
        try Self.protectDirectory(directory)
        let historyUnchanged = previousHistory == state.history
        let firstIDs = Dictionary(uniqueKeysWithValues: chunks.compactMap { id, items in items.first.map { ($0.id, id) } })
        var retained: [UUID: [Activity]] = [:], orderedIDs: [UUID] = []
        var created: [UUID] = [], written = 0, position = 0
        func reusable(at index: Int) -> UUID? {
            guard index < state.history.count, let id = firstIDs[state.history[index].id], let entries = chunks[id],
                  historyUnchanged || entries.count == 128,
                  index + entries.count <= state.history.count,
                  Array(state.history[index..<(index + entries.count)]) == entries else { return nil }
            return id
        }
        do {
            while position < state.history.count {
                if let id = reusable(at: position), let entries = chunks[id] {
                    retained[id] = entries; orderedIDs.append(id); position += entries.count
                } else {
                    let start = position; position += 1
                    while position < state.history.count && position - start < 128 && reusable(at: position) == nil { position += 1 }
                    let id = UUID(), entries = Array(state.history[start..<position])
                    let bytes = try JSONEncoder().encode(entries)
                    try Self.writeProtected(bytes, to: chunkURL(id)); created.append(id); retained[id] = entries; orderedIDs.append(id)
                    written += bytes.count
                }
            }
            var small = state; small.history = []
            let manifest = Manifest(state: small, chunkIDs: orderedIDs, namespace: namespace)
            let bytes = try JSONEncoder().encode(manifest)
            try beforeManifestCommit?()
            try Self.writeProtected(bytes, to: url)
            expected = bytes; written += bytes.count
        } catch {
            for id in created { try? fm.removeItem(at: chunkURL(id)) }
            throw error
        }
        let obsolete = Set(chunks.keys).subtracting(retained.keys)
        chunks = retained; previousHistory = state.history
        cleanupWarning = nil
        for id in obsolete {
            do { try fm.removeItem(at: chunkURL(id)) }
            catch { cleanupWarning = "Some obsolete archive files could not be removed. Use Erase all data to retry permanent removal." }
        }
        return PersistenceMetrics(bytesWritten: written, elapsedMilliseconds: Date().timeIntervalSince(began) * 1_000)
    }

    /// Explicit replacement retains the prior manifest only when requested for recovery.
    func replace(_ state: TrackerState, preserveOriginal: Bool, allowExternalChange: Bool = false) throws -> PersistenceMetrics {
        var preservedURL: URL?
        if FileManager.default.fileExists(atPath: url.path) {
            let original = try Data(contentsOf: url)
            guard allowExternalChange || expected == original else { throw TrackerError.storeChanged }
            if preserveOriginal {
                let copy = url.deletingLastPathComponent().appendingPathComponent("preserved-" + UUID().uuidString + ".json")
                try Self.writeProtected(original, to: copy); preservedURL = copy
            }
            expected = original
        } else { expected = nil }
        let oldNamespace = namespace, oldChunks = chunks, oldHistory = previousHistory
        namespace = UUID(); chunks = [:]; previousHistory = []
        do { return try save(state) }
        catch { namespace = oldNamespace; chunks = oldChunks; previousHistory = oldHistory; if let preservedURL { try? FileManager.default.removeItem(at: preservedURL) }; throw error }
    }
    func cleanupOrphans() {
        let fm = FileManager.default
        func remove(_ file: URL) {
            do { try fm.removeItem(at: file) }
            catch { cleanupWarning = "Some obsolete private files could not be removed. Retry Erase recovery copies in About and data." }
        }
        let root = url.deletingLastPathComponent()
        guard let files = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) else { return }
        var retainedNamespaces: Set<UUID> = [namespace]
        for file in files where file.lastPathComponent.hasPrefix("preserved-") {
            guard let data = try? Data(contentsOf: file), let raw = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
            if let text = raw["namespace"] as? String, let id = UUID(uuidString: text) { retainedNamespaces.insert(id) }
        }
        for file in files {
            let name = file.lastPathComponent
            if name.hasPrefix("history-"), let id = UUID(uuidString: String(name.dropFirst(8))), !retainedNamespaces.contains(id) { remove(file) }
            if name.hasPrefix(".pending-"), UUID(uuidString: String(name.dropFirst(9))) != nil { remove(file) }
        }
        for file in (try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? [] {
            if let id = UUID(uuidString: file.deletingPathExtension().lastPathComponent), chunks[id] == nil { remove(file) }
            else if file.lastPathComponent.hasPrefix(".pending-") { remove(file) }
        }
    }
    func eraseRemnants() {
        let fm = FileManager.default
        cleanupWarning = nil
        guard let files = try? fm.contentsOfDirectory(at: url.deletingLastPathComponent(), includingPropertiesForKeys: nil) else { return }
        let currentPath = directory.standardizedFileURL.path
        for file in files {
            let name = file.lastPathComponent
            let recovery = name.hasPrefix("preserved-") && file.pathExtension == "json" && UUID(uuidString: String(file.deletingPathExtension().lastPathComponent.dropFirst(10))) != nil
            let oldHistory = name.hasPrefix("history-") && UUID(uuidString: String(name.dropFirst(8))) != nil && file.standardizedFileURL.path != currentPath
            guard recovery || oldHistory else { continue }
            do { try fm.removeItem(at: file) }
            catch { cleanupWarning = "Some preserved recovery files could not be removed. Retry erasing recovery copies." }
        }
    }

    var hasRecoveryCopies: Bool {
        ((try? FileManager.default.contentsOfDirectory(atPath: url.deletingLastPathComponent().path)) ?? []).contains { $0.hasPrefix("preserved-") }
    }
    static func protectDirectory(_ url: URL) throws {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        var values = URLResourceValues(); values.isExcludedFromBackup = true
        var target = url; try target.setResourceValues(values)
        #if os(iOS)
        try FileManager.default.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: url.path)
        #else
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
        #endif
    }
    static func writeProtected(_ data: Data, to url: URL) throws {
        let temporary = url.deletingLastPathComponent().appendingPathComponent(".pending-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: temporary) }
        try data.write(to: temporary, options: .withoutOverwriting)
        #if os(iOS)
        try FileManager.default.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: temporary.path)
        #else
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: temporary.path)
        #endif
        let handle = try FileHandle(forWritingTo: temporary); try handle.synchronize(); try handle.close()
        guard rename(temporary.path, url.path) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
    }
}

/// Reject unknown backup data at every modeled boundary instead of silently dropping it.
enum BackupValidation {
    static func keys(_ value: [String: Any], allowed: Set<String>) throws {
        guard Set(value.keys).isSubset(of: allowed) else { throw TrackerError.newerVersion }
    }
    static func object(_ value: Any?, allowed: Set<String>) throws -> [String: Any]? {
        guard let value, !(value is NSNull) else { return nil }
        guard let value = value as? [String: Any] else { throw TrackerError.invalidData }
        try keys(value, allowed: allowed); return value
    }
    static func checkState(_ data: Data) throws {
        guard data.count <= 64 * 1_024 * 1_024 else { throw TrackerError.backupTooLarge }
        guard let raw = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let version = raw["schemaVersion"] as? Int, [1, 2].contains(version) else { throw TrackerError.newerVersion }
        var required: Set<String> = ["schemaVersion", "tasks", "habits", "waterML", "reflections", "history", "points"]
        if version == 2 { required.formUnion(["workoutExerciseProgress", "muscleLogs", "calendarTimeZoneIdentifier"]) }
        guard required.allSatisfy({ raw[$0] != nil && !(raw[$0] is NSNull) }) else { throw TrackerError.invalidData }
        if version == 2 {
            guard let zone = raw["calendarTimeZoneIdentifier"] as? String, TimeZone(identifier: zone) != nil else { throw TrackerError.invalidData }
        }
        try keys(raw, allowed: required.union(["lastRefreshDay", "muscleLogs", "workoutExerciseProgress", "guidedWorkout", "calendarTimeZoneIdentifier", "privacyMigrationNotice", "fitnessVisible", "liveActivityEnabled", "restAlertsEnabled", "weightEntries", "weightTargetKG", "weightUnit"]))
        for key in ["fitnessVisible", "liveActivityEnabled", "restAlertsEnabled"] where raw[key] is NSNull { throw TrackerError.invalidData }
        for key in ["weightEntries", "weightUnit"] where raw[key] is NSNull { throw TrackerError.invalidData }
        for value in raw["weightEntries"] as? [[String: Any]] ?? [] { try keys(value, allowed: ["id", "day", "kilograms"]) }
        for value in raw["tasks"] as? [[String: Any]] ?? [] { try keys(value, allowed: ["id", "title", "notes", "parentID", "repeatInterval", "priority", "completed", "completedAt", "completionPoints"]) }
        for value in raw["habits"] as? [[String: Any]] ?? [] { try keys(value, allowed: ["id", "title", "checkIns"]) }
        for value in raw["history"] as? [[String: Any]] ?? [] { try activity(value) }
        for value in (raw["workoutExerciseProgress"] as? [String: [String: Any]] ?? [:]).values {
            try keys(value, allowed: ["day", "sessionID", "exerciseID", "targetSets", "status", "undo"])
            _ = try object(value["status"], allowed: ["completedSets", "isComplete"])
            for undo in value["undo"] as? [[String: Any]] ?? [] {
                try keys(undo, allowed: ["previous", "order"])
                _ = try object(undo["previous"], allowed: ["completedSets", "isComplete"])
            }
        }
        if let guide = try object(raw["guidedWorkout"], allowed: ["session", "scheduledDay", "phase", "exerciseIndex", "setNumber", "remainingSeconds", "durationSeconds", "secondsPerSet", "secondsBothSides", "soundEnabled", "proposedSets", "skippedIntervals", "elapsedSeconds", "isPaused", "voiceEnabled", "restDeadline"]) { try session(guide["session"]) }
    }
    static func activity(_ value: [String: Any]) throws {
        try keys(value, allowed: ["id", "date", "title", "detail", "points", "kind", "workout", "subjectID", "journalDay"])
        if let receipt = try object(value["workout"], allowed: ["session", "day", "status", "minutes", "effort", "notes", "marksMusclesTrained", "trackedExercises"]) {
            try session(receipt["session"])
            for value in receipt["trackedExercises"] as? [[String: Any]] ?? [] { try keys(value, allowed: ["exerciseID", "targetSets", "completedSets", "isComplete"]) }
        }
    }
    static func session(_ raw: Any?) throws {
        if let session = try object(raw, allowed: ["id", "title", "summary", "exercises", "muscles", "optional", "recovery"]) {
            for value in session["exercises"] as? [[String: Any]] ?? [] { try keys(value, allowed: ["id", "title", "prescription", "plannedSets", "repetitionDescription"]) }
        }
    }
}

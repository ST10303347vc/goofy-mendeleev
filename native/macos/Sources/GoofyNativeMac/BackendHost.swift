import Foundation
import Darwin

enum BackendLaunchError: LocalizedError {
    case invalid(String)
    var errorDescription: String? {
        switch self { case .invalid(let message): return message }
    }
}

struct BackendConfiguration {
    let repository: URL
    let python: URL
    let database: URL

    /// Match the backend's local calendar date rather than UTC date strings.
    static func localDay(_ date: Date, timeZone: TimeZone = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    static var previewDatabase: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Goofy Native Mac Preview", isDirectory: true)
            .appendingPathComponent("tracker.db")
    }

    func validate() throws {
        let files = FileManager.default
        guard files.fileExists(atPath: repository.appendingPathComponent("backend/server.py").path) else {
            throw BackendLaunchError.invalid("Choose the repository folder containing backend/server.py.")
        }
        guard files.isExecutableFile(atPath: python.path) else {
            throw BackendLaunchError.invalid("Choose an executable Python 3 interpreter, such as .venv/bin/python3.")
        }
        // Refuse links so this dedicated preview path cannot redirect to a real database.
        guard database.standardizedFileURL == database.resolvingSymlinksInPath().standardizedFileURL else {
            throw BackendLaunchError.invalid("The preview database path contains a symbolic link. Use an unlinked preview directory.")
        }
        if files.fileExists(atPath: database.path),
           let count = try files.attributesOfItem(atPath: database.path)[.referenceCount] as? NSNumber,
           count.intValue > 1 {
            throw BackendLaunchError.invalid("The preview database must not be a hard link.")
        }
    }

    func environment(inheriting environment: [String: String]) -> [String: String] {
        var result = environment
        result["GOOFY_DB_PATH"] = database.path
        result.removeValue(forKey: "GOOFY_DESKTOP_ACCESS")
        result.removeValue(forKey: "PYTHONPATH")
        result.removeValue(forKey: "PYTHONHOME")
        result["PYTHONNOUSERSITE"] = "1"
        return result
    }
}

/// Owns only its child process. No port discovery or connection to an existing server.
@MainActor
final class BackendHost {
    static let shared = BackendHost()
    private var process: Process?
    private var input: Pipe?
    private var output: Pipe?
    private var errors: Pipe?
    private var pendingOutput = ""
    private var diagnostic = ""
    private(set) var port: Int?
    var onExit: (() -> Void)?
    var running: Bool { process?.isRunning == true && port != nil }

    static func readyPort(_ line: String) -> Int? {
        guard line.hasPrefix("READY "), let value = Int(line.dropFirst(6)), (1...65535).contains(value) else { return nil }
        return value
    }

    func start(_ configuration: BackendConfiguration, timeout: TimeInterval = 25) async throws {
        stop()
        try configuration.validate()
        let child = Process()
        let stdin = Pipe(), stdout = Pipe(), stderr = Pipe()
        child.executableURL = configuration.python
        child.arguments = ["-u", "-m", "backend.server", "--port", "0", "--managed"]
        child.currentDirectoryURL = configuration.repository
        child.environment = configuration.environment(inheriting: ProcessInfo.processInfo.environment)
        child.standardInput = stdin
        child.standardOutput = stdout
        child.standardError = stderr
        pendingOutput = ""
        diagnostic = ""
        process = child
        input = stdin
        output = stdout
        errors = stderr
        stdout.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else { handle.readabilityHandler = nil; return }
            Task { @MainActor [weak self] in
                guard let self, self.process === child else { return }
                self.pendingOutput += String(decoding: data, as: UTF8.self)
                while let end = self.pendingOutput.firstIndex(of: "\n") {
                    let line = String(self.pendingOutput[..<end]).trimmingCharacters(in: .whitespacesAndNewlines)
                    self.pendingOutput.removeSubrange(...end)
                    if self.port == nil { self.port = Self.readyPort(line) }
                }
                self.pendingOutput = String(self.pendingOutput.suffix(4096))
            }
        }
        stderr.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else { handle.readabilityHandler = nil; return }
            Task { @MainActor [weak self] in
                guard let self, self.process === child else { return }
                self.diagnostic = String((self.diagnostic + String(decoding: data, as: UTF8.self)).suffix(4096))
            }
        }
        child.terminationHandler = { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.process === child else { return }
                child.terminationHandler = nil
                self.port = nil
                self.onExit?()
            }
        }
        do {
            try child.run()
            // Foundation closes the parent's unused Pipe ends when launching.
            // Holding stdin's write end keeps --managed alive until stop/parent exit.
            let deadline = Date().addingTimeInterval(timeout)
            while port == nil {
                try Task.checkCancellation()
                guard child.isRunning else {
                    throw BackendLaunchError.invalid("Python stopped before startup (exit \(child.terminationStatus)). Install requirements.txt into the selected interpreter.\n\(diagnostic)")
                }
                guard Date() < deadline else { throw BackendLaunchError.invalid("Python startup timed out.\n\(diagnostic)") }
                try await Task.sleep(nanoseconds: 100_000_000)
            }
        } catch {
            stop()
            throw error
        }
    }

    func stop() {
        let child = process
        child?.terminationHandler = nil
        process = nil
        port = nil
        output?.fileHandleForReading.readabilityHandler = nil
        errors?.fileHandleForReading.readabilityHandler = nil
        input?.fileHandleForWriting.closeFile()
        // --managed normally exits after EOF. Bound shutdown so an unresponsive child
        // cannot hold the native app open; signals target only the owned PID.
        if let child, child.isRunning {
            let deadline = Date().addingTimeInterval(1.5)
            while child.isRunning && Date() < deadline { Thread.sleep(forTimeInterval: 0.02) }
            if child.isRunning {
                child.terminate()
                let deadline = Date().addingTimeInterval(0.3)
                while child.isRunning && Date() < deadline { Thread.sleep(forTimeInterval: 0.02) }
                if child.isRunning { kill(child.processIdentifier, SIGKILL) }
            }
        }
        output?.fileHandleForReading.closeFile()
        errors?.fileHandleForReading.closeFile()
        input = nil
        output = nil
        errors = nil
    }
}

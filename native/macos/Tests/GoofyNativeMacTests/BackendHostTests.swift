import XCTest
@testable import GoofyNativeMac

final class BackendHostTests: XCTestCase {
    func testLocalDayUsesDeviceTimezoneAcrossMidnight() throws {
        let date = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-03-28T23:30:00Z"))
        let berlin = try XCTUnwrap(TimeZone(identifier: "Europe/Berlin"))
        let utc = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        XCTAssertEqual(BackendConfiguration.localDay(date, timeZone: berlin), "2026-03-29")
        XCTAssertEqual(BackendConfiguration.localDay(date, timeZone: utc), "2026-03-28")
    }
    private func fixture(script: String) throws -> (BackendConfiguration, URL) {
        let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
            .appendingPathComponent("goofy-host-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("backend"), withIntermediateDirectories: true)
        try Data().write(to: root.appendingPathComponent("backend/server.py"))
        let python = root.appendingPathComponent("fake python")
        try Data(("#!/bin/sh\n" + script).utf8).write(to: python)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: python.path)
        return (BackendConfiguration(repository: root, python: python,
                                     database: root.appendingPathComponent("preview/tracker.db")), root)
    }

    func testEnvironmentAlwaysOverridesUserDatabaseAndPythonInjection() throws {
        let (configuration, root) = try fixture(script: "exit 0\n")
        defer { try? FileManager.default.removeItem(at: root) }
        let environment = configuration.environment(inheriting: [
            "GOOFY_DB_PATH": "/real/tracker.db", "GOOFY_DESKTOP_ACCESS": "secret",
            "PYTHONPATH": "/elsewhere", "PYTHONHOME": "/elsewhere", "PATH": "/usr/bin"
        ])
        XCTAssertEqual(environment["GOOFY_DB_PATH"], configuration.database.path)
        XCTAssertNil(environment["GOOFY_DESKTOP_ACCESS"])
        XCTAssertNil(environment["PYTHONPATH"])
        XCTAssertNil(environment["PYTHONHOME"])
        XCTAssertEqual(environment["PATH"], "/usr/bin")
    }

    func testValidationRejectsDatabaseSymlinkAndHardLink() throws {
        let (configuration, root) = try fixture(script: "exit 0\n")
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: configuration.database.deletingLastPathComponent(), withIntermediateDirectories: true)
        let real = root.appendingPathComponent("real.db")
        try Data("user data".utf8).write(to: real)
        try FileManager.default.createSymbolicLink(at: configuration.database, withDestinationURL: real)
        XCTAssertThrowsError(try configuration.validate())
        try FileManager.default.removeItem(at: configuration.database)
        try FileManager.default.linkItem(at: real, to: configuration.database)
        XCTAssertThrowsError(try configuration.validate())
        XCTAssertEqual(try String(contentsOf: real), "user data")
    }

    @MainActor
    func testHandshakeAndManagedShutdown() async throws {
        let (configuration, root) = try fixture(script: """
        printf '%s\\n' "$@" > observed-arguments
        printf '%s' "$GOOFY_DB_PATH" > observed-database
        printf 'startup log\\nREA'
        printf 'DY 43210\\n'
        /bin/cat >/dev/null
        printf 'stopped' > stopped
        """
        )
        let host = BackendHost()
        defer { host.stop(); try? FileManager.default.removeItem(at: root) }
        try await host.start(configuration, timeout: 3)
        XCTAssertTrue(host.running)
        XCTAssertEqual(host.port, 43210)
        // Assert in Swift instead of comparing against the shell's inherited PWD:
        // Darwin may give PWD a logical /var path while the URL uses /private/var.
        XCTAssertEqual(try String(contentsOf: root.appendingPathComponent("observed-arguments")),
                       "-u\n-m\nbackend.server\n--port\n0\n--managed\n")
        XCTAssertEqual(try String(contentsOf: root.appendingPathComponent("observed-database")),
                       configuration.database.path)
        host.stop()
        XCTAssertFalse(host.running)
        XCTAssertNil(host.port)
        XCTAssertEqual(try String(contentsOf: root.appendingPathComponent("stopped")), "stopped")
    }

    @MainActor
    func testStartupTimeoutStopsChild() async throws {
        let (configuration, root) = try fixture(script: "/bin/cat >/dev/null\nprintf 'stopped' > stopped\n")
        let host = BackendHost()
        defer { host.stop(); try? FileManager.default.removeItem(at: root) }
        do {
            try await host.start(configuration, timeout: 0.2)
            XCTFail("Startup without READY must time out")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("timed out"))
        }
        XCTAssertFalse(host.running)
        XCTAssertEqual(try String(contentsOf: root.appendingPathComponent("stopped")), "stopped")
    }

    @MainActor
    func testReadinessRequiresExactValidPort() async {
        XCTAssertEqual(BackendHost.readyPort("READY 1234"), 1234)
        for line in ["READY 0", "READY 65536", "READY abc", "http://localhost:8000", "log READY 8000"] {
            XCTAssertNil(BackendHost.readyPort(line))
        }
    }
}

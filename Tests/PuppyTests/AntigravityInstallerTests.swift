import XCTest
@testable import Puppy

final class AntigravityInstallerTests: XCTestCase {
    private let fm = FileManager.default
    private var home: URL!
    private var settings: URL { home.appendingPathComponent(".gemini/config/hooks.json") }
    private var binary: URL { home.appendingPathComponent(".puppy/bin/puppy-antigravity") }
    private var sessions: URL { home.appendingPathComponent("sessions") }
    private var source: URL { home.appendingPathComponent("executable") }

    override func setUpWithError() throws {
        // Spaces and apostrophes are both meaningful to the sh -c used by agy.
        home = fm.temporaryDirectory.appendingPathComponent("Puppy's test \(UUID())")
        try fm.createDirectory(at: home, withIntermediateDirectories: true)
        try Data("executable fixture".utf8).write(to: source)
    }

    override func tearDownWithError() throws { try fm.removeItem(at: home) }

    private func configure(_ install: Bool) throws {
        try AntigravityHookInstaller.configure(install: install, home: home, directory: sessions, source: source)
    }

    private func seed(_ data: Data) throws {
        try fm.createDirectory(at: settings.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: settings)
    }

    private func readSettings() throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: settings)) as? [String: Any])
    }

    private func backups() throws -> [URL] {
        try fm.contentsOfDirectory(at: settings.deletingLastPathComponent(), includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "bak" }
    }

    func testInstallAndRemovePreserveNeighborsAndBackUpOnlyChanges() throws {
        let original = Data(#"{ "my-hooks": {"Stop":[{"command":"echo custom"}],"enabled":false} }"#.utf8)
        try seed(original)
        let neighbors = try readSettings()
        try configure(true)
        let installed = try Data(contentsOf: settings)
        let config = try readSettings()
        let group = try XCTUnwrap(config["puppy"] as? [String: Any])
        XCTAssertEqual(Set(group.keys), ["SessionStart", "PreInvocation", "Stop"])
        for event in ["SessionStart", "PreInvocation", "Stop"] {
            let handlers = try XCTUnwrap(group[event] as? [[String: Any]])
            XCTAssertEqual(handlers.count, 1)
            XCTAssertEqual(handlers.first?["type"] as? String, "command")
            XCTAssertEqual(handlers.first?["command"] as? String,
                           "'" + binary.path.replacingOccurrences(of: "Puppy's", with: "Puppy'\\''s") + "' --antigravity-hook \(event)")
        }
        XCTAssertTrue(fm.isExecutableFile(atPath: binary.path))
        XCTAssertEqual(try Data(contentsOf: binary), try Data(contentsOf: source))
        XCTAssertTrue(fm.fileExists(atPath: sessions.path))
        try configure(true)
        XCTAssertEqual(try Data(contentsOf: settings), installed)
        let afterReinstall = try backups()
        XCTAssertEqual(afterReinstall.count, 1)
        XCTAssertEqual(try Data(contentsOf: XCTUnwrap(afterReinstall.first)), original)
        try configure(false)
        XCTAssertTrue(NSDictionary(dictionary: try readSettings()).isEqual(to: neighbors))
        try configure(false)
        XCTAssertEqual(try backups().count, 2)
    }

    func testMissingUninstallAndInvalidOrCollidingConfigurationsDoNotWrite() throws {
        try configure(false)
        XCTAssertFalse(fm.fileExists(atPath: settings.deletingLastPathComponent().path))
        for input in ["{", "[]", #"{"puppy":null}"#,
                      #"{"puppy":{"Stop":[{"type":"command","command":"echo mine"}]}}"#] {
            let original = Data(input.utf8)
            try seed(original)
            for install in [true, false] {
                XCTAssertThrowsError(try configure(install))
                XCTAssertEqual(try Data(contentsOf: settings), original)
                XCTAssertTrue(try backups().isEmpty)
                XCTAssertFalse(fm.fileExists(atPath: binary.path))
                XCTAssertFalse(fm.fileExists(atPath: sessions.path))
            }
        }
    }

    func testReinstallRespectsDisabledGroupAndRefusesToDiscardAddedHandlers() throws {
        try configure(true)
        var config = try readSettings()
        var group = try XCTUnwrap(config["puppy"] as? [String: Any])
        group["enabled"] = false
        config["puppy"] = group
        let disabled = try JSONSerialization.data(withJSONObject: config)
        try seed(disabled)
        try configure(true)
        XCTAssertEqual(try Data(contentsOf: settings), disabled)
        var handlers = try XCTUnwrap(group["Stop"] as? [[String: Any]])
        handlers.append(["command": "echo keep me"])
        group["Stop"] = handlers
        config["puppy"] = group
        let customized = try JSONSerialization.data(withJSONObject: config)
        try seed(customized)
        for install in [false, true] {
            XCTAssertThrowsError(try configure(install))
            XCTAssertEqual(try Data(contentsOf: settings), customized)
        }
    }
}

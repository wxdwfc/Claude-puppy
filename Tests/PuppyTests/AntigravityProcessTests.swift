import Darwin
import XCTest
@testable import Puppy

final class AntigravityProcessTests: XCTestCase {
    func testLocalTUIOptionsAndOptionValues() {
        for args in [["agy"], ["agy", "--continue"], ["agy", "--conversation", "abc"],
                     ["agy", "-i", "acp"], ["agy", "--prompt-interactive=--print"],
                     ["agy", "--add-dir", "remote-control", "--model=model", "--sandbox"],
                     ["agy", "--remote-control", "--project", "local"]] {
            XCTAssertTrue(AntigravityProcess.isInteractive(args), "\(args)")
        }
    }

    func testRejectsNonTUIAndUnrecognizedModes() {
        for args in [[], ["agy", "-p", "work"], ["agy", "--prompt=work"], ["agy", "--print", "work"],
                     ["agy", "--conversation", "abc", "--print=work"], ["agy", "--output-format", "json"],
                     ["agy", "--remote-agent"], ["agy", "--remote-agent=true", "--project", "remote"],
                     ["agy", "remote-control", "start"], ["agy", "acp"], ["agy", "agents"],
                     ["agy", "--", "acp"], ["agy", "positional"], ["agy", "--unknown-mode"],
                     ["agy", "--conversation"], ["agy", "--prompt-interactive"]] {
            XCTAssertFalse(AntigravityProcess.isInteractive(args), "\(args)")
        }
    }

    func testPresenceRequiresOpenFileAndExactProcessGeneration() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Data().write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        let process = try XCTUnwrap(CodexProcess.identity(getpid()))
        XCTAssertFalse(AntigravityProcess.holdsPresenceFile(file, process: process))
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        XCTAssertTrue(AntigravityProcess.holdsPresenceFile(file, process: process))
        let reused = CodexProcess.Identity(pid: process.pid, startedSeconds: process.startedSeconds + 1,
                                           startedMicros: process.startedMicros)
        XCTAssertFalse(AntigravityProcess.holdsPresenceFile(file, process: reused))
        XCTAssertFalse(AntigravityProcess.ownsConversation("../../other", process: process))
    }
}

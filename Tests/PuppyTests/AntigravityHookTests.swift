import XCTest
@testable import Puppy

final class AntigravityHookTests: XCTestCase {
    private let process = CodexProcess.Identity(pid: 321, startedSeconds: 10, startedMicros: 42)
    private let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private let now = Date(timeIntervalSince1970: 100)
    private var activeID = UUID().uuidString

    override func tearDownWithError() throws {
        if FileManager.default.fileExists(atPath: directory.path) { try FileManager.default.removeItem(at: directory) }
    }

    private func emit(_ event: AntigravityHook.Event, _ fields: [String: Any] = [:], id: String? = nil,
                      after seconds: Double = 0) throws {
        var payload = fields
        payload["conversationId"] = id ?? activeID
        payload["workspacePaths"] = ["/tmp/project"]
        try AntigravityHook.write(event, data: JSONSerialization.data(withJSONObject: payload),
                                  process: process, directory: directory, now: now.addingTimeInterval(seconds),
                                  ownsConversation: { id, _ in id == self.activeID })
    }

    private func row(after seconds: Double = 0) throws -> SessionRow {
        let info = try XCTUnwrap(AntigravitySessionReader.scan(directory: directory, identity: { _ in self.process }).first)
        return SessionRow(info: info, completedAt: info.completedAt(now: now.addingTimeInterval(seconds), within: 60))
    }

    func testOnlyTheActiveConversationFinishesAndDuplicateStopsDoNotExtendBubble() throws {
        try emit(.sessionStart)
        XCTAssertEqual(try row().display, .idle)
        XCTAssertEqual(try row().info.cwd, "/tmp/project")
        try emit(.preInvocation)
        let success: [String: Any] = ["terminationReason": "NO_TOOL_CALL", "fullyIdle": true]
        try emit(.stop, success, id: UUID().uuidString)
        XCTAssertEqual(try row().display, .busy)
        try emit(.stop, success, after: 1)
        XCTAssertEqual(try row(after: 1).display, .completed)
        try emit(.stop, success, after: 50)
        XCTAssertNil(try row(after: 61).completedAt)

        let oldID = activeID
        activeID = UUID().uuidString
        try emit(.preInvocation, after: 62) // resumed conversations need not emit SessionStart
        try emit(.stop, success, id: oldID, after: 63)
        XCTAssertEqual(try row(after: 63).info.sessionId, activeID)
        XCTAssertEqual(try row(after: 63).display, .busy)
        XCTAssertTrue(AntigravitySessionReader.scan(directory: directory, identity: { _ in
            CodexProcess.Identity(pid: 321, startedSeconds: 20, startedMicros: 0)
        }).isEmpty)
    }

    func testBackgroundWorkCancellationLimitsAndErrorsAreNotCompletions() throws {
        for (fields, status): ([String: Any], SessionStatus) in [
            (["terminationReason": "NO_TOOL_CALL", "fullyIdle": false], .busy),
            (["terminationReason": "USER_CANCELED", "fullyIdle": true], .other("已中断")),
            (["terminationReason": "ERROR", "fullyIdle": true], .other("出错")),
            (["terminationReason": "model_stop", "error": "failed", "fullyIdle": true], .other("出错")),
            (["terminationReason": "MAX_INVOCATIONS", "fullyIdle": true], .other("已停止")),
            (["terminationReason": "NO_TOOL_CALL"], .other("已停止"))
        ] {
            try emit(.preInvocation)
            try emit(.stop, fields)
            let row = try row()
            XCTAssertEqual(row.info.status, status)
            XCTAssertNil(BubbleItem(row: row, now: now))
        }
    }
}

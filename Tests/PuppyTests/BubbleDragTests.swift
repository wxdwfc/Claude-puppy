import AppKit
import XCTest
@testable import Puppy

final class BubbleDragTests: XCTestCase {
    @MainActor
    func testDraggingBubbleMovesMascotWithoutSelectingSession() throws {
        _ = NSApplication.shared
        let mascot = NSPanel(contentRect: NSRect(x: 400, y: 200, width: 112, height: 112),
                             styleMask: [.borderless], backing: .buffered, defer: false)
        let store = SessionStore()
        let now = Date()
        let session = SessionInfo(provider: .antigravity, pid: 42, sessionId: "bubble", cwd: "/tmp",
                                  name: "finished", kind: "interactive", entrypoint: "cli", version: nil,
                                  status: .idle, waitingFor: nil, startedAt: now, statusUpdatedAt: now)
        store.installPreviewRows([SessionRow(info: session, completedAt: now, note: nil)])
        var selected: [Int32] = []
        let stack = BubbleStackController(store: store, mascot: mascot,
                                          onSelect: { selected.append($0) }, onOverflow: {})
        stack.start()
        let bubble = try XCTUnwrap(NSApp.windows.first { $0.contentView is FirstMouseHostingView<BubbleStackView> })
        defer { bubble.orderOut(nil) }
        bubble.displayIfNeeded()

        func send(_ type: NSEvent.EventType, at point: NSPoint) throws {
            let event = try XCTUnwrap(NSEvent.mouseEvent(with: type, location: bubble.convertPoint(fromScreen: point),
                modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: bubble.windowNumber,
                context: nil, eventNumber: 1, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1))
            NSApp.sendEvent(event)
        }

        let start = NSPoint(x: bubble.frame.midX, y: bubble.frame.midY)
        let end = NSPoint(x: start.x + 20, y: start.y + 10)
        try send(.leftMouseDown, at: start)
        try send(.leftMouseDragged, at: end)
        XCTAssertEqual(mascot.frame.origin, NSPoint(x: 420, y: 210))
        stack.relayout()
        try send(.leftMouseUp, at: end)
        XCTAssertTrue(selected.isEmpty)

        try send(.leftMouseDown, at: end)
        try send(.leftMouseUp, at: end)
        XCTAssertEqual(selected, [42])
    }
}

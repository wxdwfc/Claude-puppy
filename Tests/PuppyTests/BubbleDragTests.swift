import AppKit
import XCTest
@testable import Puppy

final class BubbleDragTests: XCTestCase {
    @MainActor
    func testDraggingBubbleMovesMascotWithoutSelectingSession() throws {
        _ = NSApplication.shared
        let screen = try XCTUnwrap(NSScreen.main)
        let origin = NSPoint(x: screen.visibleFrame.minX + BubbleStackView.width,
                             y: screen.visibleFrame.midY.rounded())
        let mascot = MascotPanel(contentView: NSView())
        mascot.setFrameOrigin(origin)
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
        let end = NSPoint(x: start.x + 20, y: start.y)
        XCTAssertGreaterThan(start.x, mascot.frame.maxX)
        try send(.leftMouseDown, at: start)
        for dx: CGFloat in [20, -10, 20] {
            let pointer = NSPoint(x: start.x + dx, y: start.y)
            try send(.leftMouseDragged, at: pointer)
            stack.relayout()
            XCTAssertEqual(mascot.frame.origin, NSPoint(x: origin.x + dx, y: origin.y))
            XCTAssertEqual(bubble.frame.midX, pointer.x, accuracy: 0.5)
        }
        try send(.leftMouseUp, at: end)
        XCTAssertLessThan(bubble.frame.midX, mascot.frame.minX)
        XCTAssertTrue(selected.isEmpty)

        let click = NSPoint(x: bubble.frame.midX, y: bubble.frame.midY)
        try send(.leftMouseDown, at: click)
        try send(.leftMouseUp, at: click)
        XCTAssertEqual(selected, [42])

        // 从右边缘抓气泡继续向右拖，再抓住它往左拉。松手不能弹回右边缘。
        mascot.setFrameOrigin(NSPoint(x: screen.visibleFrame.maxX - mascot.frame.width, y: origin.y))
        stack.relayout()
        for dx: CGFloat in [160, -64] {
            let start = NSPoint(x: bubble.frame.midX, y: bubble.frame.midY)
            let end = NSPoint(x: start.x + dx, y: start.y)
            try send(.leftMouseDown, at: start)
            try send(.leftMouseDragged, at: end)
            stack.relayout()
            try send(.leftMouseUp, at: end)
            XCTAssertTrue(screen.visibleFrame.contains(mascot.frame))
            if dx < 0 { XCTAssertEqual(bubble.frame.midX, end.x, accuracy: 0.5) }
        }
        XCTAssertEqual(selected, [42])
    }
}

import AppKit
import Combine
import SwiftUI

/// 气泡栈面板。跟列表面板一样是独立的 nonactivating panel —— 点它不会把焦点从 iTerm 抢走。
///
/// 显示与否完全由 `store.bubbles` 驱动:有待办就在,没了就收。这里不持有任何定时器 ——
/// 气泡什么时候该消失是数据层的事(见 `BubbleItem`),UI 只负责画。
///
/// 整摞用**一个** panel 而不是每条一个:条目增删的重排交给 SwiftUI,
/// 透明区域的 hit-test 返回 nil 会自然穿透到下面的窗口。
///
/// **窗口从 `start()` 起就一直 ordered in,收起来靠 alpha 而不是 `orderOut`** —— 见 `hide()`。
@MainActor
final class BubbleStackController {
    private let store: SessionStore
    private let panel: BubblePanel
    private let onSelect: (Int32) -> Void
    private let onOverflow: () -> Void
    private var cancellable: AnyCancellable?
    private var hosting: FirstMouseHostingView<BubbleStackView>?

    /// 列表面板开着时整摞让位 —— 列表里本来就含了栈的全部信息,而且默认位置下必然互相盖住。
    var isSuppressed = false {
        didSet { if isSuppressed != oldValue { sync() } }
    }

    init(store: SessionStore,
         mascot: NSWindow,
         onSelect: @escaping (Int32) -> Void,
         onOverflow: @escaping () -> Void) {
        self.store = store
        self.onSelect = onSelect
        self.onOverflow = onOverflow

        panel = BubblePanel(mascot: mascot)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.isFloatingPanel = true
        // 空栈时它是一块透明的浮空窗,别挡住底下 iTerm 的点击。
        panel.alphaValue = 0
        panel.ignoresMouseEvents = true
    }

    func start() {
        // 一次 order in,之后**再也不 orderOut**。
        //
        // `.canJoinAllSpaces` 只在窗口 ordered in 的时候才会把它挂进新出现的 Space,
        // 而且不会追认:先前「栈空了就 orderOut」,于是 iTerm2 切进原生全屏(= 新建一个 Space)
        // 那一刻它不在场,从此那个 Space 上就永远不弹气泡 —— 小狗照常在(它一直 ordered in),
        // 只有气泡不在,后面再怎么 orderFrontRegardless 也回不去。
        // 「有时候在 iTerm 下不弹」就是这么来的:全屏 = 独立 Space,普通桌面 = 另一个 Space。
        let hosting = FirstMouseHostingView(rootView: makeView(tailOnRight: true))
        // 窗口尺寸只由 layout() 说了算。默认的 sizingOptions 会让 hosting view 反过来把
        // 窗口按 SwiftUI 的固有尺寸缩放 —— 栈一空高度就被压成 0。
        hosting.sizingOptions = []
        self.hosting = hosting
        panel.onDragEnded = { [weak self] in self?.relayout() }
        panel.contentView = hosting
        panel.orderFrontRegardless()

        cancellable = store.$bubbles
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.sync() }
        sync()
    }

    /// 小狗被拖走了 —— 重新贴上去。
    func relayout() { sync() }

    private func sync() {
        let count = store.bubbles.count
        guard !isSuppressed, count > 0 else {
            hide()
            return
        }

        let frame = panel.mascot.frame
        let dragOffsetX = panel.dragOffsetX
        let tailOnRight = dragOffsetX == nil ? prefersLeftSide(of: frame) : hosting?.rootView.tailOnRight ?? true
        if hosting?.rootView.tailOnRight != tailOnRight {
            hosting?.rootView = makeView(tailOnRight: tailOnRight)
        }

        layout(tailOnRight: tailOnRight, anchor: frame, itemCount: count, dragOffsetX: dragOffsetX)
        show()
    }

    private func makeView(tailOnRight: Bool) -> BubbleStackView {
        BubbleStackView(
            store: store,
            tailOnRight: tailOnRight,
            onSelect: { [weak self] pid in
                guard let self, !panel.didDrag else { return }
                onSelect(pid)
            },
            onOverflow: { [weak self] in
                guard let self, !panel.didDrag else { return }
                onOverflow()
            }
        )
    }

    private func show() {
        panel.ignoresMouseEvents = false
        panel.alphaValue = 1
        // 正常情况下它一直是 ordered in 的;这一下只为了兜底(比如别的浮动窗压上来)。
        if !panel.isVisible { panel.orderFrontRegardless() }
    }

    /// 收起来 = 变透明,**不** orderOut:一 orderOut 就会掉出后来新建的 Space(见 `start()`)。
    private func hide() {
        panel.alphaValue = 0
        panel.ignoresMouseEvents = true
    }

    /// 小狗默认蹲在屏幕右下角,所以优先开在左边;左边挤不下才翻到右边。
    private func prefersLeftSide(of anchorFrame: NSRect) -> Bool {
        let visible = screen(for: anchorFrame).visibleFrame
        return anchorFrame.minX - BubbleStackView.width - 4 >= visible.minX
    }

    private func layout(tailOnRight: Bool, anchor anchorFrame: NSRect, itemCount: Int, dragOffsetX: CGFloat?) {
        let visible = screen(for: anchorFrame).visibleFrame
        let width = BubbleStackView.width
        let height = BubbleStackView.height(itemCount: itemCount)
        let overlap: CGFloat = 2      // 尾巴稍微探进小狗一点,看着才是连着的

        let x: CGFloat
        if let dragOffsetX {
            // 拖的是气泡本身:保持抓住的位置,松手后再换边、贴回屏幕内。
            x = anchorFrame.minX + dragOffsetX
        } else {
            let preferredX = tailOnRight ? anchorFrame.minX - width + overlap : anchorFrame.maxX - overlap
            x = max(visible.minX + 4, min(preferredX, visible.maxX - width - 4))
        }

        // panel 的 y 是底边,所以最下面那条(= 最紧急的)对着脸,整摞往上长。
        // 对着眼睛那一行,不是窗口正中 —— 正中会落到肚子上。
        let headTop = anchorFrame.maxY - MascotMetrics.inset
        let headCenter = headTop - MascotMetrics.canvas * CGFloat(store.skin.headRow) / CGFloat(max(store.skin.side, 1))
        var y = headCenter - BubbleStackView.rowHeight / 2
        // 往上顶出屏幕就整摞下移(小狗被拖到屏幕顶部时)。
        y = max(visible.minY + 4, min(y, visible.maxY - height - 4))

        panel.setFrame(NSRect(x: x, y: y, width: width, height: height), display: true)
    }

    private func screen(for rect: NSRect) -> NSScreen {
        NSScreen.screens.first { $0.frame.intersects(rect) } ?? NSScreen.main ?? NSScreen.screens[0]
    }
}

/// SwiftUI 负责按下反馈和点击命中；整个栈共用窗口级拖动，即使途中条目消失也不会换目标。
private final class BubblePanel: NSPanel {
    let mascot: NSWindow
    var onDragEnded: (() -> Void)?
    private var press: (mouse: NSPoint, mascot: NSPoint, offsetX: CGFloat)?
    var dragOffsetX: CGFloat? { didDrag ? press?.offsetX : nil }
    private(set) var didDrag = false

    init(mascot: NSWindow) {
        self.mascot = mascot
        super.init(contentRect: NSRect(x: 0, y: 0, width: BubbleStackView.width, height: BubbleStackView.rowHeight),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    }

    override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown:
            didDrag = false
            press = (convertPoint(toScreen: event.locationInWindow), mascot.frame.origin, frame.minX - mascot.frame.minX)
        case .leftMouseDragged, .leftMouseUp:
            if let press {
                // 两扇窗口都在移动,位移必须相对按下时的屏幕坐标。
                let point = convertPoint(toScreen: event.locationInWindow)
                let dx = point.x - press.mouse.x
                let dy = point.y - press.mouse.y
                if didDrag || hypot(dx, dy) >= MascotContainerView.clickSlop {
                    didDrag = true
                    mascot.setFrameOrigin(NSPoint(x: press.mascot.x + dx, y: press.mascot.y + dy))
                }
            }
            if event.type == .leftMouseUp {
                press = nil
                if didDrag {
                    if !mascot.frameAutosaveName.isEmpty {
                        mascot.saveFrame(usingName: mascot.frameAutosaveName)
                    }
                    onDragEnded?()
                }
            }
        default:
            break
        }
        super.sendEvent(event)
    }
}

/// app 不在前台时也要一下就点中,不能要求先点一下激活。
final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

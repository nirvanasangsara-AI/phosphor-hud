import AppKit
import SwiftUI
import CoreGraphics
import QuartzCore
import PhosphorCore

/// Edges and corners of the borderless HUD that start a resize drag.
enum ResizeEdge: CaseIterable, Equatable {
    case n, s, e, w, ne, nw, se, sw

    var isNorth: Bool { self == .n || self == .ne || self == .nw }
    var isSouth: Bool { self == .s || self == .se || self == .sw }
    var isEast: Bool { self == .e || self == .ne || self == .se }
    var isWest: Bool { self == .w || self == .nw || self == .sw }

    var cursor: NSCursor {
        switch self {
        case .n, .s: return .resizeUpDown
        case .e, .w: return .resizeLeftRight
        case .ne, .sw, .nw, .se:
            if #available(macOS 15.0, *) {
                let pos: NSCursor.FrameResizePosition = (self == .ne || self == .sw) ? .topRight : .topLeft
                return NSCursor.frameResize(position: pos, directions: .all)
            }
            return .crosshair
        }
    }

    /// Window-local point, origin at the bottom-left of the window (AppKit).
    static func at(_ p: NSPoint, size: NSSize, grip: CGFloat = 9) -> ResizeEdge? {
        let x = p.x, y = p.y
        guard x >= -2, y >= -2, x <= size.width + 2, y <= size.height + 2 else { return nil }
        let left = x <= grip, right = x >= size.width - grip
        let bottom = y <= grip, top = y >= size.height - grip
        switch (top, bottom, left, right) {
        case (true, _, true, _): return .nw
        case (true, _, _, true): return .ne
        case (_, true, true, _): return .sw
        case (_, true, _, true): return .se
        case (true, _, _, _): return .n
        case (_, true, _, _): return .s
        case (_, _, true, _): return .w
        case (_, _, _, true): return .e
        default: return nil
        }
    }
}

/// What a press does. After a strip opens, the wall it opened from is a drag handle for the
/// whole height, including the 9-point resize band and the left row grip.
enum WallPress: Equatable {
    case dragWindow
    case resize(ResizeEdge)
    case grip
    case pass
}

enum WallDrag {
    /// Left grips sit at about x 13–30, past the 14-point strip, so the left handle is deeper.
    static let leftDepth: CGFloat = 30
    static let edgeDepth: CGFloat = 14
    /// The header row. A press here always moves the window, including on a corner or under the menu bar.
    static let headerDepth: CGFloat = 44

    static func inHeader(_ local: NSPoint, size: NSSize) -> Bool {
        local.y >= size.height - headerDepth && local.y <= size.height + 2
            && local.x >= -2 && local.x <= size.width + 2
    }

    static func claims(_ local: NSPoint, size: NSSize, edge: DockEdge) -> Bool {
        switch edge {
        case .left:
            return local.x <= leftDepth && local.y >= -2 && local.y <= size.height + 2
        case .right:
            return local.x >= size.width - edgeDepth && local.y >= -2 && local.y <= size.height + 2
        case .bottom:
            return local.y <= edgeDepth && local.x >= -2 && local.x <= size.width + 2
        case .top:
            return local.y >= size.height - edgeDepth && local.x >= -2 && local.x <= size.width + 2
        }
    }

    static func intent(local: NSPoint, size: NSSize, docked: DockEdge?, inGrip: Bool) -> WallPress {
        if inHeader(local, size: size) { return .dragWindow }
        if let docked, claims(local, size: size, edge: docked) { return .dragWindow }
        if inGrip { return .grip }
        if let edge = ResizeEdge.at(local, size: size) { return .resize(edge) }
        return .pass
    }
}

/// A fully clear pixel in a non-opaque window is handed to the window underneath.
enum HeaderOcclusion {
    static func claimsClick(alpha: CGFloat, ignoresMouseEvents: Bool) -> Bool {
        !ignoresMouseEvents && alpha > 0
    }
}

protocol HeaderShieldHost: AnyObject {
    var headerShield: HeaderShield { get }
    func installHeaderShield()
}

/// AppKit cover for the whole header. A SwiftUI color does not land in the window alpha,
/// so this view's layer does. It sits above the hosting view, not inside it.
final class HeaderShield: NSView {
    /// Almost invisible. Any alpha above zero keeps the click on this window.
    static let paintedAlpha: CGFloat = 0.02

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        paint()
    }

    required init?(coder: NSCoder) { nil }

    override var wantsUpdateLayer: Bool { true }

    func paint() {
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.withAlphaComponent(Self.paintedAlpha).cgColor
    }

    override func updateLayer() {
        paint()
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? {
        // The shield only paints the header. Claiming the click makes the first
        // right-click activate the app and drop the menu. The host underneath
        // accepts that click, the same way the body does.
        return nil
    }

    override func rightMouseDown(with event: NSEvent) {
        if HUDPanel.onRightClick?(event) == true { return }
        super.rightMouseDown(with: event)
    }

    /// The header sits above the SwiftUI host, so a wheel over it would otherwise stop here.
    override func scrollWheel(with event: NSEvent) {
        guard let chrome = superview else {
            super.scrollWheel(with: event)
            return
        }
        for sub in chrome.subviews where sub !== self {
            sub.scrollWheel(with: event)
            return
        }
        super.scrollWheel(with: event)
    }

    override func mouseDown(with event: NSEvent) {
        let p = event.locationInWindow
        let height = window?.frame.height ?? bounds.height
        NSLog("Phosphor header mouseDown local=(%.0f, dy %.0f) clickCount=%d window=%d hit=HeaderShield",
              p.x, height - p.y, event.clickCount, window?.windowNumber ?? -1)
        if event.clickCount >= 2, !HUDPanel.menuIsOpen {
            fold(clickCount: event.clickCount)
            return
        }
        guard let panel = window as? HUDPanel else {
            window?.performDrag(with: event)
            return
        }
        // The drag loop waits until mouse-up and drops every other event, including the
        // second press of a double-click. Watch for that press before starting a drag.
        let limit = Date().addingTimeInterval(NSEvent.doubleClickInterval)
        while Date() < limit {
            guard let next = NSApp.nextEvent(matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp],
                                             until: limit, inMode: .eventTracking, dequeue: true) else {
                return
            }
            if next.clickCount >= 2 {
                fold(clickCount: next.clickCount)
                return
            }
            if next.type == .leftMouseDragged {
                let dx = next.locationInWindow.x - p.x
                let dy = next.locationInWindow.y - p.y
                if (dx * dx + dy * dy) >= 36 {
                    NSApp.postEvent(next, atStart: true)
                    panel.beginWindowDrag(with: event)
                    return
                }
            }
        }
    }

    private func fold(clickCount: Int) {
        NSLog("Phosphor header doubleClick clickCount=%d", clickCount)
        MainActor.assumeIsolated { CollapseInput.send(.doubleClick) }
    }
}

/// Plain container. The shield is a sibling of the SwiftUI host so its layer is in the window buffer.
final class HUDChrome: NSView, HeaderShieldHost {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// Every point, including the header, hits the host. That view accepts the first
    /// click while another app is front. The shield stays above it for painting only.
    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        guard bounds.contains(local) else { return nil }
        return host
    }

    override func rightMouseDown(with event: NSEvent) {
        if HUDPanel.onRightClick?(event) == true { return }
        super.rightMouseDown(with: event)
    }

    let host: NSView
    let headerShield = HeaderShield(frame: .zero)
    private var layingOut = false

    init(host: NSView) {
        self.host = host
        super.init(frame: host.frame)
        addSubview(host)
        addSubview(headerShield, positioned: .above, relativeTo: host)
    }

    required init?(coder: NSCoder) { nil }

    func installHeaderShield() {
        layoutChrome()
    }

    override func layout() {
        super.layout()
        layoutChrome()
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        layoutChrome()
    }

    private func layoutChrome() {
        if layingOut { return }
        layingOut = true
        defer { layingOut = false }
        host.frame = bounds
        let band = min(WallDrag.headerDepth, max(0, bounds.height))
        headerShield.frame = NSRect(x: 0, y: bounds.height - band, width: max(0, bounds.width), height: band)
        headerShield.paint()
        headerShield.needsDisplay = true
        CATransaction.flush()
        if subviews.last !== headerShield {
            addSubview(headerShield, positioned: .above, relativeTo: host)
        }
    }
}

/// The SwiftUI host. An unhandled keyDown beeps through noResponder(for:); this does not.
final class QuietHost<Content: View>: NSHostingView<Content> {
    /// An inactive non-activating panel otherwise consumes the first click.
    /// SwiftUI's own subviews return false, so the first click never arrives. This view
    /// is the hit target, accepts that click, and then forwards a left click to the subview.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard bounds.contains(point), super.hitTest(point) != nil || bounds.contains(point) else { return nil }
        return bounds.contains(point) ? self : nil
    }

    /// Set while this view is already inside mouseDown. A SwiftUI child forwards the
    /// event up the responder chain, which lands here again and overflows the stack.
    private var deliveringMouseDown = false

    override func mouseDown(with event: NSEvent) {
        if deliveringMouseDown { return }
        deliveringMouseDown = true
        defer { deliveringMouseDown = false }
        // A header press moves the window once. Hit-testing SwiftUI from that press
        // walks back into this method.
        if let panel = window as? HUDPanel,
           WallDrag.inHeader(event.locationInWindow, size: panel.frame.size) {
            panel.performDrag(with: event)
            return
        }
        let local = convert(event.locationInWindow, from: nil)
        guard let hit = super.hitTest(local), hit !== self else { return }
        hit.mouseDown(with: event)
    }

    override func rightMouseDown(with event: NSEvent) {
        if HUDPanel.onRightClick?(event) == true { return }
        super.rightMouseDown(with: event)
    }

    /// hitTest returns this view so the first click is not dropped. A wheel then has to be
    /// forwarded to the SwiftUI scroll view underneath, or neither a trackpad nor a posted
    /// scroll event can move overflowing content.
    override func scrollWheel(with event: NSEvent) {
        let local = convert(event.locationInWindow, from: nil)
        let point = bounds.contains(local) ? local : NSPoint(x: bounds.midX, y: bounds.midY)
        guard let scroll = scrollView(in: self, at: point) ?? overflowingScroll(in: self) else {
            if let hit = super.hitTest(point), hit !== self {
                hit.scrollWheel(with: event)
            } else {
                super.scrollWheel(with: event)
            }
            return
        }
        let before = scroll.contentView.bounds.origin.y
        scroll.scrollWheel(with: event)
        if abs(scroll.contentView.bounds.origin.y - before) < 0.5 {
            nudge(scroll, by: Self.wheelDelta(event))
        }
        snapNearTop(scroll)
    }

    /// A posted wheel sometimes carries its distance only on the CGEvent. Apply that
    /// distance when the scroll view does not move on its own.
    private static func wheelDelta(_ event: NSEvent) -> CGFloat {
        if abs(event.scrollingDeltaY) > 0.5 { return event.scrollingDeltaY }
        if abs(event.deltaY) > 0.5 { return event.deltaY * 16 }
        guard let cg = event.cgEvent else { return 0 }
        let pixels = cg.getIntegerValueField(.scrollWheelEventPointDeltaAxis1)
        if pixels != 0 { return CGFloat(pixels) }
        let lines = cg.getIntegerValueField(.scrollWheelEventDeltaAxis1)
        if lines != 0 { return CGFloat(lines) * 16 }
        return 0
    }

    /// A trackpad flick toward the top stops about 22 points short. A wheel reaches zero.
    private func snapNearTop(_ scroll: NSScrollView) {
        let clip = scroll.contentView
        let y = clip.bounds.origin.y
        guard y > 0, y < 28 else { return }
        var origin = clip.bounds.origin
        origin.y = 0
        clip.setBoundsOrigin(origin)
        scroll.reflectScrolledClipView(clip)
    }

    private func nudge(_ scroll: NSScrollView, by delta: CGFloat) {
        guard abs(delta) > 0.5 else { return }
        let clip = scroll.contentView
        let start = clip.bounds.origin.y
        let doc = scroll.documentView?.frame.height ?? clip.bounds.height
        let limit = max(0, doc - clip.bounds.height)
        func apply(_ proposed: CGFloat) {
            var origin = clip.bounds.origin
            origin.y = min(max(proposed, 0), limit)
            clip.setBoundsOrigin(origin)
            scroll.reflectScrolledClipView(clip)
        }
        apply(start - delta)
        if abs(clip.bounds.origin.y - start) < 0.5 {
            apply(start + abs(delta))
        }
    }

    private func overflowingScroll(in view: NSView) -> NSScrollView? {
        if let scroll = view as? NSScrollView,
           (scroll.documentView?.frame.height ?? 0) > scroll.contentSize.height + 20 {
            return scroll
        }
        for sub in view.subviews.reversed() {
            if let found = overflowingScroll(in: sub) { return found }
        }
        return nil
    }

    private func scrollView(in view: NSView, at point: NSPoint) -> NSScrollView? {
        for sub in view.subviews.reversed() {
            let local = view.convert(point, to: sub)
            guard sub.bounds.contains(local) else { continue }
            if let scroll = sub as? NSScrollView { return scroll }
            if let found = scrollView(in: sub, at: local) { return found }
        }
        return nil
    }

    override func keyDown(with event: NSEvent) {}
    override func noResponder(for eventSelector: Selector) {}
}

final class HUDPanel: NSPanel {
    static let minWidth: CGFloat = 240
    static let minHeight: CGFloat = 140
    var onUserResize: ((CGSize) -> Void)?
    var onDragStart: (() -> Void)?
    var onDragEnd: (() -> Void)?
    var onFrame: ((String) -> Void)?
    var lastRightClick: NSPoint?
    /// While the edge dock is open, the panel is pinned to this edge. Nil still clamps inside the screen.
    var dockEdge: DockEdge?
    /// Panel size to keep while open. A later size change must not shrink this back to the strip.
    var dockSize: NSSize?
    /// Why the next setFrame is happening. Logged with the proposed frame and the clamped result.
    var frameReason: String?
    /// User content width. A frame wider than the strip and narrower than this is widened, then clamped.
    var contentWidth: CGFloat = 0
    /// Our own setFrame. windowDidMove and windowDidResize ignore those.
    var suppressDockCheck = false
    /// Quit is in progress. Frame changes must not animate or wait.
    var quitting = false
    /// A click on the tucked strip opens it. The panel does not know the dock model.
    var onStripClick: (@MainActor () -> Void)?
    /// The pointer entered the tucked strip. Polling can miss that first crossing.
    var onPointerEntered: (@MainActor () -> Void)?
    /// While a dialog is up, the HUD must not take key back from it.
    static var yieldsKeyToDialog = false
    /// A menu is tracking. A click in that menu is not a header double-click.
    static var menuIsOpen = false
    /// The user hid the panel. An accessibility query must not show it again.
    static var userHidden = false
    /// How many times a menu actually opened. The first right-click after launch must add one.
    static var menuSessions = 0
    /// The context menu opened before this click activated the app.
    static var openedWhileInactive = false
    /// A submenu of the context menu opened. The top menu does not count.
    static var submenuOpens = 0
    /// The status menu is opening because the user asked, not because Accessibility read it.
    static var userOpeningMenu = false
    /// The app handles the click. The panel uses this when the window itself does not.
    static var onRightClick: ((NSEvent) -> Bool)?

    override func orderFrontRegardless() {
        if Self.userHidden { return }
        super.orderFrontRegardless()
    }

    override func orderFront(_ sender: Any?) {
        if Self.userHidden { return }
        super.orderFront(sender)
    }

    override func makeKeyAndOrderFront(_ sender: Any?) {
        if Self.userHidden { return }
        super.makeKeyAndOrderFront(sender)
    }

    override func setIsVisible(_ flag: Bool) {
        if Self.userHidden && flag { return }
        super.setIsVisible(flag)
    }

    override func order(_ place: NSWindow.OrderingMode, relativeTo otherWin: Int) {
        if Self.userHidden && place != .out { return }
        super.order(place, relativeTo: otherWin)
    }

    override func accessibilityChildren() -> [Any]? {
        if Self.userHidden || !isVisible { return [] }
        return super.accessibilityChildren()
    }

    override func accessibilityChildrenInNavigationOrder() -> [any NSAccessibilityElementProtocol]? {
        if Self.userHidden || !isVisible { return [] }
        return super.accessibilityChildrenInNavigationOrder()
    }

    /// The AX server orders a hidden window on screen while reading its attributes.
    /// Answer from the frame we already have and do not call through.
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        if Self.userHidden {
            switch attribute {
            case .children, .visibleChildren:
                return []
            case .role:
                return NSAccessibility.Role.window
            case .hidden:
                return true
            default:
                return nil
            }
        }
        return super.accessibilityAttributeValue(attribute)
    }

    override func accessibilityFrame() -> NSRect { frame }
    /// A grip drag finished. The window frame is unchanged.
    var onGripEnd: (@MainActor (String) -> Void)?
    /// Where the pointer was released. The audit sets this; a real drag uses the cursor.
    var releasePointer: NSPoint?

    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 300, height: 200),
                   styleMask: [.borderless, .nonactivatingPanel, .resizable],
                   backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isMovableByWindowBackground = true
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = false
        minSize = NSSize(width: Self.minWidth, height: Self.minHeight)
        acceptsMouseMovedEvents = true
    }

    override var canBecomeKey: Bool {
        if Self.yieldsKeyToDialog { return false }
        if let modal = NSApp.modalWindow, modal !== self { return false }
        return true
    }

    override func becomeKey() {
        guard canBecomeKey else { return }
        super.becomeKey()
    }

    /// Mouse-entered on the strip, including the corner the pointer crosses first.
    func installEdgeTracking() {
        guard let view = contentView else { return }
        for area in view.trackingAreas where area.owner === self {
            view.removeTrackingArea(area)
        }
        view.addTrackingArea(NSTrackingArea(
            rect: view.bounds,
            options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        ))
    }

    override func mouseEntered(with event: NSEvent) {
        noteStripHover()
        // The window server drops a right-click on an inactive menu-bar app. Be active
        // before the button goes down, and stay a menu-bar app.
        if NSApp.activationPolicy() != .accessory { NSApp.setActivationPolicy(.accessory) }
        NSApp.activate(ignoringOtherApps: true)
        if canBecomeKey, !isKeyWindow { makeKey() }
        super.mouseEntered(with: event)
    }

    override func mouseMoved(with event: NSEvent) {
        noteStripHover()
        updateResizeCursor(at: event.locationInWindow)
        super.mouseMoved(with: event)
    }

    /// The right screen edge sometimes drops the first mouseEntered. A move over the strip
    /// is the same hover.
    private func noteStripHover() {
        let thin = frame.width <= EdgeDock.thickness + 2 || frame.height <= EdgeDock.thickness + 2
        if thin { MainActor.assumeIsolated { self.onPointerEntered?() } }
    }

    /// super.keyDown ends in NSBeep when nothing handles the key. Swallow it.
    override func keyDown(with event: NSEvent) {}

    override func noResponder(for eventSelector: Selector) {}

    /// The only frame change. AppKit calls this from setFrame and setFrameOrigin, including
    /// autosave restore, content resize, and the collapse expand.
    func place(_ rect: NSRect, reason: String, display: Bool = true, animate: Bool = false) {
        let was = suppressDockCheck
        suppressDockCheck = true
        frameReason = reason
        setFrame(rect, display: display, animate: animate && !quitting)
        frameReason = nil
        suppressDockCheck = was
    }

    override func setFrame(_ frameRect: NSRect, display displayFlag: Bool, animate animateFlag: Bool) {
        let reason = frameReason ?? "setFrame"
        frameReason = reason
        super.setFrame(frameRect, display: displayFlag, animate: animateFlag)
        (contentView as? HeaderShieldHost)?.installHeaderShield()
        if frameReason == reason { frameReason = nil }
    }

    override func setFrameOrigin(_ point: NSPoint) {
        if frameReason == nil { frameReason = "move" }
        super.setFrameOrigin(point)
        if frameReason == "move" { frameReason = nil }
    }

    /// AppKit calls this at the end of every setFrame. The result is always inside the screen
    /// that contains the visible sliver, and the call is appended to dock.log.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        let host = screenForSliver(frameRect) ?? screen ?? NSScreen.main
        let thin = frameRect.width <= EdgeDock.thickness + 2 || frameRect.height <= EdgeDock.thickness + 2
        // A thin top strip uses the visible frame, so it is not tucked under the menu bar.
        // A normal drag may sit flush with the display edge. The menu bar is still a ceiling.
        let bounds: NSRect?
        if thin && dockEdge == .top {
            bounds = host?.visibleFrame
        } else if thin {
            bounds = host?.frame
        } else if let host {
            let drag = EdgeDock.dragScreen(
                display: SnapRect(x: host.frame.minX, y: host.frame.minY, width: host.frame.width, height: host.frame.height),
                visible: SnapRect(x: host.visibleFrame.minX, y: host.visibleFrame.minY, width: host.visibleFrame.width, height: host.visibleFrame.height))
            bounds = NSRect(x: drag.x, y: drag.y, width: drag.width, height: drag.height)
        } else {
            bounds = nil
        }
        guard let vis = bounds else {
            _ = DockLog.write("Phosphor dock \(frameReason ?? "setFrame"): no screen for \(Self.rectText(frameRect))",
                              directory: Paths.support)
            return frameRect
        }
        var proposed = SnapRect(x: frameRect.minX, y: frameRect.minY, width: frameRect.width, height: frameRect.height)
        if contentWidth >= Self.minWidth, proposed.width > EdgeDock.thickness + 20, contentWidth > proposed.width {
            proposed.width = contentWidth
        }
        if let edge = dockEdge, let saved = dockSize {
            switch edge {
            case .left, .right:
                if saved.width > proposed.width { proposed.width = saved.width }
            case .top, .bottom:
                if saved.height > proposed.height { proposed.height = saved.height }
            }
        }
        let screenRect = SnapRect(x: vis.minX, y: vis.minY, width: vis.width, height: vis.height)
        let fitted = PanelFrame.inside(proposed, screen: screenRect, edge: dockEdge)
        let line = String(format: "Phosphor dock %@: proposed=(%.0f,%.0f,%.0f,%.0f) screen=(%.0f,%.0f,%.0f,%.0f) frame=(%.0f,%.0f,%.0f,%.0f) edge=%@",
                          frameReason ?? "setFrame",
                          proposed.x, proposed.y, proposed.width, proposed.height,
                          screenRect.x, screenRect.y, screenRect.width, screenRect.height,
                          fitted.x, fitted.y, fitted.width, fitted.height,
                          dockEdge?.rawValue ?? "none")
        _ = DockLog.write(line, directory: Paths.support)
        NSLog("%@", line)
        return NSRect(x: fitted.x, y: fitted.y, width: fitted.width, height: fitted.height)
    }

    private static func rectText(_ rect: NSRect) -> String {
        String(format: "(%.0f,%.0f,%.0f,%.0f)", rect.minX, rect.minY, rect.width, rect.height)
    }

    /// The screen under the part of the window that is still visible. A window that has grown
    /// past the right edge would otherwise be assigned to the next monitor.
    private func screenForSliver(_ frame: NSRect) -> NSScreen? {
        let probe: NSPoint
        switch dockEdge {
        case .left:
            probe = NSPoint(x: frame.maxX - 1, y: frame.midY)
        case .bottom:
            probe = NSPoint(x: frame.midX, y: frame.maxY - 1)
        case .top:
            probe = NSPoint(x: frame.midX, y: frame.minY + 1)
        case .right, nil:
            probe = NSPoint(x: frame.minX + 1, y: frame.midY)
        }
        if let hit = NSScreen.screens.first(where: { $0.frame.contains(probe) }) { return hit }
        return screenFor(frame: frame)
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown {
            let p = event.locationInWindow
            NSLog("Phosphor panel mouseDown loc=(%.0f, dy %.0f) clickCount=%d ignores=%d key=%d",
                  p.x, frame.height - p.y, event.clickCount, ignoresMouseEvents ? 1 : 0, isKeyWindow ? 1 : 0)
        }
        if event.type == .rightMouseDown {
            if Self.onRightClick?(event) == true { return }
        }
        if event.type == .mouseMoved || event.type == .leftMouseDragged {
            updateResizeCursor(at: event.locationInWindow)
        }
        if event.type == .leftMouseDown {
            let thin = frame.width <= EdgeDock.thickness + 2 || frame.height <= EdgeDock.thickness + 2
            if thin {
                MainActor.assumeIsolated { self.onStripClick?() }
                let grab = NSEvent.mouseLocation
                while true {
                    guard let ev = NSApp.nextEvent(matching: [.leftMouseDragged, .leftMouseUp],
                                                   until: .distantFuture, inMode: .eventTracking, dequeue: true)
                    else { break }
                    if ev.type == .leftMouseUp { break }
                    if EdgeDock.isDockDrag(fromX: grab.x, fromY: grab.y, toX: NSEvent.mouseLocation.x, toY: NSEvent.mouseLocation.y) {
                        dragWithSnap(from: event)
                        break
                    }
                }
                return
            }
            let p = event.locationInWindow
            let top = CGPoint(x: p.x, y: frame.height - p.y)
            let docked = dockEdge ?? MainActor.assumeIsolated { DockModel.shared.edge }
            let gripKey = MainActor.assumeIsolated { ReorderModel.shared.gripKey(at: top) }
            switch WallDrag.intent(local: p, size: frame.size, docked: docked, inGrip: gripKey != nil) {
            case .dragWindow:
                if WallDrag.inHeader(p, size: frame.size) {
                    // Deliver it to the shield. super.sendEvent drops the first press on an inactive panel.
                    if let chrome = contentView as? HUDChrome {
                        chrome.headerShield.mouseDown(with: event)
                    } else {
                        dragWithSnap(from: event)
                    }
                    return
                }
                dragWithSnap(from: event)
                return
            case .grip:
                if let gripKey { trackGrip(gripKey, from: event) }
                return
            case .resize(let edge):
                resize(from: event, edge: edge)
                return
            case .pass:
                break
            }
            let before = frame.origin
            dragWithSnap(from: event)
            if frame.origin == before {
                MainActor.assumeIsolated {
                    if DockModel.shared.edge != nil { DockModel.shared.pinned = true }
                }
            }
            if frame.origin == before,
               let up = NSEvent.mouseEvent(with: .leftMouseUp, location: event.locationInWindow,
                                           modifierFlags: event.modifierFlags, timestamp: event.timestamp,
                                           windowNumber: event.windowNumber, context: nil,
                                           eventNumber: event.eventNumber, clickCount: event.clickCount,
                                           pressure: 0) {
                super.sendEvent(event)
                super.sendEvent(up)
            }
            return
        }
        super.sendEvent(event)
    }

    private func updateResizeCursor(at p: NSPoint) {
        if let edge = ResizeEdge.at(p, size: frame.size) {
            edge.cursor.set()
        } else {
            NSCursor.arrow.set()
        }
    }

    /// The ≡ handle consumes the mouse. The window origin is not part of this drag.
    private func trackGrip(_ key: String, from start: NSEvent) {
        let origin = frame.origin
        let movable = isMovableByWindowBackground
        isMovableByWindowBackground = false
        defer { isMovableByWindowBackground = movable }
        let startTop = frame.height - start.locationInWindow.y
        MainActor.assumeIsolated { ReorderModel.shared.dragging = key }
        let deadline = Date().addingTimeInterval(1)
        while Date() < deadline {
            guard let ev = NSApp.nextEvent(matching: [.leftMouseDragged, .leftMouseUp],
                                           until: deadline, inMode: .eventTracking, dequeue: true)
            else { break }
            if ev.type == .leftMouseUp { break }
            let dy = (frame.height - ev.locationInWindow.y) - startTop
            MainActor.assumeIsolated { ReorderModel.shared.offset = dy }
        }
        MainActor.assumeIsolated {
            self.onGripEnd?(key)
            ReorderModel.shared.dragging = nil
            ReorderModel.shared.offset = 0
        }
        if frame.origin != origin { setFrameOrigin(origin) }
    }

    // MARK: Magnetic drag

    /// The header shield calls this from mouseDown.
    func beginWindowDrag(with event: NSEvent) {
        dragWithSnap(from: event)
    }

    /// Screen point of an event aimed at this window. A posted audit event has no cursor.
    private func screenPoint(of event: NSEvent) -> NSPoint {
        if event.windowNumber == windowNumber {
            return convertPoint(toScreen: event.locationInWindow)
        }
        return NSEvent.mouseLocation
    }

    private func dragWithSnap(from start: NSEvent) {
        // A drag is not pinned to an edge. Pinning here is what made diagonals miss the corner.
        onDragStart?()
        dockEdge = nil
        dockSize = nil
        let grab = screenPoint(of: start)
        let origin0 = frame.origin
        let offset = NSPoint(x: grab.x - origin0.x, y: grab.y - origin0.y)
        var dragged = false
        while true {
            guard let ev = NSApp.nextEvent(matching: [.leftMouseDragged, .leftMouseUp],
                                           until: .distantFuture, inMode: .eventTracking, dequeue: true)
            else { break }
            if ev.type == .leftMouseUp { break }
            let loc = screenPoint(of: ev)
            if EdgeDock.isDockDrag(fromX: grab.x, fromY: grab.y, toX: loc.x, toY: loc.y) { dragged = true }
            let proposed = SnapRect(x: loc.x - offset.x, y: loc.y - offset.y,
                                    width: frame.width, height: frame.height)
            let next = PanelDrag.moving(proposed, screen: visibleSnap(for: proposed))
            setFrameOrigin(NSPoint(x: next.x, y: next.y))
            invalidateShadow()
        }
        if dragged {
            // The release stays where the pointer left it. A drop does not snap and does not hide.
            onDragEnd?()
        }
    }

    /// The audit drops the panel at `origin` the way a pointer release does.
    func finishDrag(at origin: NSPoint, size: NSSize, pointer: NSPoint? = nil) {
        dockEdge = nil
        dockSize = nil
        releasePointer = pointer
        setFrame(NSRect(x: origin.x, y: origin.y, width: size.width, height: size.height),
                 display: true, animate: false)
        onDragEnd?()
        releasePointer = nil
    }

    private func visibleSnap(for proposed: SnapRect) -> SnapRect {
        let rect = NSRect(x: proposed.x, y: proposed.y, width: proposed.width, height: proposed.height)
        guard let host = screenFor(frame: rect) ?? NSScreen.main else {
            return SnapRect(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height)
        }
        return EdgeDock.dragScreen(
            display: SnapRect(x: host.frame.minX, y: host.frame.minY, width: host.frame.width, height: host.frame.height),
            visible: SnapRect(x: host.visibleFrame.minX, y: host.visibleFrame.minY, width: host.visibleFrame.width, height: host.visibleFrame.height))
    }

    // MARK: Edge / corner resize

    private func resize(from start: NSEvent, edge: ResizeEdge) {
        let startFrame = frame
        let startMouse = NSEvent.mouseLocation
        let limits = screenFor(frame: startFrame)?.visibleFrame
        edge.cursor.push()
        defer { NSCursor.pop() }
        while true {
            guard let ev = NSApp.nextEvent(matching: [.leftMouseDragged, .leftMouseUp],
                                           until: .distantFuture, inMode: .eventTracking, dequeue: true)
            else { break }
            if ev.type == .leftMouseUp { break }
            let mouse = NSEvent.mouseLocation
            let dx = mouse.x - startMouse.x
            let dy = mouse.y - startMouse.y
            var f = startFrame
            if edge.isEast { f.size.width = startFrame.width + dx }
            if edge.isWest {
                f.size.width = startFrame.width - dx
                f.origin.x = startFrame.maxX - f.size.width
            }
            if edge.isNorth { f.size.height = startFrame.height + dy }
            if edge.isSouth {
                f.size.height = startFrame.height - dy
                f.origin.y = startFrame.maxY - f.size.height
            }
            f.size.width = max(minSize.width, f.size.width)
            f.size.height = max(minSize.height, f.size.height)
            if edge.isWest { f.origin.x = startFrame.maxX - f.size.width }
            if edge.isSouth { f.origin.y = startFrame.maxY - f.size.height }
            if let vis = limits {
                // Don't let the window be dragged larger than the visible screen.
                f.size.width = min(f.size.width, vis.width)
                f.size.height = min(f.size.height, vis.height)
                if edge.isWest { f.origin.x = startFrame.maxX - f.size.width }
                if edge.isSouth { f.origin.y = startFrame.maxY - f.size.height }
            }
            setFrame(f, display: true, animate: false)
            invalidateShadow()
        }
        onUserResize?(frame.size)
    }

    private func screenFor(frame: NSRect) -> NSScreen? {
        NSScreen.screens.max(by: { $0.frame.intersection(frame).area < $1.frame.intersection(frame).area })
            ?? NSScreen.main
    }
}

private extension NSRect {
    var area: CGFloat { width * height }
}

extension NSWindow {
    /// Alpha of this window's own pixel at an AppKit screen point. Negative when the capture fails.
    func pixelAlpha(atScreen point: NSPoint) -> CGFloat {
        guard let primary = NSScreen.screens.first(where: { $0.frame.origin == .zero }) ?? NSScreen.main else { return -1 }
        let rect = CGRect(x: floor(point.x), y: floor(primary.frame.height - point.y), width: 1, height: 1)
        guard let image = CGWindowListCreateImage(rect, .optionIncludingWindow, CGWindowID(windowNumber),
                                                   [.boundsIgnoreFraming, .nominalResolution]),
              image.width > 0, image.height > 0 else { return -1 }
        let rep = NSBitmapImageRep(cgImage: image)
        let px = min(max(0, rep.pixelsWide / 2), max(0, rep.pixelsWide - 1))
        let py = min(max(0, rep.pixelsHigh / 2), max(0, rep.pixelsHigh - 1))
        guard rep.pixelsWide > 0, rep.pixelsHigh > 0, let color = rep.colorAt(x: px, y: py) else { return -1 }
        return color.usingColorSpace(.deviceRGB)?.alphaComponent ?? color.alphaComponent
    }
}

/// Other on-screen floating HUD panels (일정, other Phosphor windows, similar floaters)
/// discovered via the window list. Images and window contents are never captured.
enum CompanionWindows {
    static func frames(excluding panel: NSWindow) -> [SnapRect] {
        let opts: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let list = CGWindowListCopyWindowInfo(opts, kCGNullWindowID) as? [[String: Any]] else { return [] }
        let mine = CGWindowID(panel.windowNumber)
        let myPID = pid_t(ProcessInfo.processInfo.processIdentifier)
        let primaryH = NSScreen.screens.first { $0.frame.origin == .zero }?.frame.height
            ?? NSScreen.main?.frame.height ?? 0
        let skipOwners: Set<String> = [
            "Window Server", "Dock", "Control Center", "Control Centre",
            "Notification Center", "Notification Centre", "System Settings",
            "Spotlight", "Item-0", "Wi-Fi", "Wallpaper", "WindowManager"
        ]
        var out: [SnapRect] = []
        for w in list {
            let number = w[kCGWindowNumber as String] as? CGWindowID ?? 0
            if number == mine { continue }
            if (w[kCGWindowOwnerPID as String] as? pid_t) == myPID { continue }
            let alpha = w[kCGWindowAlpha as String] as? Double ?? 1
            if alpha < 0.15 { continue }
            let owner = (w[kCGWindowOwnerName as String] as? String) ?? ""
            if skipOwners.contains(owner) { continue }
            let name = (w[kCGWindowName as String] as? String) ?? ""
            let layer = w[kCGWindowLayer as String] as? Int ?? 0
            guard let b = w[kCGWindowBounds as String] as? [String: Double],
                  let x = b["X"], let y = b["Y"], let width = b["Width"], let height = b["Height"]
            else { continue }
            if width < 80 || height < 60 { continue }
            if width > 1600 && height > 900 { continue }

            let named = owner.contains("일정") || name.contains("일정")
                || owner.localizedCaseInsensitiveContains("Iljeong")
                || owner.localizedCaseInsensitiveContains("Schedule")
                || owner.localizedCaseInsensitiveContains("Phosphor")
            let floatingHUD = (3...8).contains(layer) && width <= 720 && height <= 1100
            guard named || floatingHUD else { continue }

            // Quartz bounds are top-left origin; AppKit frames are bottom-left origin.
            let cocoaY = primaryH - y - height
            out.append(SnapRect(x: x, y: cocoaY, width: width, height: height))
        }
        return out
    }
}

extension HUDPanel {
    /// Provider row under a right-click, if any (window coords, top-left origin like SwiftUI global).
    func providerKey(at windowPoint: NSPoint) -> String? {
        let p = CGPoint(x: windowPoint.x, y: frame.height - windowPoint.y)
        return MainActor.assumeIsolated {
            ReorderModel.shared.frames.first { $0.value.insetBy(dx: -4, dy: -2).contains(p) }?.key
        }
    }
}

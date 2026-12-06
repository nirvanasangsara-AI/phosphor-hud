import Foundation

/// Axis-aligned rectangle in AppKit coordinates (origin at the bottom-left, y up).
public struct SnapRect: Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x; self.y = y; self.width = width; self.height = height
    }

    public var minX: Double { x }
    public var minY: Double { y }
    public var maxX: Double { x + width }
    public var maxY: Double { y + height }
    public var midX: Double { x + width / 2 }
    public var midY: Double { y + height / 2 }

    public func offset(dx: Double, dy: Double) -> SnapRect {
        SnapRect(x: x + dx, y: y + dy, width: width, height: height)
    }
}

public struct SnapConfig: Equatable, Sendable {
    public var threshold: Double
    public var gap: Double
    /// 10pt is inside the 8–12pt snap distance. The panel eases that far on mouse-up and no farther.
    public init(threshold: Double = 10, gap: Double = 4) {
        self.threshold = threshold
        self.gap = gap
    }
}

/// Magnetic snapping of a floating HUD to the screen's visible frame and companion windows.
public enum WindowSnap {
    /// If `bypass` is true (Option held), `frame` is returned unchanged.
    public static func snap(_ frame: SnapRect,
                            visibleScreen: SnapRect,
                            companions: [SnapRect],
                            config: SnapConfig = SnapConfig(),
                            bypass: Bool = false) -> SnapRect {
        if bypass { return frame }
        var dx: Double?
        var dy: Double?
        func consider(_ delta: Double, into axis: inout Double?) {
            guard abs(delta) <= config.threshold else { return }
            if axis == nil || abs(delta) < abs(axis!) { axis = delta }
        }

        let g = config.gap
        consider(visibleScreen.minX + g - frame.minX, into: &dx)
        consider(visibleScreen.maxX - g - frame.maxX, into: &dx)
        consider(visibleScreen.minY + g - frame.minY, into: &dy)
        consider(visibleScreen.maxY - g - frame.maxY, into: &dy)

        for c in companions {
            // Adjacent edges: left-to-right, right-to-left, bottom-to-top, top-to-bottom.
            consider(c.maxX + g - frame.minX, into: &dx)
            consider(c.minX - g - frame.maxX, into: &dx)
            consider(c.maxY + g - frame.minY, into: &dy)
            consider(c.minY - g - frame.maxY, into: &dy)
            // Alignment: left-to-left, right-to-right, bottom-to-bottom, top-to-top.
            consider(c.minX - frame.minX, into: &dx)
            consider(c.maxX - frame.maxX, into: &dx)
            consider(c.minY - frame.minY, into: &dy)
            consider(c.maxY - frame.maxY, into: &dy)
        }

        return frame.offset(dx: dx ?? 0, dy: dy ?? 0)
    }
}

/// A drag moves freely. The edge snap runs once, when the pointer is released.
public enum PanelDrag {
    public static func moving(_ proposed: SnapRect, screen: SnapRect) -> SnapRect {
        PanelFrame.inside(proposed, screen: screen, edge: nil)
    }

    /// `pointer` is where the mouse was released. A tall panel's top can sit within the snap
    /// distance of the menu bar while the pointer is in the middle. Only the edge the pointer
    /// is actually near snaps, so a 35% release does not jump upward.
    public static func released(_ proposed: SnapRect, screen: SnapRect,
                                companions: [SnapRect] = [],
                                config: SnapConfig = SnapConfig(),
                                pointer: (x: Double, y: Double)? = nil) -> SnapRect {
        let snapped = WindowSnap.snap(proposed, visibleScreen: screen, companions: companions, config: config)
        guard let pointer else { return PanelFrame.inside(snapped, screen: screen, edge: nil) }
        // Snap only the axis the pointer itself is within the snap distance of. A tall panel
        // whose top is near the menu bar does not jump if the pointer is still on the title bar.
        let band = config.threshold
        let nearX = pointer.x - screen.minX <= band || screen.maxX - pointer.x <= band
        let nearY = pointer.y - screen.minY <= band || screen.maxY - pointer.y <= band
        var kept = proposed
        if nearX { kept.x = snapped.x }
        if nearY { kept.y = snapped.y }
        return PanelFrame.inside(kept, screen: screen, edge: nil)
    }
}

/// A HUD that has been snapped to a screen edge tucks into a thin strip on that edge
/// and slides back out when the pointer comes near, even if the pointer is not yet inside the panel.
public enum DockEdge: String, Equatable, Sendable {
    case left, right, top, bottom
}

public enum EdgeDock {
    public static let thickness: Double = 14
    /// The pointer must be this close to the screen edge itself before a tucked panel can open.
    public static let wallBand: Double = 2
    /// How long the pointer must stay on that edge before the panel opens.
    public static let wallDwell: Double = 0.15
    /// How long the pointer must stay off the open panel before it tucks. Stops a leave/reopen race.
    public static let leaveDwell: Double = 0.25
    /// After tucking, ignore the wall briefly so the strip does not pop back under the pointer.
    /// Short enough that the next deliberate hover is not swallowed.
    public static let reopenHold: Double = 0.12
    /// Extra points around the 14-point strip. A cursor on the corner is often just outside the window.
    public static let hoverSlop: Double = 12
    /// Corner square that counts when the strip sits against that corner.
    public static let cornerReach: Double = 28

    /// An open panel stays open while the pointer is on the panel or its card.
    /// The screen-edge wall opens a tucked strip. It does not hold an open panel,
    /// or a pointer that slides off the bottom-left corner never lets the panel tuck.
    public static func staysOpen(onPanel: Bool, onDetail: Bool) -> Bool {
        onPanel || onDetail
    }

    /// A pointer movement this long is a drag. A click, or a smaller twitch, is not.
    public static let dragMinimum: Double = 6

    public static func isDockDrag(fromX: Double, fromY: Double, toX: Double, toY: Double) -> Bool {
        let dx = toX - fromX, dy = toY - fromY
        return (dx * dx + dy * dy) >= dragMinimum * dragMinimum
    }

    /// A saved frame that fills the visible height (or width) is shortened and centered on that axis
    /// so it is not sitting on an edge. A panel that only touches one edge is left where it was.
    public static func restoredFrame(_ frame: SnapRect, on screen: SnapRect, tolerance: Double = 18) -> SnapRect {
        var f = frame
        let margin = tolerance + 1
        if f.height >= screen.height - tolerance {
            f.height = max(32, screen.height - margin * 2)
            f.y = screen.midY - f.height / 2
        }
        if f.width >= screen.width - tolerance {
            f.width = max(32, screen.width - margin * 2)
            f.x = screen.midX - f.width / 2
        }
        return f
    }

    public struct EdgeDistances: Equatable, Sendable {
        public var left: Double
        public var right: Double
        public var bottom: Double
        public var top: Double
        public init(left: Double, right: Double, bottom: Double, top: Double) {
            self.left = left
            self.right = right
            self.bottom = bottom
            self.top = top
        }
    }

    /// Absolute distance from each side of `frame` to the same side of `screen`.
    /// Pass the display's full frame, not its visibleFrame: a Dock inset makes the right
    /// distance look large even when the window is flush with the display edge.
    public static func edgeDistances(_ frame: SnapRect, on screen: SnapRect) -> EdgeDistances {
        EdgeDistances(left: abs(frame.minX - screen.minX),
                      right: abs(frame.maxX - screen.maxX),
                      bottom: abs(frame.minY - screen.minY),
                      top: abs(frame.maxY - screen.maxY))
    }

    /// The edge to tuck against. A corner is within range of two sides; the closer side wins.
    /// The top and bottom of the usable screen count too, so the menu bar and Dock do not
    /// keep a window that the user pushed there from collapsing.
    public static func attach(frame: SnapRect, display: SnapRect, visible: SnapRect, tolerance: Double) -> (edge: DockEdge, screen: SnapRect)? {
        func distance(_ edge: DockEdge, on screen: SnapRect) -> Double {
            let d = edgeDistances(frame, on: screen)
            switch edge {
            case .left: return d.left
            case .right: return d.right
            case .bottom: return d.bottom
            case .top: return d.top
            }
        }
        let onDisplay = edge(of: frame, on: display, tolerance: tolerance)
        let onVisible = edge(of: frame, on: visible, tolerance: tolerance)
        let hit: (edge: DockEdge, screen: SnapRect)?
        switch (onDisplay, onVisible) {
        case let (d?, v?):
            hit = distance(d, on: display) <= distance(v, on: visible) ? (d, display) : (v, visible)
        case let (d?, nil): hit = (d, display)
        case let (nil, v?): hit = (v, visible)
        case (nil, nil): hit = nil
        }
        guard let hit else { return nil }
        // The menu bar covers the display's top. A top strip sits on the visible top, just under it.
        if hit.edge == .top { return (.top, visible) }
        return hit
    }

    /// A drag that actually moves the panel leaves the edge it was on, so it can drop on another one.
    /// A click keeps the edge.
    public static func edgeWhileDragging(saved: DockEdge?, moved: Bool) -> DockEdge? {
        moved ? nil : saved
    }

    /// Where a drag may sit. Flush with the display on the left, right, and bottom.
    /// The top stops at the menu bar (`visible.maxY`), so a Dock inset on the left cannot push a flush drop inward.
    public static func dragScreen(display: SnapRect, visible: SnapRect) -> SnapRect {
        let height = max(1, visible.maxY - display.minY)
        return SnapRect(x: display.minX, y: display.minY, width: display.width, height: height)
    }

    /// After a drag, hide only when the window is flush and the pointer is on that same edge.
    /// A tall panel near the menu bar, or a pointer still in the middle, does not arm a hide.
    public static func armsHide(frame: SnapRect, pointerX: Double, pointerY: Double,
                                screen: SnapRect, band: Double = SnapConfig().threshold) -> DockEdge? {
        guard let edge = edge(of: frame, on: screen, tolerance: band) else { return nil }
        let point = SnapRect(x: pointerX, y: pointerY, width: 0, height: 0)
        let distance = edgeDistances(point, on: screen)
        let pointerDistance: Double
        switch edge {
        case .left: pointerDistance = distance.left
        case .right: pointerDistance = distance.right
        case .bottom: pointerDistance = distance.bottom
        case .top: pointerDistance = distance.top
        }
        guard pointerDistance <= band else { return nil }
        return edge
    }

    /// The screen edge `frame` is sitting on, if it is within `tolerance` of that edge.
    public static func edge(of frame: SnapRect, on screen: SnapRect, tolerance: Double = 18) -> DockEdge? {
        let d = edgeDistances(frame, on: screen)
        let pairs: [(DockEdge, Double)] = [(.left, d.left), (.right, d.right), (.bottom, d.bottom), (.top, d.top)]
        guard let best = pairs.min(by: { $0.1 < $1.1 }), best.1 <= tolerance else { return nil }
        return best.0
    }

    /// Thin strip flush with `edge`, keeping the panel's span along that edge.
    public static func strip(_ home: SnapRect, edge: DockEdge, screen: SnapRect) -> SnapRect {
        switch edge {
        case .left:
            return SnapRect(x: screen.minX, y: home.y, width: thickness, height: home.height)
        case .right:
            return SnapRect(x: screen.maxX - thickness, y: home.y, width: thickness, height: home.height)
        case .bottom:
            return SnapRect(x: home.x, y: screen.minY, width: home.width, height: thickness)
        case .top:
            return SnapRect(x: home.x, y: screen.maxY - thickness, width: home.width, height: thickness)
        }
    }

    /// Place `proposed` fully inside `screen`, flush with `edge`. The size is kept when it fits
    /// and shrunk when it does not. The origin is moved so no edge of the panel stays past the
    /// screen. This is the only expand placement. Callers pass the screen's visibleFrame.
    public static func fitted(_ proposed: SnapRect, edge: DockEdge, screen: SnapRect) -> SnapRect {
        let width = min(max(proposed.width, 1), max(screen.width, 1))
        let height = min(max(proposed.height, 1), max(screen.height, 1))
        var x = proposed.x
        var y = proposed.y
        switch edge {
        case .left: x = screen.minX
        case .right: x = screen.maxX - width
        case .bottom: y = screen.minY
        case .top: y = screen.maxY - height
        }
        if x < screen.minX { x = screen.minX }
        if x + width > screen.maxX { x = screen.maxX - width }
        if y < screen.minY { y = screen.minY }
        if y + height > screen.maxY { y = screen.maxY - height }
        return SnapRect(x: x, y: y, width: width, height: height)
    }

    /// Open panel, flush with `edge` and fully inside `screen`. A remembered strip width is widened
    /// so the panel is not left as a sliver on a multi-monitor desktop.
    public static func onScreen(_ home: SnapRect, edge: DockEdge, screen: SnapRect,
                                minimumWidth: Double = 240, minimumHeight: Double = 32) -> SnapRect {
        var width = home.width
        var height = home.height
        switch edge {
        case .left, .right:
            if width < minimumWidth { width = minimumWidth }
        case .top, .bottom:
            if height < minimumHeight { height = minimumHeight }
        }
        width = min(width, max(screen.width, 1))
        height = min(height, max(screen.height, 1))
        var x = home.x
        var y = home.y
        switch edge {
        case .left: x = screen.minX
        case .right: x = screen.maxX - width
        case .bottom: y = screen.minY
        case .top: y = screen.maxY - height
        }
        if x < screen.minX { x = screen.minX }
        if x + width > screen.maxX { x = screen.maxX - width }
        if y < screen.minY { y = screen.minY }
        if y + height > screen.maxY { y = screen.maxY - height }
        return SnapRect(x: x, y: y, width: width, height: height)
    }

    /// Full panel, pinned to the same edge it tucked into.
    public static func expanded(_ home: SnapRect, edge: DockEdge, screen: SnapRect) -> SnapRect {
        switch edge {
        case .left:
            return SnapRect(x: screen.minX, y: home.y, width: home.width, height: home.height)
        case .right:
            return SnapRect(x: screen.maxX - home.width, y: home.y, width: home.width, height: home.height)
        case .bottom:
            return SnapRect(x: home.x, y: screen.minY, width: home.width, height: home.height)
        case .top:
            return SnapRect(x: home.x, y: screen.maxY - home.height, width: home.width, height: home.height)
        }
    }

    /// True when the pointer is within `wallBand` of the screen edge, along the tucked panel's span.
    /// Ten points away is not enough. The open panel is not included; that check is `contains`.
    public static func onWall(x: Double, y: Double, edge: DockEdge, screen: SnapRect, span home: SnapRect, band: Double = wallBand) -> Bool {
        let pad = 24.0
        switch edge {
        case .left:
            return x >= screen.minX && x <= screen.minX + band && y >= home.minY - pad && y <= home.maxY + pad
        case .right:
            return x <= screen.maxX && x >= screen.maxX - band && y >= home.minY - pad && y <= home.maxY + pad
        case .bottom:
            return y >= screen.minY && y <= screen.minY + band && x >= home.minX - pad && x <= home.maxX + pad
        case .top:
            return y <= screen.maxY && y >= screen.maxY - band && x >= home.minX - pad && x <= home.maxX + pad
        }
    }

    public static func contains(x: Double, y: Double, rect: SnapRect) -> Bool {
        x >= rect.minX && x <= rect.maxX && y >= rect.minY && y <= rect.maxY
    }

    /// A moved frame that has left every edge should keep its width when that width is a real panel.
    /// Nil means the window is still on an edge and the dock stays.
    public static func contentWidthAfterMove(frame: SnapRect, display: SnapRect, visible: SnapRect, minimumWidth: Double = 240) -> Double? {
        if Collapse.dockEdge(of: frame, on: display) != nil { return nil }
        if edge(of: frame, on: visible, tolerance: Collapse.edgeBand) != nil { return nil }
        guard frame.width >= minimumWidth else { return nil }
        return frame.width
    }

    /// The strip, a few points around it, the screen corner it sits in, or the 2-point edge.
    public static func hoverTarget(x: Double, y: Double, strip: SnapRect, edge: DockEdge, screen: SnapRect, home: SnapRect) -> Bool {
        if nearStrip(x: x, y: y, strip: strip) { return true }
        if inCorner(x: x, y: y, edge: edge, screen: screen, strip: strip) { return true }
        return onWall(x: x, y: y, edge: edge, screen: screen, span: home)
    }

    /// Hovering the tucked strip, or the 2-point screen edge, is enough to open it.
    public static func wantsOpen(pointerX: Double, pointerY: Double, strip: SnapRect, edge: DockEdge, screen: SnapRect, home: SnapRect) -> Bool {
        hoverTarget(x: pointerX, y: pointerY, strip: strip, edge: edge, screen: screen, home: home)
    }

    /// A cursor warp onto the screen edge does not send mouseEntered. The edge pixel still counts,
    /// even when the strip sits a few points in from the bezel.
    /// The usable edge (visibleFrame) counts too. A Dock can sit more than 28pt in from the display edge,
    /// and a jump to that usable edge must still open a tucked strip.
    public static func onVisibleEdge(x: Double, y: Double, edge: DockEdge, visible: SnapRect, strip: SnapRect, band: Double = 16) -> Bool {
        onScreenEdge(x: x, y: y, edge: edge, screen: visible, strip: strip, band: band)
    }

    public static func onScreenEdge(x: Double, y: Double, edge: DockEdge, screen: SnapRect, strip: SnapRect, band: Double = 28) -> Bool {
        let along: Bool
        switch edge {
        case .left, .right:
            along = y >= strip.minY - band && y <= strip.maxY + band
            let on = edge == .left
                ? x >= screen.minX - 2 && x <= screen.minX + band
                : x <= screen.maxX + 2 && x >= screen.maxX - band
            return on && along
        case .bottom, .top:
            along = x >= strip.minX - band && x <= strip.maxX + band
            let on = edge == .bottom
                ? y >= screen.minY - 2 && y <= screen.minY + band
                : y <= screen.maxY + 2 && y >= screen.maxY - band
            return on && along
        }
    }

    public static func nearStrip(x: Double, y: Double, strip: SnapRect, slop: Double = hoverSlop) -> Bool {
        let grown = SnapRect(x: strip.x - slop, y: strip.y - slop, width: strip.width + slop * 2, height: strip.height + slop * 2)
        return contains(x: x, y: y, rect: grown)
    }

    /// The screen corner next to a strip that is already against that corner.
    public static func inCorner(x: Double, y: Double, edge: DockEdge, screen: SnapRect, strip: SnapRect, reach: Double = cornerReach) -> Bool {
        func near(_ a: Double, _ b: Double) -> Bool { abs(a - b) <= reach }
        switch edge {
        case .left, .right:
            let xOk = edge == .left
                ? x >= screen.minX && x <= screen.minX + reach
                : x <= screen.maxX && x >= screen.maxX - reach
            guard xOk else { return false }
            if near(strip.minY, screen.minY), y >= screen.minY, y <= screen.minY + reach { return true }
            if near(strip.maxY, screen.maxY), y <= screen.maxY, y >= screen.maxY - reach { return true }
            return false
        case .bottom, .top:
            let yOk = edge == .bottom
                ? y >= screen.minY && y <= screen.minY + reach
                : y <= screen.maxY && y >= screen.maxY - reach
            guard yOk else { return false }
            if near(strip.minX, screen.minX), x >= screen.minX, x <= screen.minX + reach { return true }
            if near(strip.maxX, screen.maxX), x <= screen.maxX, x >= screen.maxX - reach { return true }
            return false
        }
    }

    /// True once the pointer has stayed on the wall for `dwell` seconds.
    public static func dwellReady(since: Date?, now: Date, dwell: Double = wallDwell) -> Bool {
        guard let since else { return false }
        return now.timeIntervalSince(since) >= dwell
    }
}

/// After the pointer leaves an open edge panel, the strip must not pop back open
/// while the pointer is still on that edge. It arms again once the pointer is off.
public struct EdgeReopen: Equatable, Sendable {
    public var armed: Bool

    public init(armed: Bool) { self.armed = armed }

    public static let ready = EdgeReopen(armed: true)

    public func leaving() -> EdgeReopen { EdgeReopen(armed: false) }

    /// `wantsOpen` is the tucked strip or the screen-edge wall.
    public func tick(wantsOpen: Bool) -> (state: EdgeReopen, mayOpen: Bool) {
        if !wantsOpen { return (EdgeReopen(armed: true), false) }
        return (self, armed)
    }
}

/// Every panel frame change uses this. With an edge, the panel is pinned to that edge.
/// Without one, a frame that already fits is left where it is, and a frame past the right
/// or bottom is slid back inside `screen`.
public enum PanelFrame {
    public static func inside(_ proposed: SnapRect, screen: SnapRect, edge: DockEdge? = nil) -> SnapRect {
        if let edge { return EdgeDock.fitted(proposed, edge: edge, screen: screen) }
        let width = min(max(proposed.width, 1), max(screen.width, 1))
        let height = min(max(proposed.height, 1), max(screen.height, 1))
        var x = proposed.x
        var y = proposed.y
        if x + width > screen.maxX { x = screen.maxX - width }
        if x < screen.minX { x = screen.minX }
        if y + height > screen.maxY { y = screen.maxY - height }
        if y < screen.minY { y = screen.minY }
        return SnapRect(x: x, y: y, width: width, height: height)
    }
}

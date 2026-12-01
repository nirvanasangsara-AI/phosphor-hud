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
    public init(threshold: Double = 14, gap: Double = 4) {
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

/// A HUD that has been snapped to a screen edge tucks into a thin strip on that edge
/// and slides back out when the pointer comes near, even if the pointer is not yet inside the panel.
public enum DockEdge: String, Equatable, Sendable {
    case left, right, top, bottom
}

public enum EdgeDock {
    public static let thickness: Double = 14
    /// How close the pointer must be to the screen edge, outside the strip, before the panel slides out.
    public static let approach: Double = 36

    /// The screen edge `frame` is sitting on, if it is within `tolerance` of that edge.
    public static func edge(of frame: SnapRect, on screen: SnapRect, tolerance: Double = 18) -> DockEdge? {
        let pairs: [(DockEdge, Double)] = [
            (.left, abs(frame.minX - screen.minX)),
            (.right, abs(frame.maxX - screen.maxX)),
            (.bottom, abs(frame.minY - screen.minY)),
            (.top, abs(frame.maxY - screen.maxY)),
        ]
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

    /// True when the pointer is inside the open panel, or within `approach` of the docked screen edge
    /// along the panel's span. The pointer does not have to be inside the thin strip.
    public static func shouldPeek(x: Double, y: Double, edge: DockEdge, screen: SnapRect, expanded home: SnapRect) -> Bool {
        if x >= home.minX && x <= home.maxX && y >= home.minY && y <= home.maxY { return true }
        let pad = 24.0
        switch edge {
        case .left:
            return x <= screen.minX + approach && y >= home.minY - pad && y <= home.maxY + pad
        case .right:
            return x >= screen.maxX - approach && y >= home.minY - pad && y <= home.maxY + pad
        case .bottom:
            return y <= screen.minY + approach && x >= home.minX - pad && x <= home.maxX + pad
        case .top:
            return y >= screen.maxY - approach && x >= home.minX - pad && x <= home.maxX + pad
        }
    }
}

import AppKit
import CoreGraphics
import Foundation
import Testing
import PhosphorCore
@testable import Phosphor

/// Scripted Mac UI harness. `swift test` on the macOS release job runs this before the app is packed,
/// so a draft is not attached when edge tuck, hover, undock, quit, or a dataless ledger regresses.
@Suite struct HUDFlowTests {
    @Test @MainActor func pinnedCardTooltipsLogHitAndShowAfterEveryReregister() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("phosphor-hover-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let view = DayCardHoverSurface()
        view.logDirectory = dir
        view.frame = NSRect(x: 0, y: 0, width: 320, height: 180)
        view.frames = [
            "title": CGRect(x: 8, y: 8, width: 280, height: 24),
            "claude": CGRect(x: 8, y: 40, width: 280, height: 24),
            "total": CGRect(x: 8, y: 80, width: 280, height: 24),
        ]
        view.tips = [
            "title": String(repeating: "d", count: 169),
            "claude": String(repeating: "c", count: 88),
            "total": String(repeating: "t", count: 122),
        ]
        let window = NSWindow(contentRect: NSRect(x: 120, y: 120, width: 330, height: 200),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = view
        window.acceptsMouseMovedEvents = true
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }

        view.logRegionsIfNeeded()
        view.installTracking()
        // A ledger re-render updates the same view without changing which rows exist.
        view.frame = NSRect(x: 0, y: 0, width: 330, height: 200)
        view.installTracking()
        view.installTracking()
        let area = try #require(view.trackingAreas.first)
        #expect(view.trackingAreas.count == 1)
        #expect(area.options.contains(.mouseMoved))
        #expect(area.options.contains(.activeAlways))
        #expect(area.rect.width == 330)
        #expect(area.rect.height == 200)

        for id in ["title", "claude", "total"] {
            let rect = try #require(view.frames[id])
            let local = NSPoint(x: rect.midX, y: view.bounds.height - rect.midY)
            #expect(area.rect.contains(local))
            let screen = window.convertPoint(toScreen: local)
            let posted = CGEvent(mouseEventSource: nil, mouseType: .mouseMoved,
                                 mouseCursorPosition: screen, mouseButton: .left)
            posted?.post(tap: .cghidEventTap)
            let event = try #require(NSEvent.mouseEvent(with: .mouseMoved, location: local, modifierFlags: [],
                                                        timestamp: ProcessInfo.processInfo.systemUptime,
                                                        windowNumber: window.windowNumber, context: nil,
                                                        eventNumber: 0, clickCount: 0, pressure: 0))
            window.sendEvent(event)
            // The window server calls the tracking-area owner. A borderless test window does not
            // always do that hit-test, so deliver the same event to the owner of this area.
            (area.owner as? NSView)?.mouseMoved(with: event)
        }

        let log = try String(contentsOf: dir.appendingPathComponent("hover.log"), encoding: .utf8)
        #expect(log.contains("regions"))
        #expect(log.contains("tracking 330x200"))
        for id in ["title", "claude", "total"] {
            #expect(log.contains("hit id=\(id)"))
            #expect(log.contains("show id=\(id)"))
        }
    }

    @Test func edgeTuckOpensOnTheStripAndClamps() {
        let display = SnapRect(x: 0, y: 0, width: 3200, height: 1800)
        let home = SnapRect(x: 2870, y: 80, width: 330, height: 500)
        #expect(Collapse.dockEdge(of: home, on: display) == .right)
        let strip = EdgeDock.strip(home, edge: .right, screen: display)
        #expect(strip.width == EdgeDock.thickness)
        #expect(EdgeDock.wantsOpen(pointerX: strip.midX, pointerY: strip.midY,
                                   strip: strip, edge: .right, screen: display, home: home))
        let opened = EdgeDock.fitted(home, edge: .right, screen: display)
        #expect(opened.width == 330)
        #expect(opened.maxX <= display.maxX + 0.1)
        #expect(opened.minX >= display.minX - 0.1)
    }

    @Test func anOffEdgeResizeDropsTheDockAndKeepsTheNewWidth() {
        let display = SnapRect(x: 0, y: 0, width: 3200, height: 1800)
        let moved = SnapRect(x: 1920, y: 80, width: 330, height: 500)
        #expect(EdgeDock.contentWidthAfterMove(frame: moved, display: display, visible: display) == 330)
        let strip = EdgeDock.strip(SnapRect(x: 2870, y: 80, width: 330, height: 500), edge: .right, screen: display)
        #expect(EdgeDock.contentWidthAfterMove(frame: strip, display: display, visible: display) == nil)
    }

    @Test @MainActor func quitReturnsWithoutWaitingAndADatalessLedgerIsNotRead() {
        let missing = FileManager.default.temporaryDirectory
            .appendingPathComponent("phosphor-quit-\(UUID().uuidString).json")
        let start = Date()
        #expect(HostLedgers.coordinatedData(at: missing) == nil)
        #expect(Date().timeIntervalSince(start) < 1)

        let ready = URL(fileURLWithPath: "/tmp/ready.json")
        let stuck = URL(fileURLWithPath: "/tmp/icloud-dataless.json")
        let split = HostLedgers.plan([(ready, .ready), (stuck, .dataless)])
        #expect(split.read == [ready])
        #expect(split.download == [stuck])
        let waited = HostLedgers.deferOffCaller { Thread.sleep(forTimeInterval: 0.3) }
        #expect(waited < 0.5)
    }
}

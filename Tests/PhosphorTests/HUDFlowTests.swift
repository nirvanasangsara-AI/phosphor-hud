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

    @Test @MainActor func draggingTheReorderHandleSavesRowOrderAndDoesNotMoveTheWindow() throws {
        NSApplication.shared.setActivationPolicy(.accessory)
        let panel = HUDPanel()
        panel.setFrame(NSRect(x: 200, y: 180, width: 330, height: 280), display: false)
        panel.orderFrontRegardless()
        defer { panel.orderOut(nil) }
        let origin = panel.frame.origin
        let previous = Prefs.shared.rowOrder
        defer {
            Prefs.shared.rowOrder = previous
            ReorderModel.shared.grips = [:]
            ReorderModel.shared.frames = [:]
            ReorderModel.shared.scopes = [:]
            ReorderModel.shared.dragging = nil
            ReorderModel.shared.offset = 0
        }
        Prefs.shared.rowOrder = []
        ReorderModel.shared.frames = [
            "claude": CGRect(x: 0, y: 10, width: 300, height: 28),
            "codex": CGRect(x: 0, y: 40, width: 300, height: 28),
            "grok": CGRect(x: 0, y: 80, width: 300, height: 28),
        ]
        ReorderModel.shared.grips["codex"] = CGRect(x: 2, y: 40, width: 18, height: 18)
        ReorderModel.shared.scopes["codex"] = ["claude", "codex", "grok"]
        let store = UsageStore(demo: true)
        panel.onGripEnd = { key in
            guard let scope = ReorderModel.shared.scopes[key] else { return }
            ReorderModel.shared.finish(key, scope: scope, store: store)
        }
        func mouse(_ type: NSEvent.EventType, _ y: CGFloat) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: NSPoint(x: 8, y: y),
                               modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                               windowNumber: panel.windowNumber, context: nil,
                               eventNumber: 7, clickCount: 1, pressure: 1)!
        }
        let downY = panel.frame.height - 49
        let dragY = panel.frame.height - 100
        NSApp.postEvent(mouse(.leftMouseDragged, dragY), atStart: false)
        NSApp.postEvent(mouse(.leftMouseUp, dragY), atStart: false)
        panel.sendEvent(mouse(.leftMouseDown, downY))
        #expect(panel.frame.origin == origin)
        #expect(Prefs.shared.rowOrder == ["claude", "grok", "codex"])
    }

    @Test func aStripPressIsADragOnBothWalls() {
        let size = NSSize(width: 438, height: 1000)
        for x in 0...14 {
            let left = WallDrag.intent(local: NSPoint(x: CGFloat(x), y: 400), size: size, docked: .left, inGrip: true)
            let right = WallDrag.intent(local: NSPoint(x: size.width - CGFloat(x), y: 400), size: size, docked: .right, inGrip: false)
            #expect(left == .dragWindow)
            #expect(right == .dragWindow)
        }
        for x in [15, 20, 30] as [CGFloat] {
            let left = WallDrag.intent(local: NSPoint(x: x, y: 10), size: size, docked: .left, inGrip: true)
            #expect(left == .dragWindow)
        }
        let free = WallDrag.intent(local: NSPoint(x: 2, y: 400), size: size, docked: nil, inGrip: false)
        #expect(free == .resize(.w))
        #expect(WallDrag.intent(local: NSPoint(x: 200, y: 2), size: size, docked: .bottom, inGrip: false) == .dragWindow)
        #expect(WallDrag.intent(local: NSPoint(x: 200, y: size.height - 2), size: size, docked: .top, inGrip: false) == .dragWindow)
        let header = NSPoint(x: 219, y: size.height - 22)
        for edge in [nil, DockEdge.left, DockEdge.right, DockEdge.top, DockEdge.bottom] as [DockEdge?] {
            #expect(WallDrag.intent(local: header, size: size, docked: edge, inGrip: true) == .dragWindow)
        }
        let corner = NSPoint(x: size.width - 4, y: size.height - 4)
        #expect(WallDrag.intent(local: corner, size: size, docked: .right, inGrip: false) == .dragWindow)
    }

    @Test func headerCenterAndRightStayOnTheHUD() {
        let size = NSSize(width: 438, height: 640)
        let points = [
            NSPoint(x: 40, y: size.height - 22),
            NSPoint(x: 219, y: size.height - 8),
            NSPoint(x: 219, y: size.height - 22),
            NSPoint(x: 219, y: size.height - 44),
            NSPoint(x: 400, y: size.height - 22),
        ]
        for point in points {
            for edge in [nil, DockEdge.left, DockEdge.right, DockEdge.top, DockEdge.bottom] as [DockEdge?] {
                #expect(WallDrag.intent(local: point, size: size, docked: edge, inGrip: true) == .dragWindow)
            }
        }
        #expect(HeaderShield.paintedAlpha >= HeaderShield.minimumAlpha)
        #expect(HeaderShield.bandAlpha >= HeaderShield.minimumAlpha)
        #expect(!HeaderOcclusion.claimsClick(alpha: 0, ignoresMouseEvents: false))
        #expect(HeaderOcclusion.claimsClick(alpha: HeaderShield.paintedAlpha, ignoresMouseEvents: false))
        #expect(!HeaderOcclusion.claimsClick(alpha: 1, ignoresMouseEvents: true))
    }

    @Test func savingASunoPlanShowsThePlanAndDateOnTheRow() throws {
        let spec = try #require(ProviderCatalog.spec("suno"))
        let stale = ExtraSources.subscriptionSnapshot(spec, plan: "", renewal: "")
        let shown = SubscriptionRows.apply([stale]) { id in
            #expect(id == "suno")
            return ("Premier", "2026-12-15")
        }
        let row = try #require(shown.first)
        #expect(row.plan == "Premier")
        let text = row.windows.map { $0.notice ?? $0.detail ?? "" }.joined(separator: " ")
        #expect(text.contains("2026-12-15"))
        #expect(!text.contains("renewal date not set"))
        let perplexity = try #require(ProviderCatalog.spec("perplexity"))
        let also = SubscriptionRows.apply([ExtraSources.subscriptionSnapshot(perplexity, plan: "", renewal: "")]) { _ in
            ("Pro", "2027-01-02")
        }
        #expect(also[0].plan == "Pro")
        #expect(also[0].windows.contains { ($0.notice ?? "").contains("2027-01-02") })
        let replit = try #require(ProviderCatalog.spec("replit"))
        let saved = ExtraSources.subscriptionSnapshot(replit, plan: "Core", renewal: "2026-12-20")
        #expect(saved.plan == "Core")
        #expect(saved.windows.contains { $0.notice == "l10n:sub.replitAllowanceCore" })
        #expect(saved.windows.contains { $0.notice == "l10n:sub.liveUnavailable" })
        #expect(saved.windows.allSatisfy { !$0.gauged })
        let applied = SubscriptionRows.apply([saved]) { id in
            #expect(id == "replit")
            return ("Pro", "2027-02-01")
        }
        #expect(applied[0].plan == "Pro")
        #expect(applied[0].windows.contains { $0.notice == "l10n:sub.replitAllowancePro" })
    }
}

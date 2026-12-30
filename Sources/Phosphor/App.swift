import AppKit
import SwiftUI
import Combine
import ServiceManagement
import Carbon
import PhosphorCore

/// Menu shortcuts. None of them is Control-Space, and none uses the system Hide (⌘H) or Copy (⌘C) keys.
/// Matches use the ANSI key code. Korean 2-Set types a different character on the same key, so a
/// character comparison misses Command-W, Command-Shift-M, Command-Shift-J, and Command-Q.
enum KeyChord {
    static let q: UInt16 = 12
    static let w: UInt16 = 13
    static let j: UInt16 = 38
    static let comma: UInt16 = 43
    static let m: UInt16 = 46
    static let escape: UInt16 = 53

    /// Caps Lock is the Korean 한/영 key, and function rides along on some keys.
    /// Neither is part of a shortcut. Only the four modifier keys count.
    static let modifiers: NSEvent.ModifierFlags = [.command, .shift, .option, .control]

    static func normalized(_ flags: NSEvent.ModifierFlags) -> NSEvent.ModifierFlags {
        flags.intersection(modifiers)
    }

    static func isSimpleView(_ flags: NSEvent.ModifierFlags, _ keyCode: UInt16) -> Bool {
        normalized(flags) == [.command, .shift] && keyCode == j
    }

    static func isMenu(_ flags: NSEvent.ModifierFlags, _ keyCode: UInt16) -> Bool {
        normalized(flags) == [.command, .shift] && keyCode == m
    }

    static func isSettings(_ flags: NSEvent.ModifierFlags, _ keyCode: UInt16) -> Bool {
        normalized(flags) == .command && keyCode == comma
    }

    static func isClose(_ flags: NSEvent.ModifierFlags, _ keyCode: UInt16) -> Bool {
        normalized(flags) == .command && keyCode == w
    }

    static func isQuit(_ flags: NSEvent.ModifierFlags, _ keyCode: UInt16) -> Bool {
        normalized(flags) == .command && keyCode == q
    }

    static func isEscape(_ flags: NSEvent.ModifierFlags, _ keyCode: UInt16) -> Bool {
        // A synthesized Escape often carries the Function flag. It is still Escape.
        let mods = normalized(flags).subtracting(.function)
        return mods.isEmpty && keyCode == escape
    }
}

@main
struct PhosphorMain {
    // NSApplication.delegate is weak — keep a strong reference for the app's lifetime.
    @MainActor static var delegate: AppDelegate?

    @MainActor
    static func main() {
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--export-themes") {
            let dir = args.count > i + 1 ? URL(fileURLWithPath: args[i + 1]) : ThemeRegistry.userDir
            do {
                try ThemeRegistry.export(to: dir)
                print("✓ wrote built-in themes to \(dir.path)")
                exit(0)
            } catch {
                FileHandle.standardError.write(Data("export failed: \(error)\n".utf8))
                exit(1)
            }
        }
        if let i = args.firstIndex(of: "--check"), i + 1 < args.count {
            // Used by Connect after a sign-in: is this provider really readable now?
            let id = args[i + 1]
            Task {
                guard let src = nativeSource(id), let snap = await src.fetch().first else {
                    print("✗ unknown provider \(id)"); exit(2)
                }
                switch snap.state {
                case .ok(let windows, let plan):
                    let list = windows.prefix(3).map { "\($0.label) \($0.amountText ?? "\(Int($0.usedPercent.rounded()))%")" }
                        .joined(separator: " · ")
                    print("✓ \(snap.info.name) connected\(plan.map { " (\($0))" } ?? "") — \(list)")
                    exit(0)
                case .idle(let m, let plan):
                    print("✓ \(snap.info.name) connected\(plan.map { " (\($0))" } ?? "") — \(m)")
                    exit(0)
                case .error(let m), .unavailable(let m):
                    print("✗ \(snap.info.name): \(m)"); exit(1)
                case .loading:
                    print("✗ \(snap.info.name): no answer"); exit(1)
                }
            }
            RunLoop.main.run()
        }
        if let i = args.firstIndex(of: "--account"), i + 1 < args.count {
            // Prints what Phosphor reads about a subscription (plan, price, next bill, credits).
            let id = args[i + 1]
            Task {
                guard let a = await Accounts.fetch(id, claude: ClaudeSource()) else { print("✗ unknown provider \(id)"); exit(2) }
                print("plan: \(a.plan ?? "– (\(a.planNote ?? "not reported"))")")
                print("monthly: \(a.monthlyPrice.map { Fmt.amount($0, a.currency) } ?? "– (\(a.priceNote ?? "not reported"))")")
                print("next bill: \(a.nextBill.map { Fmt.shortDate($0) } ?? "– (\(a.billNote ?? "not reported"))")")
                for c in a.credits { print("credit: \(c.title) \(c.amount)\(c.expires.map { " · expires \(Fmt.shortDate($0))" } ?? "")") }
                if let n = a.creditsNote { print("credits note: \(n)") }
                print("source: \(a.source)")
                exit(0)
            }
            RunLoop.main.run()
        }
        if args.contains("--detect") {   // which catalog providers this Mac has
            let found = Detector().detected()
            for s in ProviderCatalog.all {
                print("\(found[s.id] != nil ? "●" : "○") \(s.id.padding(toLength: 14, withPad: " ", startingAt: 0)) \(found[s.id] ?? "—")")
            }
            print("\(found.count) of \(ProviderCatalog.all.count) catalog providers found")
            exit(0)
        }
        if args.contains("--scan-logs") {   // incremental scan; prints per-tool totals (numbers only)
            var ledger = UsageLedger()
            if let d = try? Data(contentsOf: UsageLogs.ledgerFile), let l = try? JSONDecoder().decode(UsageLedger.self, from: d) { ledger = l }
            let t0 = Date()
            LogScanner().scan(&ledger)
            if let data = try? JSONEncoder().encode(ledger) {
                try? FileManager.default.createDirectory(at: Paths.support, withIntermediateDirectories: true)
                try? data.write(to: UsageLogs.ledgerFile, options: .atomic)
            }
            let prices = (try? Data(contentsOf: UsageLogs.pricesFile)).flatMap { try? PriceTable(litellmJSON: $0) } ?? PriceTable()
            print(String(format: "scanned in %.1fs · %d files tracked · %d priced models", Date().timeIntervalSince(t0), ledger.files.count, prices.prices.count))
            for src in UsageLogs.sources {
                let d = ledger.summary(lastDays: 1, source: src, prices: prices), w = ledger.summary(lastDays: 7, source: src, prices: prices)
                let m = ledger.summary(lastDays: 30, source: src, prices: prices)
                guard m.tokens > 0 else { continue }
                print(String(format: "%-7@ today %8@ $%9.2f · 7d %8@ $%9.2f · 30d %8@ $%10.2f · unpriced 30d %@", src as NSString,
                             Fmt.compact(Double(d.tokens)) as NSString, d.cost, Fmt.compact(Double(w.tokens)) as NSString, w.cost,
                             Fmt.compact(Double(m.tokens)) as NSString, m.cost, Fmt.compact(Double(m.unpricedTokens)) as NSString))
            }
            exit(0)
        }
        if args.contains("--fetch-logos") {   // non-interactive: download official logos and exit
            Task {
                let got = await Logos.download()
                print(got.isEmpty ? "nothing new (already present or unreachable)" : "✓ " + got.joined(separator: ", "))
                exit(0)
            }
            RunLoop.main.run()
        }
        UserDefaults.standard.set(HUDTips.tooltipMilliseconds, forKey: "NSInitialToolTipDelay")
        if let i = CommandLine.arguments.firstIndex(of: "--launch-prompt"), i + 1 < CommandLine.arguments.count {
            let path = CommandLine.arguments[i + 1]
            try? "STARTED".write(toFile: path, atomically: true, encoding: .utf8)
        }
        let app = NSApplication.shared
        let delegate = AppDelegate()
        PhosphorMain.delegate = delegate
        app.delegate = delegate
        app.setActivationPolicy(.accessory)   // no Dock icon
        app.run()
    }
}

/// Session-only edge dock. The panel tucks into a screen edge and opens when the pointer stays on that edge.
@MainActor
final class DockModel: ObservableObject {
    static let shared = DockModel()
    @Published var edge: DockEdge?
    @Published var open = false
    /// A click keeps the expanded panel open. A drag clears it.
    @Published var pinned = false
    /// Set only when the user hides or collapses into an edge. A drag drop never sets this.
    var explicitHide = false
    var tucked: Bool { edge != nil && !open }
}

/// The HUD view draws only while the user has it open. Hiding it stops the redraws.
@MainActor
final class HUDPresence: ObservableObject {
    static let shared = HUDPresence()
    @Published var shown = true
    /// The natural panel is taller than the screen. The window stays on screen and the body scrolls.
    @Published var scrollOverflow = false
}

private final class MenuTrackProbe {
    var axMenus = 0
    var axItems = 0
    var axTitles: [String] = []
    var sawMenuTitle = false
    var activeAtOpen = false
    var sawActive = false
    var opens = 0
    var crossed = false
    var titles: [String] = []
    var windows = ""
    var step = 0
    var ran = false
    var other: NSPoint?
    var target: NSPoint?
    var side: [NSPoint] = []
    var before = 0
}

/// Borderless, non-activating, always-on-top panel that follows you across Spaces.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate {
    private let demo = CommandLine.arguments.contains("--demo")
        || ProcessInfo.processInfo.environment["PHOSPHOR_DEMO"] != nil
    private lazy var store = UsageStore(demo: demo)
    private let prefs = Prefs.shared
    private var panel: HUDPanel!
    private var statusItem: NSStatusItem!
    private var bag = Set<AnyCancellable>()
    /// `--stage`: screenshot mode — fixed position on a wallpaper window, saved position untouched.
    private let staged = CommandLine.arguments.contains("--stage")
    private var stage: NSWindow?
    private var optionPoll: Timer?
    private var hoverPoll: Timer?
    private var dockPoll: Timer?
    private var dockHome: SnapRect?
    /// The rectangle the strip is flush with: the display, or the usable screen at the menu bar or Dock.
    private var dockBounds: SnapRect?
    /// When the pointer first touched the screen edge. Opening waits for `EdgeDock.wallDwell`.
    private var wallSince: Date?
    private var hoverInside = false
    private var menuTracking = false
    /// A menu item action already ran for this click. The menu must not open again.
    private var menuChoseItem = false
    /// A header double-click folded the panel while the pointer was still on it.
    /// Hover must not open it again until the pointer leaves.
    private var headerFoldPinned = false
    private var armedTask: Task<Void, Never>?
    /// Expanded frame, remembered before a fold so the top-left corner can grow back.
    private var expandedSize: NSSize?
    /// Animate the next content-driven resize. Set when the fold state changes.
    private var animateNextResize = false
    func applicationDidBecomeActive(_ notification: Notification) {
        // Accessibility clients activate the app while reading windows. That is not a Show.
    }

    func applicationDidResignActive(_ notification: Notification) {
        // The pointer can already be over the HUD. mouseEntered will not fire, and the
        // next right-click still has to open the menu from rightMouseDown.
        guard let panel, panel.isVisible, !HUDPanel.userHidden else { return }
        if panel.frame.contains(NSEvent.mouseLocation) {
            panel.acceptsMouseMovedEvents = true
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        revealPanel()
        return false
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let url = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
           let icon = NSImage(contentsOf: url) {
            NSApp.applicationIconImage = icon
        } else {
            NSApp.applicationIconImage = ServiceIcon.mark("phosphor")
        }
        panel = HUDPanel()
        panel.onUserResize = { [weak self] size in
            guard let self else { return }
            if !self.prefs.collapse.expanded {
                let width = max(size.width, HUDPanel.minWidth)
                if var saved = self.expandedSize {
                    saved.width = width
                    self.expandedSize = saved
                    UserDefaults.standard.set(Double(saved.width), forKey: "hudExpandedWidth")
                }
                if self.prefs.hudUserSized { self.prefs.hudWidth = width }
                self.clearDockIfAway(reason: "user-resize")
                return
            }
            self.prefs.hudUserSized = true
            self.prefs.hudWidth = size.width
            self.prefs.hudHeight = size.height
            self.rememberExpanded(size)
            self.clearDockIfAway(reason: "user-resize")
        }
        panel.onDragStart = { [weak self] in self?.clearPendingCollapse() }
        panel.onDragEnd = { [weak self] in self?.refreshDock() }
        panel.onStripClick = { [weak self] in self?.pinDock() }
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            let flags = event.modifierFlags
            let code = event.keyCode
            // Return confirms a save or open panel. Escape cancels it. The panel is not a sheet on the HUD.
            let save = (NSApp.modalWindow as? NSSavePanel)
                ?? (event.window as? NSSavePanel)
                ?? (NSApp.keyWindow as? NSSavePanel)
            if let save {
                // NSSavePanel's ok: raises "not implemented" on current macOS. End the
                // modal session ourselves. The URL is already the name field plus the folder.
                if KeyChord.isEscape(flags, code) {
                    if NSApp.modalWindow != nil { NSApp.stopModal(withCode: .cancel) }
                    return nil
                }
                if code == 36, flags.intersection([.command, .control, .option]).isEmpty {
                    if NSApp.modalWindow != nil { NSApp.stopModal(withCode: .OK) }
                    return nil
                }
                _ = save
                return event
            }
            // Before any other Escape handling. The note's window id starts with Phosphor, and
            // performClose does not remove a borderless panel.
            let plainReturn = code == 36 && flags.intersection([.command, .control, .option]).isEmpty
            if NSApp.modalWindow == nil, HideHint.isShowing, plainReturn || KeyChord.isEscape(flags, code) {
                HideHint.dismiss()
                return nil
            }
            if KeyChord.isEscape(flags, code), let key = NSApp.keyWindow, key !== self.panel, NSApp.modalWindow == nil {
                if key.styleMask.contains(.closable) {
                    key.performClose(nil)
                    return nil
                }
            }
            if let alert = Connect.front { Connect.repairLiveButtons(alert) }
            if code == 36, flags.intersection([.command, .control, .option]).isEmpty, let modal = NSApp.modalWindow {
                if Connect.clickDefault(in: modal) { return nil }
                // A disabled Save button must not beep. Swallow Return and keep the saved value.
                if Connect.suppressesReturn(in: modal) { return nil }
                Connect.passedThroughReturns += 1
            }
            if KeyChord.isEscape(flags, code) || KeyChord.isClose(flags, code) {
                if let modal = NSApp.modalWindow {
                    if KeyChord.isEscape(flags, code), Connect.clickEscape(in: modal) { return nil }
                    if KeyChord.isClose(flags, code), Connect.clickEscape(in: modal) { return nil }
                    // A field editor can miss Cancel. Escape still closes our alert.
                    if Connect.front != nil {
                        NSApp.stopModal(withCode: .cancel)
                        return nil
                    }
                    return event
                }
                if KeyChord.isClose(flags, code) {
                    if HideHint.isShowing {
                        HideHint.dismiss()
                        return nil
                    }
                    if let key = NSApp.keyWindow, key !== self.panel, key.isVisible, key.styleMask.contains(.closable) {
                        key.performClose(nil)
                    } else {
                        self.hidePanel()
                    }
                    return nil
                }
            }
            guard NSApp.modalWindow == nil else { return event }
            if KeyChord.isMenu(flags, code) {
                self.revealPanel()
                return nil
            }
            if KeyChord.isSettings(flags, code) {
                self.openSettingsWindow()
                return nil
            }
            if KeyChord.isSimpleView(flags, code) {
                self.toggleSimpleView()
                return nil
            }
            if KeyChord.isQuit(flags, code) {
                NSApp.terminate(nil)
                return nil
            }
            return event
        }
        // Command-Shift-M is RegisterEventHotKey. A global NSEvent monitor needs Input
        // Monitoring, which an ad-hoc signed app does not have, so it is not installed.
        ShowHotKey.shared.onPress = { [weak self] in
            MainActor.assumeIsolated { self?.revealFromHotKey() }
        }
        ShowHotKey.shared.install()
        NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { event in
            guard HideHint.isShowing, let frame = HideHint.screenFrame else { return event }
            let screen: NSPoint
            if let window = event.window {
                screen = window.convertToScreen(NSRect(origin: event.locationInWindow, size: .zero)).origin
            } else {
                screen = NSEvent.mouseLocation
            }
            guard frame.insetBy(dx: -4, dy: -4).contains(screen) else { return event }
            HideHint.dismiss()
            return nil
        }
        HUDPanel.onRightClick = { [weak self] event in
            MainActor.assumeIsolated { self?.openHUDContextMenu(event) ?? false }
        }
        NSEvent.addLocalMonitorForEvents(matching: .rightMouseDown) { event in
            if HUDPanel.onRightClick?(event) == true { return nil }
            return event
        }
        NotificationCenter.default.addObserver(forName: NSMenu.didSendActionNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.menuChoseItem = true }
        }
        NSEvent.addLocalMonitorForEvents(matching: .leftMouseUp) { event in
            guard let front = Connect.front, let window = event.window, window === front.window else { return event }
            let hit = window.contentView?.hitTest(event.locationInWindow)
            let button = (hit as? NSButton) ?? (hit?.superview as? NSButton)
            guard let button, Connect.press(button) else { return event }
            return nil
        }
        panel.onGripEnd = { [weak self] key in
            guard let self, let scope = ReorderModel.shared.scopes[key] else { return }
            ReorderModel.shared.finish(key, scope: scope, store: self.store)
        }
        panel.delegate = self
        CollapseInput.send = { [weak self] event in
            self?.sendCollapse(event)
        }
        expandedSize = savedExpandedSize()
        if self.prefs.hudUserSized, self.prefs.hudWidth >= HUDPanel.minWidth, self.prefs.hudHeight >= HUDPanel.minHeight {
            var f = panel.frame
            f.size = NSSize(width: self.prefs.hudWidth, height: self.prefs.hudHeight)
            panel.place(f, reason: "saved-size", display: false)
        }
        let host = QuietHost(rootView: RootView(store: store) { [weak self] size in
            self?.resize(to: size)
        })
        host.sizingOptions = []   // we size the panel ourselves (see resize)
        host.menu = makeMenu()
        let chrome = HUDChrome(host: host)
        chrome.menu = host.menu
        panel.contentView = chrome
        panel.installEdgeTracking()
        panel.onPointerEntered = { [weak self] in self?.hoverOpenTucked() }
        NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved]) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.pollHover()
                guard DockModel.shared.tucked else { return }
                self?.pollDock()
            }
        }
        NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .mouseExited]) { [weak self] event in
            MainActor.assumeIsolated { self?.pollHover() }
            return event
        }

        if staged {
            setUpStage()
        } else {
            if !panel.setFrameUsingName("PhosphorHUD") {
                placeTopRight()
            }
            panel.setFrameAutosaveName("PhosphorHUD")
            syncContentWidth()
            panel.place(panel.frame, reason: "launch")
            clampRestoredFrame()
        }
        applyPrefs()
        panel.orderFrontRegardless()

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.imagePosition = .imageOnly
        statusItem.button?.image = CRTIcon.image(fill: 0, band: .neutral)
        if let button = statusItem.button {
            button.setAccessibilityElement(true)
            button.setAccessibilityRole(.menuButton)
            button.setAccessibilityLabel("Phosphor")
            button.setAccessibilityIdentifier("PhosphorStatus")
            button.setAccessibilityHelp("Opens the Phosphor menu")
        }
        let barMenu = makeMenu()
        barMenu.setAccessibilityLabel("Phosphor")
        barMenu.setAccessibilityIdentifier("PhosphorMenu")
        statusItem.menu = barMenu

        store.$snapshots.receive(on: RunLoop.main).sink { [weak self] snaps in
            HUDTips.dismiss()
            self?.updateStatusIcon(snaps)
            guard let self, self.prefs.phoneSync else { return }
            PhoneSyncService.shared.replaceSnapshot(phoneSnapshot(snaps, host: PhoneSyncService.shared.hostName))
            PhoneSyncPanel.shared.noteSnapshots()
        }.store(in: &bag)
        prefs.objectWillChange.receive(on: RunLoop.main).sink { [weak self] _ in
            DispatchQueue.main.async { self?.applyPrefs() }
        }.store(in: &bag)

        UserDefaults.standard.set(HUDTips.tooltipMilliseconds, forKey: "NSInitialToolTipDelay")
        HUDTips.install()
        if CommandLine.arguments.contains("--launch-prompt") {
            // A background LSUIElement app can nap a 1.5s timer for longer than the check waits.
            // Run the prompt on this turn, then wait until activation has settled before it is shown.
            auditLaunchPrompt()
            return
        }
        if DialogAudit.enabled {
            let code = DialogAudit.run(self)
            exit(code)
        }
        store.start()
        AppUpdateCenter.shared.check()
        if prefs.phoneSync { _ = PhoneSyncService.shared.start() }
        startThemeCycle()
        if !demo && !staged && !UserDefaults.standard.bool(forKey: "logoPromptAnswered") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in self?.askAboutLogos() }
        } else if !demo && !staged && Logos.hasDownloaded {
            downloadLogos()   // already agreed: fetch logos for new providers and updated sources
        }
    }

    // MARK: Official logos (asked once; never bundled)

    private func askAboutLogos() {
        waitUntilFront()
        let a = NSAlert()
        a.messageText = T.t("menu.logoTitle")
        a.informativeText = T.t("menu.logoBody")
        a.addButton(withTitle: T.t("menu.downloadLogos"))
        a.addButton(withTitle: T.t("menu.logoKeep"))
        Connect.armConfirmDefault(a)
        NSApp.activate(ignoringOtherApps: true)
        let yes = Connect.run(a) == .alertFirstButtonReturn
        UserDefaults.standard.set(true, forKey: "logoPromptAnswered")
        if yes { downloadLogos() }
    }

    /// setActivationPolicy does not take effect in the same turn as launch. Wait until Phosphor is front.
    private func waitUntilFront() {
        let deadline = Date().addingTimeInterval(1.2)
        while Date() < deadline {
            Connect.activateFront()
            if NSApp.isActive { return }
            RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.05))
        }
    }

    @objc private func downloadLogos() {
        Task { @MainActor in
            _ = await Logos.download()
            IconCache.reset()
            prefs.objectWillChange.send()   // redraw with the new icons
        }
    }

    @objc private func removeLogos() {
        Logos.removeDownloaded()
        IconCache.reset()
        prefs.objectWillChange.send()
    }

    // MARK: Screenshot helpers (demo only)

    private func setUpStage() {
        guard let screen = NSScreen.main?.visibleFrame else { return }
        let size = NSSize(width: 960, height: 1240)
        let origin = NSPoint(x: screen.midX - size.width / 2, y: screen.midY - size.height / 2)
        let w = NSWindow(contentRect: NSRect(origin: origin, size: size), styleMask: .borderless,
                         backing: .buffered, defer: false)
        w.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue - 1)
        w.contentView = NSHostingView(rootView: StageWallpaper())
        w.ignoresMouseEvents = true
        w.orderFrontRegardless()
        stage = w
        panel.setFrameTopLeftPoint(NSPoint(x: origin.x + 60, y: origin.y + size.height - 60))
    }

    /// `PHOSPHOR_CYCLE=<seconds>` with --demo: rotate through every theme (for the README GIF).
    private func startThemeCycle() {
        guard demo, let s = ProcessInfo.processInfo.environment["PHOSPHOR_CYCLE"].flatMap(Double.init), s > 0 else { return }
        Timer.scheduledTimer(withTimeInterval: s, repeats: true) { _ in
            Task { @MainActor in
                let ids = ThemeRegistry.shared.themes.map(\.id)
                let i = ids.firstIndex(of: Prefs.shared.theme) ?? -1
                Prefs.shared.theme = ids[(i + 1) % ids.count]
            }
        }
    }

    // MARK: Window

    /// A saved frame that fills the screen is shortened so a later click is not treated as an edge dock.
    private func clampRestoredFrame() {
        guard let vis = panel.screen?.visibleFrame ?? NSScreen.main?.visibleFrame else { return }
        let screen = SnapRect(x: vis.minX, y: vis.minY, width: vis.width, height: vis.height)
        let frame = SnapRect(x: panel.frame.minX, y: panel.frame.minY, width: panel.frame.width, height: panel.frame.height)
        let fitted = EdgeDock.restoredFrame(frame, on: screen)
        guard fitted != frame else { return }
        panel.place(NSRect(x: fitted.x, y: fitted.y, width: fitted.width, height: fitted.height),
                    reason: "launch-fit", display: false)
        if prefs.hudUserSized {
            prefs.hudWidth = fitted.width
            prefs.hudHeight = fitted.height
        }
    }

    private func placeTopRight() {
        guard let screen = NSScreen.main?.visibleFrame else { return }
        panel.setFrameOrigin(NSPoint(x: screen.maxX - 320, y: screen.maxY - 240))
    }

    /// Keep the top edge fixed while the content grows, shrinks, or folds.
    /// A window already on the right screen edge keeps that edge when the width changes.
    /// A user-sized panel still folds: the expanded frame is restored from the top edge.
    private func resize(to requested: CGSize) {
        let size = fittedToScreen(requested)
        guard size.width > 0, size.height > 0 else { return }
        if DockModel.shared.tucked { return }
        let animate = animateNextResize
        animateNextResize = false
        if prefs.collapse.expanded {
            if prefs.hudUserSized {
                slideOpenDock(panel.frame)
                return
            }
            var f = panel.frame
            let was = f
            guard abs(f.width - size.width) > 0.5 || abs(f.height - size.height) > 0.5 else {
                slideOpenDock(f)
                return
            }
            let top = f.maxY
            f.size = size
            f.origin.y = top - size.height
            f = keepAnchoredEdge(f, was: was)
            panel.minSize = NSSize(width: HUDPanel.minWidth, height: HUDPanel.minHeight)
            panel.maxSize = NSSize(width: 10000, height: 10000)
            f = placedOpenDock(f)
            panel.place(f, reason: "resize")
            panel.invalidateShadow()
            rememberExpanded(f.size)
            if DockModel.shared.edge != nil { settleOpenDock() }
            return
        }
        var f = panel.frame
        let was = f
        let width = max(size.width, HUDPanel.minWidth)
        let height = max(size.height, 32)
        guard abs(f.width - width) > 0.5 || abs(f.height - height) > 0.5 else {
            slideOpenDock(f)
            return
        }
        let top = f.maxY
        panel.minSize = NSSize(width: HUDPanel.minWidth, height: height)
        panel.maxSize = NSSize(width: 4000, height: height)
        f.size = NSSize(width: width, height: height)
        f.origin.y = top - height
        f = keepAnchoredEdge(f, was: was)
        f = placedOpenDock(f)
        panel.place(f, reason: "resize")
        panel.invalidateShadow()
        if DockModel.shared.edge != nil { settleOpenDock() }
    }

    /// A panel taller than the screen stays on screen and scrolls. A shorter one uses its own height.
    private func fittedToScreen(_ size: CGSize) -> CGSize {
        guard size.width > 0, size.height > 0 else { return size }
        guard let screen = panel.screen ?? NSScreen.main else { return size }
        let limit = max(HUDPanel.minHeight, screen.visibleFrame.height - 12)
        if size.height > limit {
            HUDPresence.shared.scrollOverflow = true
            return CGSize(width: size.width, height: limit)
        }
        if !prefs.hudUserSized { HUDPresence.shared.scrollOverflow = false }
        return size
    }

    /// A window flush with the right display edge, or the visible edge beside the Dock, stays there.
    /// A window in the middle of the screen keeps its left edge.
    private func keepAnchoredEdge(_ frame: NSRect, was: NSRect) -> NSRect {
        guard abs(frame.width - was.width) > 0.5 else { return frame }
        guard let screen = panel.screen ?? NSScreen.main else { return frame }
        let edges = [screen.frame.maxX, screen.visibleFrame.maxX]
        guard edges.contains(where: { abs(was.maxX - $0) <= 18 }) else { return frame }
        var next = frame
        next.origin.x = was.maxX - next.width
        return next
    }

    /// A content resize must not leave an open dock as a sliver past the screen edge.
    private func slideOpenDock(_ frame: NSRect) {
        let pinned = placedOpenDock(frame)
        if pinned != frame {
            panel.place(pinned, reason: "resize")
            panel.invalidateShadow()
        }
        if DockModel.shared.edge != nil, !DockModel.shared.tucked { settleOpenDock() }
    }

    /// While the edge dock is open, keep the whole panel inside the screen it is on.
    private func placedOpenDock(_ frame: NSRect) -> NSRect {
        guard let edge = DockModel.shared.edge, !DockModel.shared.tucked else { return frame }
        let screen = dockScreen(for: panel)
        var home = fullDockHome(SnapRect(x: frame.minX, y: frame.minY, width: frame.width, height: frame.height))
        if home.width < Double(HUDPanel.minWidth) { home.width = Double(HUDPanel.minWidth) }
        panel.dockEdge = edge
        panel.dockSize = NSSize(width: home.width, height: home.height)
        let placed = EdgeDock.fitted(home, edge: edge, screen: screen)
        dockHome = placed
        return NSRect(x: placed.x, y: placed.y, width: placed.width, height: placed.height)
    }

    /// A remembered strip is not the panel. Prefer the last full width.
    private func fullDockHome(_ home: SnapRect) -> SnapRect {
        var home = home
        let widths: [Double] = [dockHome?.width ?? 0, Double(prefs.hudWidth), Double(expandedSize?.width ?? 0)]
        if let best = widths.filter({ $0 >= Double(HUDPanel.minWidth) }).max(), best > home.width {
            home.width = best
        }
        if home.height <= EdgeDock.thickness + 2 {
            let heights: [Double] = [dockHome?.height ?? 0, Double(prefs.hudHeight), Double(expandedSize?.height ?? 0)]
            if let best = heights.filter({ $0 >= Double(HUDPanel.minHeight) }).max() {
                home.height = best
            }
        }
        return home
    }

    /// Drop any armed collapse or hover-peek. A later drop must not inherit it and tuck.
    private func clearPendingCollapse() {
        armedTask?.cancel()
        armedTask = nil
        var state = prefs.collapse
        guard state.armed || state.hoverPeek else { return }
        state.armed = false
        state.hoverPeek = false
        prefs.collapse = state
    }

    private func sendCollapse(_ event: CollapseEvent) {
        let frameBefore = panel.frame
        let before = prefs.collapse
        let after = Collapse.reduce(before, event)
        // Only an explicit collapse may tuck. A pointer exit or a stale armed timer must not.
        let explicit = switch event {
        case .doubleClick, .delayElapsed: !HUDPanel.menuIsOpen
        case .choose, .togglePin, .pointerEntered, .pointerExited, .clickStrip: false
        }
        if explicit, (before.mode == .auto || before.mode == .doubleClick), before.expanded, !after.expanded, let edge = autoDockEdge() {
            rememberExpandedFrame()
            var stay = before
            stay.armed = false
            stay.held = false
            stay.hoverPeek = false
            stay.expanded = true
            prefs.collapse = stay
            armedTask?.cancel()
            armedTask = nil
            tuckIntoEdge(edge)
            return
        }
        if case .doubleClick = event, before.expanded == after.expanded {
            clearPendingCollapse()
        }
        if case .doubleClick = event {
            headerFoldPinned = before.expanded && !after.expanded
        }
        // Remember the open frame before SwiftUI folds the content and the window follows.
        if before.expanded && !after.expanded { rememberExpandedFrame() }
        if before.expanded != after.expanded, !(!before.expanded && after.expanded && prefs.hudUserSized) {
            animateNextResize = true
        }
        prefs.applyCollapse(event)
        if after.armed && !before.armed {
            armedTask?.cancel()
            armedTask = Task { @MainActor in
                try? await Task.sleep(nanoseconds: UInt64(Collapse.hoverLeaveDelay * 1_000_000_000))
                guard !Task.isCancelled else { return }
                self.sendCollapse(.delayElapsed)
            }
        } else if !after.armed {
            armedTask?.cancel()
            armedTask = nil
        }
        if !before.expanded && after.expanded && prefs.hudUserSized {
            restoreExpandedFrame(animate: true)
        }
        // A double-click that did not move the window must not leave a tuck or an armed timer behind.
        if case .doubleClick = event, panel.frame == frameBefore {
            clearPendingCollapse()
            if DockModel.shared.edge != nil { undock(restoreAt: panel.frame.origin) }
        }
    }

    private func rememberExpandedFrame() {
        rememberExpanded(panel.frame.size)
    }

    private func rememberExpanded(_ size: NSSize) {
        guard size.width >= HUDPanel.minWidth, size.height >= HUDPanel.minHeight else { return }
        expandedSize = size
        UserDefaults.standard.set(Double(size.width), forKey: "hudExpandedWidth")
        UserDefaults.standard.set(Double(size.height), forKey: "hudExpandedHeight")
    }

    private func savedExpandedSize() -> NSSize? {
        let d = UserDefaults.standard
        let width = d.double(forKey: "hudExpandedWidth")
        let height = d.double(forKey: "hudExpandedHeight")
        guard width >= HUDPanel.minWidth, height >= HUDPanel.minHeight else { return nil }
        return NSSize(width: width, height: height)
    }

    private func currentExpandedSize() -> NSSize? {
        if prefs.hudUserSized, prefs.hudWidth >= HUDPanel.minWidth, prefs.hudHeight >= HUDPanel.minHeight {
            return NSSize(width: prefs.hudWidth, height: prefs.hudHeight)
        }
        if let expandedSize, expandedSize.height >= HUDPanel.minHeight { return expandedSize }
        return savedExpandedSize()
    }

    private func restoreExpandedFrame(animate: Bool) {
        guard let size = currentExpandedSize() else { return }
        panel.minSize = NSSize(width: HUDPanel.minWidth, height: HUDPanel.minHeight)
        panel.maxSize = NSSize(width: 10000, height: 10000)
        var f = panel.frame
        let top = f.maxY
        f.size = size
        f.origin.y = top - size.height
        panel.place(f, reason: "expand", animate: false)
        panel.invalidateShadow()
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        HostLedgers.allowReads = false
        Shell.cancelAll()
        URLSession.shared.getAllTasks { tasks in tasks.forEach { $0.cancel() } }
        hoverPoll?.invalidate()
        dockPoll?.invalidate()
        optionPoll?.invalidate()
        armedTask?.cancel()
        panel?.contentView = nil
        panel?.suppressDockCheck = true
        panel?.quitting = true
        return .terminateNow
    }

    func applicationWillTerminate(_ notification: Notification) {
        HostLedgers.allowReads = false
        panel.suppressDockCheck = true
        panel.quitting = true
        guard !prefs.collapse.expanded else { return }
        restoreExpandedFrame(animate: false)
        panel.saveFrame(usingName: "PhosphorHUD")
    }

    /// Called on the main thread by AppKit. Isolated work runs before this notification returns.
    nonisolated func windowDidMove(_ notification: Notification) {
        MainActor.assumeIsolated { userChangedFrame("windowDidMove") }
    }

    nonisolated func windowDidResize(_ notification: Notification) {
        MainActor.assumeIsolated { userChangedFrame("windowDidResize") }
    }

    /// Accessibility and the user move the window without our place(). Drop the dock on that event.
    private func userChangedFrame(_ reason: String) {
        guard let panel, !panel.suppressDockCheck, !panel.quitting, DockModel.shared.edge != nil else { return }
        // The opened dock sits inside the visible frame. That placement is not a user move.
        if DockModel.shared.open { return }
        guard !stillTouchingEdge() else { return }
        releaseDockKeepingFrame(reason)
    }

    /// True when the window is still on the display edge or the visible edge the strip was placed on.
    private func stillTouchingEdge() -> Bool {
        if autoDockEdge() != nil { return true }
        guard let panel, let vis = panel.screen?.visibleFrame else { return false }
        let frame = SnapRect(x: panel.frame.minX, y: panel.frame.minY, width: panel.frame.width, height: panel.frame.height)
        let screen = SnapRect(x: vis.minX, y: vis.minY, width: vis.width, height: vis.height)
        return EdgeDock.edge(of: frame, on: screen, tolerance: Collapse.edgeBand) != nil
    }

    /// The window's width is the content width. A user-sized panel uses hudWidth, then the screen clamp.
    private func syncContentWidth() {
        guard let panel else { return }
        let width = prefs.hudUserSized && prefs.hudWidth >= HUDPanel.minWidth ? prefs.hudWidth : 0
        panel.contentWidth = width
        guard width >= HUDPanel.minWidth, !DockModel.shared.tucked, abs(panel.frame.width - width) > 0.5 else { return }
        var frame = panel.frame
        frame.size.width = width
        panel.place(frame, reason: "content-width")
    }

    private func applyPrefs() {
        syncContentWidth()
        panel.alphaValue = prefs.opacity
        updateMouseThrough()
        if statusItem != nil { updateStatusIcon(store.snapshots) }
        // Click-through: holding ⌥ makes the HUD grabbable again (drag / right-click).
        // NSEvent.modifierFlags needs no Accessibility permission, so poll it while the mode is on.
        optionPoll?.invalidate()
        optionPoll = nil
        if prefs.clickThrough {
            optionPoll = Timer.scheduledTimer(withTimeInterval: 0.12, repeats: true) { [weak self] _ in
                Task { @MainActor in self?.updateMouseThrough() }
            }
        }
        updateHoverPoll()
        startDockPoll()
    }

    private func startDockPoll() {
        let need = DockModel.shared.edge != nil
        if !need {
            dockPoll?.invalidate()
            dockPoll = nil
            return
        }
        guard dockPoll == nil else { return }
        dockPoll = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard DockModel.shared.edge != nil else {
                    self?.dockPoll?.invalidate()
                    self?.dockPoll = nil
                    return
                }
                self?.pollDock()
            }
        }
    }

    /// After a drag, tuck the panel into the screen edge it landed on. Dragging it off that edge undocks it.
    /// A move or resize that leaves every display edge clears the dock. The decision uses the display frame.
    private func clearDockIfAway(reason: String) {
        guard DockModel.shared.edge != nil else { return }
        guard autoDockEdge() == nil else { return }
        releaseDockKeepingFrame(reason)
    }

    /// Keep the frame the user or Accessibility just set. Do not put the 14-point strip width back.
    private func releaseDockKeepingFrame(_ reason: String) {
        guard let panel else { return }
        let width = panel.frame.width
        DockModel.shared.edge = nil
        DockModel.shared.open = false
        DockModel.shared.pinned = false
        panel.dockEdge = nil
        panel.dockSize = nil
        panel.minSize = NSSize(width: HUDPanel.minWidth, height: HUDPanel.minHeight)
        panel.maxSize = NSSize(width: 10000, height: 10000)
        if width >= HUDPanel.minWidth {
            prefs.hudUserSized = true
            prefs.hudWidth = width
            panel.contentWidth = width
        }
        if panel.frame.height < HUDPanel.minHeight, width >= HUDPanel.minWidth {
            var frame = panel.frame
            let height = max(prefs.hudHeight, HUDPanel.minHeight)
            let top = frame.maxY
            frame.size.height = height
            frame.origin.y = top - height
            panel.place(frame, reason: "undock-keep")
        }
        _ = DockLog.write(String(format: "Phosphor dock clear %@: kept frame=(%.0f,%.0f,%.0f,%.0f) hudWidth=%.0f",
                                reason, panel.frame.minX, panel.frame.minY, panel.frame.width, panel.frame.height, prefs.hudWidth),
                          directory: Paths.support)
    }

    private func refreshDock() {
        guard let panel else { return }
        clearPendingCollapse()
        // A drop never hides the panel and never arms a hide for when the pointer leaves.
        if DockModel.shared.edge != nil {
            undock(restoreAt: panel.frame.origin)
        }
        DockModel.shared.explicitHide = false
    }

    private var leftDockAt: Date?
    private var reopenAfter: Date?
    /// False after a leave, until the pointer is off the edge. Stops the corner from reopening the strip.
    private var edgeReopen = EdgeReopen.ready

    /// Cursor position in AppKit points. `NSEvent.mouseLocation` stays put across
    /// `CGWarpMouseCursorPosition`, so a jump onto an edge never looks like a hover.
    static func pointerLocation() -> NSPoint {
        guard let event = CGEvent(source: nil) else { return NSEvent.mouseLocation }
        let height = NSScreen.screens.first { $0.frame.origin == .zero }?.frame.height
            ?? NSScreen.main?.frame.height
            ?? 0
        return NSPoint(x: event.location.x, y: height - event.location.y)
    }

    private func pollDock() {
        guard let edge = DockModel.shared.edge, let home = dockHome, let panel else { return }
        if DockModel.shared.pinned { return }
        let screen = dockBounds ?? {
            let vis = panel.screen?.visibleFrame ?? panel.frame
            return SnapRect(x: vis.minX, y: vis.minY, width: vis.width, height: vis.height)
        }()
        let mouse = Self.pointerLocation()
        let also = NSEvent.mouseLocation
        let strip = SnapRect(x: panel.frame.minX, y: panel.frame.minY, width: panel.frame.width, height: panel.frame.height)
        // A warp can update one reading and leave the other at the old spot.
        // Leaving only when both are off stops a stale reading from tucking the panel.
        let onPanel = EdgeDock.contains(x: mouse.x, y: mouse.y, rect: strip)
            || EdgeDock.contains(x: also.x, y: also.y, rect: strip)
            || EdgeDock.nearStrip(x: mouse.x, y: mouse.y, strip: strip)
            || EdgeDock.nearStrip(x: also.x, y: also.y, strip: strip)
        if DockModel.shared.open {
            // Only an explicit hide tucks again when the pointer leaves. A drop does not.
            if !DockModel.shared.explicitHide { return }
            // The wall is not "still inside". A pointer that slides off the bottom-left
            // corner is on the screen edge and off the panel, and the panel has to tuck.
            let over = EdgeDock.staysOpen(onPanel: onPanel, onDetail: DetailWindows.contains(mouse, panel: panel) && !onPanel)
            if over { leftDockAt = nil; return }
            if leftDockAt == nil { leftDockAt = Date(); return }
            guard Date().timeIntervalSince(leftDockAt!) >= EdgeDock.leaveDwell else { return }
            leftDockAt = nil
            edgeReopen = edgeReopen.leaving()
            reopenAfter = Date().addingTimeInterval(EdgeDock.reopenHold)
            wallSince = nil
            DockModel.shared.open = false
            applyDock(open: false, animate: false)
            return
        }
        if let reopenAfter, Date() < reopenAfter { return }
        // The brief hold is over. A pointer on the strip now is a hover, not the exit.
        edgeReopen = .ready
        self.reopenAfter = nil
        let hostScreen = panel.screen
            ?? NSScreen.screens.first { $0.frame.intersects(panel.frame) }
            ?? NSScreen.main
        let display = hostScreen?.frame
        let displayRect = display.map { SnapRect(x: $0.minX, y: $0.minY, width: $0.width, height: $0.height) }
        let visible = hostScreen?.visibleFrame
        let visibleRect = visible.map { SnapRect(x: $0.minX, y: $0.minY, width: $0.width, height: $0.height) }
        func hovering(_ point: NSPoint) -> Bool {
            EdgeDock.nearStrip(x: point.x, y: point.y, strip: strip)
                || EdgeDock.inCorner(x: point.x, y: point.y, edge: edge, screen: screen, strip: strip)
                || (displayRect.map { EdgeDock.onScreenEdge(x: point.x, y: point.y, edge: edge, screen: $0, strip: strip) } ?? false)
                || (visibleRect.map { EdgeDock.onVisibleEdge(x: point.x, y: point.y, edge: edge, visible: $0, strip: strip) } ?? false)
                || EdgeDock.onWall(x: point.x, y: point.y, edge: edge, screen: screen, span: home)
        }
        // A warp updates one of these and not the other. Either position is the pointer.
        let onStrip = hovering(mouse) || hovering(also)
        if onStrip {
            wallSince = nil
            openTuckedStrip()
            return
        }
        guard EdgeDock.onWall(x: mouse.x, y: mouse.y, edge: edge, screen: screen, span: home) else {
            wallSince = nil
            return
        }
        if wallSince == nil { wallSince = Date() }
        guard EdgeDock.dwellReady(since: wallSince, now: Date()) else { return }
        openTuckedStrip()
    }

    /// The pointer crossed into the tucked strip. A poll can miss that first move.
    private func hoverOpenTucked() {
        guard DockModel.shared.edge != nil, DockModel.shared.tucked, !DockModel.shared.pinned else { return }
        if let reopenAfter, Date() < reopenAfter { return }
        edgeReopen = .ready
        self.reopenAfter = nil
        wallSince = nil
        openTuckedStrip()
    }

    /// A click on the strip or the open panel keeps it open until the next drag.
    private func pinDock() {
        guard DockModel.shared.edge != nil else { return }
        DockModel.shared.pinned = true
        if DockModel.shared.tucked {
            DockModel.shared.open = true
            applyDock(open: true, animate: false)
        }
    }

    /// Places the panel on every edge and corner, tucks it, and checks the first hover.
    func edgeAudit() -> [String] {
        guard let screen = panel.screen ?? NSScreen.main else { return ["edge: no screen"] }
        let vis = screen.visibleFrame
        let spots: [(String, DockEdge, NSPoint)] = [
            ("left", .left, NSPoint(x: vis.minX, y: vis.midY - 180)),
            ("right", .right, NSPoint(x: vis.maxX - 320, y: vis.midY - 180)),
            ("bottom", .bottom, NSPoint(x: vis.midX - 160, y: vis.minY)),
            ("top", .top, NSPoint(x: vis.midX - 160, y: vis.maxY - 360)),
            ("bottom-left", .left, NSPoint(x: vis.minX, y: vis.minY)),
            ("top-left", .left, NSPoint(x: vis.minX, y: vis.maxY - 360)),
            ("bottom-right", .right, NSPoint(x: vis.maxX - 320, y: vis.minY)),
            ("top-right", .right, NSPoint(x: vis.maxX - 320, y: vis.maxY - 360)),
        ]
        var failures: [String] = []
        for (name, edge, origin) in spots {
            var hits = 0
            for _ in 0..<10 {
                DockModel.shared.pinned = false
                DockModel.shared.edge = nil
                DockModel.shared.open = false
                dockBounds = nil
                reopenAfter = nil
                edgeReopen = .ready
                wallSince = nil
                panel.place(NSRect(x: origin.x, y: origin.y, width: 320, height: 360), reason: "audit-place")
                tuckIntoEdge(edge)
                warpMouse(NSPoint(x: vis.midX, y: vis.midY))
                let hold = Date().addingTimeInterval(EdgeDock.reopenHold + 0.04)
                while Date() < hold { pollDock() }
                let strip = panel.frame
                let display = screen.frame
                let hit: NSPoint
                switch edge {
                case .left: hit = NSPoint(x: display.minX + 1, y: min(max(strip.midY, display.minY + 2), display.maxY - 2))
                case .right: hit = NSPoint(x: display.maxX - 1, y: min(max(strip.midY, display.minY + 2), display.maxY - 2))
                case .bottom: hit = NSPoint(x: min(max(strip.midX, display.minX + 2), display.maxX - 2), y: max(strip.minY + 1, display.minY + 1))
                case .top: hit = NSPoint(x: min(max(strip.midX, display.minX + 2), display.maxX - 2), y: min(strip.maxY - 1, display.maxY - 1))
                }
                reopenAfter = nil
                edgeReopen = .ready
                warpMouse(hit)
                // A warp does not send mouseEntered. Only the app's own position poll may open the strip.
                var opened = !DockModel.shared.tucked
                let deadline = Date().addingTimeInterval(1.2)
                while !opened && Date() < deadline {
                    RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.05))
                    opened = !DockModel.shared.tucked
                }
                if opened { hits += 1 }
                else if hits == 0 {
                    let p = Self.pointerLocation()
                    print("MISS \(name) cg \(Int(p.x)),\(Int(p.y)) ns \(Int(NSEvent.mouseLocation.x)),\(Int(NSEvent.mouseLocation.y)) hit \(Int(hit.x)),\(Int(hit.y)) strip \(Int(strip.minX)),\(Int(strip.minY)) \(Int(strip.width))x\(Int(strip.height))")
                }
            }
            if hits == 10 {
                print("PASS edge \(name) 10/10")
            } else {
                failures.append("edge \(name) \(hits)/10")
                print("FAIL edge \(name) \(hits)/10")
            }
        }
        warpMouse(NSPoint(x: vis.midX, y: vis.midY))
        return failures
    }

    /// The real Settings and Phone windows. Closing them must hand key back to the HUD.
    func auditCloseSettings() -> String? {
        SettingsWindow.show(store: store)
        guard let window = NSApp.windows.first(where: { $0.identifier?.rawValue == "PhosphorSettings" }) else {
            return "Settings window did not open"
        }
        if !window.isKeyWindow { return "Settings is not key when shown" }
        window.performClose(nil)
        if window.isVisible { window.close() }
        let deadline = Date().addingTimeInterval(0.6)
        while !(NSApp.keyWindow is HUDPanel) && Date() < deadline {
            Connect.releaseHUDKey()
            RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.05))
        }
        if NSApp.keyWindow is HUDPanel { return nil }
        return "HUD is not key after Settings closed (key=\(NSApp.keyWindow.map { String(describing: type(of: $0)) } ?? "nil"))"
    }

    func auditClosePhone() -> String? {
        PhoneSyncPanel.shared.show(store: store)
        guard let window = NSApp.windows.first(where: { $0.identifier?.rawValue == "PhosphorPhone" }) else {
            return "Phone window did not open"
        }
        if !window.isKeyWindow { return "Phone sync is not key when shown" }
        window.makeFirstResponder(nil)
        window.performClose(nil)
        if window.isVisible { window.close() }
        let strayDeadline = Date().addingTimeInterval(1)
        while Date() < strayDeadline {
            RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.05))
        }
        if let stray = Self.strayWindow() { return stray }
        let deadline = Date().addingTimeInterval(0.6)
        while !(NSApp.keyWindow is HUDPanel) && Date() < deadline {
            Connect.releaseHUDKey()
            RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.05))
        }
        if NSApp.keyWindow is HUDPanel { return nil }
        return "HUD is not key after Phone sync closed (key=\(NSApp.keyWindow.map { String(describing: type(of: $0)) } ?? "nil"))"
    }

    /// Cold-launch logo prompt. Another app is already front. Phosphor must become front.
    func auditLaunchPrompt() {
        let result = CommandLine.arguments.drop(while: { $0 != "--launch-prompt" }).dropFirst().first
        if let result { try? "PROMPT".write(toFile: result, atomically: true, encoding: .utf8) }
        // waitUntilFront can take a second. A stop scheduled sooner fires before the alert exists.
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) {
            if NSApp.modalWindow != nil { NSApp.stopModal(withCode: .alertSecondButtonReturn) }
        }
        askAboutLogos()
        let key = NSApp.keyWindow.map { String(describing: type(of: $0)) } ?? "nil"
        let ok = Connect.shownWhileActive
        let line = ok ? "PASS launch prompt active" : "FAIL launch prompt active shownWhileActive=\(Connect.shownWhileActive) isActive=\(NSApp.isActive) key=\(key)"
        print(line)
        fflush(stdout)
        if let result {
            try? line.write(toFile: result, atomically: true, encoding: .utf8)
        }
        exit(ok ? 0 : 1)
    }

    /// Header double-click away from every edge folds in place and does not tuck.
    func auditInPlaceCollapse() -> String? {
        guard let panel else { return "no panel" }
        guard let screen = panel.screen ?? NSScreen.main else { return "no screen" }
        let vis = screen.visibleFrame
        let size = NSSize(width: min(320, vis.width * 0.4), height: min(280, vis.height * 0.35))
        let origin = NSPoint(x: vis.midX - size.width / 2, y: vis.midY - size.height / 2)
        DockModel.shared.edge = nil
        DockModel.shared.explicitHide = false
        panel.dockEdge = nil
        panel.place(NSRect(origin: origin, size: size), reason: "audit-collapse")
        if !prefs.collapse.expanded { CollapseInput.send(.doubleClick) }
        let before = panel.frame
        CollapseInput.send(.doubleClick)
        if DockModel.shared.tucked || DockModel.shared.explicitHide {
            return "mid-screen double-click tucked the panel"
        }
        if prefs.collapse.expanded { return "double-click did not collapse" }
        CollapseInput.send(.doubleClick)
        if !prefs.collapse.expanded { return "double-click did not expand again" }
        if DockModel.shared.tucked { return "restoring the panel tucked it" }
        if abs(panel.frame.width - before.width) > 80 { return "in-place collapse changed the width" }
        return nil
    }

    /// A real double-click on the header, not a direct fold call. The drag loop used to drop the second press.
    func auditHeaderDoubleClick() -> String? {
        guard let panel else { return "no panel" }
        guard let screen = panel.screen ?? NSScreen.main else { return "no screen" }
        let vis = screen.visibleFrame
        let size = NSSize(width: min(438, vis.width * 0.5), height: min(640, vis.height * 0.6))
        let origin = NSPoint(x: vis.midX - size.width / 2, y: vis.midY - size.height / 2)
        DockModel.shared.edge = nil
        DockModel.shared.explicitHide = false
        DockModel.shared.pinned = false
        panel.dockEdge = nil
        var state = prefs.collapse
        state.mode = .doubleClick
        state.expanded = true
        state.armed = false
        state.hoverPeek = false
        state.held = false
        prefs.collapse = state
        for window in NSApp.windows where window !== panel && window.isVisible {
            window.level = .normal
            window.orderOut(nil)
        }
        panel.place(NSRect(origin: origin, size: size), reason: "audit-header-double")
        panel.orderFrontRegardless()
        (panel.contentView as? HeaderShieldHost)?.installHeaderShield()
        pump(0.3)
        if !prefs.collapse.expanded { return "panel was already folded" }
        let before = panel.frame
        guard before.height > 120 else { return "panel was not tall enough (\(Int(before.height)))" }
        let stable = headerFrameSettled(panel)
        let fallback = panel.convertPoint(toScreen: NSPoint(x: panel.frame.width / 2, y: panel.frame.height - 22))
        let point = headerOwnedPoint(panel) ?? fallback
        let diagnosis = headerClickDiagnosis(panel, at: point, stable: stable)
        NSLog("Phosphor header double-click %@", diagnosis)
        print("header double-click \(diagnosis)")
        fflush(stdout)
        let wasThrough = panel.ignoresMouseEvents
        panel.ignoresMouseEvents = false
        NSApp.activate(ignoringOtherApps: true)
        panel.orderFrontRegardless()
        warpMouse(point)
        // A same-process HID post is dropped before sendEvent. The session tap is still the
        // window server: it hit-tests and delivers. Nothing here calls sendEvent directly.
        for event in headerDoubleClickEvents(at: point) {
            event.post(tap: .cgSessionEventTap)
        }
        // The window server has already hit-tested these. A nested run loop does not
        // dequeue them; NSApp.run does, by taking the next event and sending it.
        drainPostedClicks(until: Date().addingTimeInterval(NSEvent.doubleClickInterval + 0.5))
        panel.ignoresMouseEvents = wasThrough
        if DockModel.shared.tucked || panel.frame.width <= EdgeDock.thickness + 2 {
            return "double-click tucked the panel to \(Int(panel.frame.width))x\(Int(panel.frame.height))"
        }
        if prefs.collapse.expanded || panel.frame.height > before.height - 24 {
            return "header double-click left the panel \(Int(panel.frame.width))x\(Int(panel.frame.height)) expanded=\(prefs.collapse.expanded)"
        }
        return nil
    }

    /// True once the frame stops changing. A click during the resize animation misses the header.
    private func headerFrameSettled(_ panel: HUDPanel) -> Bool {
        var mark = panel.frame
        var stable = true
        let until = Date().addingTimeInterval(0.35)
        while Date() < until {
            RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.05))
            if panel.frame != mark {
                stable = false
                mark = panel.frame
            }
        }
        return stable && panel.frame == mark
    }

    /// A point in the header band that the window server assigns to the HUD.
    /// The top sample can belong to the window behind even when the shield is painted.
    private func headerOwnedPoint(_ panel: HUDPanel) -> NSPoint? {
        let depth = min(WallDrag.headerDepth, panel.frame.height)
        let xs = [panel.frame.width / 2, 48, max(48, panel.frame.width - 48)]
        var dy = CGFloat(8)
        while dy < depth {
            for x in xs {
                let screen = panel.convertPoint(toScreen: NSPoint(x: x, y: panel.frame.height - dy))
                if NSWindow.windowNumber(at: screen, belowWindowWithWindowNumber: 0) == panel.windowNumber {
                    return screen
                }
            }
            dy += 4
        }
        return nil
    }

    /// Which of the delivery suspects applies, before the click is posted.
    private func headerClickDiagnosis(_ panel: HUDPanel, at point: NSPoint, stable: Bool) -> String {
        let primary = NSScreen.screens.first { $0.frame.origin == .zero }?.frame.height
            ?? NSScreen.main?.frame.height
            ?? point.y
        let cg = CGPoint(x: point.x, y: primary - point.y)
        let owner = NSWindow.windowNumber(at: point, belowWindowWithWindowNumber: 0)
        let ownerKind = NSApp.windows.first { $0.windowNumber == owner }.map { String(describing: type(of: $0)) } ?? "outside"
        let unflipped = NSWindow.windowNumber(at: NSPoint(x: point.x, y: primary - point.y), belowWindowWithWindowNumber: 0)
        let shield = (panel.contentView as? HUDChrome)?.headerShield
        let hostAccepts = (panel.contentView as? HUDChrome)?.host.acceptsFirstMouse(for: nil) ?? false
        let suspect: String
        if panel.ignoresMouseEvents {
            suspect = "ignoresMouseEvents"
        } else if !stable {
            suspect = "animation"
        } else if owner != panel.windowNumber && unflipped == panel.windowNumber {
            suspect = "flipped-coordinates"
        } else if owner != panel.windowNumber {
            suspect = "click-misses-panel"
        } else {
            suspect = "none"
        }
        return String(format: "suspect=%@ appKit=(%.0f,%.0f) cg=(%.0f,%.0f) primary=%.0f owner=%d %@ hud=%d ignores=%d level=%d key=%d active=%d stable=%d shieldFirst=%d hostFirst=%d chromeFirst=%d",
                      suspect, point.x, point.y, cg.x, cg.y, primary, owner, ownerKind, panel.windowNumber,
                      panel.ignoresMouseEvents ? 1 : 0, panel.level.rawValue, panel.isKeyWindow ? 1 : 0,
                      NSApp.isActive ? 1 : 0, stable ? 1 : 0,
                      shield?.acceptsFirstMouse(for: nil) == true ? 1 : 0,
                      hostAccepts ? 1 : 0,
                      panel.contentView?.acceptsFirstMouse(for: nil) == true ? 1 : 0)
    }

    /// Two presses at the same point. The second is click state 2, the way a double-click arrives.
    /// Quartz mouse locations are top-left, so AppKit's bottom-left point is flipped on the way out.
    private func headerDoubleClickEvents(at point: NSPoint) -> [CGEvent] {
        let primary = NSScreen.screens.first { $0.frame.origin == .zero }?.frame.height
            ?? NSScreen.main?.frame.height
            ?? point.y
        let cg = CGPoint(x: point.x, y: primary - point.y)
        let source = CGEventSource(stateID: .combinedSessionState)
        source?.localEventsSuppressionInterval = 0
        func make(_ type: CGEventType, _ clicks: Int64) -> CGEvent? {
            guard let event = CGEvent(mouseEventSource: source, mouseType: type,
                                      mouseCursorPosition: cg, mouseButton: .left) else { return nil }
            event.setIntegerValueField(.mouseEventClickState, value: clicks)
            return event
        }
        return [make(.leftMouseDown, 1), make(.leftMouseUp, 1), make(.leftMouseDown, 2), make(.leftMouseUp, 2)].compactMap { $0 }
    }

    /// Dispatch clicks the window server already queued. This is the main run loop's step, not a direct header call.
    @discardableResult
    private func drainPostedClicks(until limit: Date) -> String {
        var seen: [String] = []
        while Date() < limit {
            let slice = Date().addingTimeInterval(0.05)
            guard let event = NSApp.nextEvent(matching: [.leftMouseDown, .leftMouseUp, .leftMouseDragged, .keyDown, .keyUp],
                                              until: slice, inMode: .default, dequeue: true) else { continue }
            if event.type == .leftMouseDown || event.type == .leftMouseUp {
                seen.append("\(event.type.rawValue)@\(event.window?.windowNumber ?? -1)")
            }
            NSApp.sendEvent(event)
        }
        return seen.joined(separator: ",")
    }

    /// Menu Hide then Show, through the same actions as the menu items.
    func auditHideShow() -> String? {
        guard let panel else { return "no panel" }
        if !panel.isVisible { revealPanel() }
        UserDefaults.standard.set(true, forKey: HideHint.shownKey)
        toggleHUD()
        if panel.isVisible { return "Hide left the panel visible" }
        toggleHUD()
        if !panel.isVisible { return "Show left the panel hidden" }
        return nil
    }

    /// The first Hide shows a non-modal hint. Show, and a few seconds passing, both close it.
    func auditHideHint() -> String? {
        guard let panel else { return "no panel" }
        UserDefaults.standard.set(false, forKey: HideHint.shownKey)
        HideHint.dismiss()
        HideHint.present()
        if NSApp.modalWindow != nil { return "hide hint opened a modal" }
        guard HideHint.isShowing else { return "hide hint did not appear" }
        if !HideHint.message.contains("Command-Shift-M") {
            return "hide hint did not name the hotkey (\(HideHint.message))"
        }
        revealPanel()
        if let stuck = hideHintStuck("Show") { return stuck }
        if !panel.isVisible { return "Show left the HUD hidden" }
        if !panel.isKeyWindow { return "Show did not make the HUD key" }
        HideHint.present()
        postKeyChord(key: KeyChord.escape, flags: [])
        drainPostedClicks(until: Date().addingTimeInterval(0.6))
        if let stuck = hideHintStuck("Escape") { return stuck }
        HideHint.present()
        postKeyChord(key: 36, flags: [])
        drainPostedClicks(until: Date().addingTimeInterval(0.6))
        if let stuck = hideHintStuck("Return") { return stuck }
        HideHint.present()
        postKeyChord(key: KeyChord.w, flags: [.maskCommand])
        drainPostedClicks(until: Date().addingTimeInterval(0.6))
        if let stuck = hideHintStuck("Command-W") { return stuck }
        HideHint.present()
        pump(0.3)
        guard let ok = HideHint.okPoint else { return "hide hint has no OK button" }
        let prepared = HideHint.prepareClick()
        NSApp.activate(ignoringOtherApps: true)
        postScreenClick(at: ok)
        let seen = drainPostedClicks(until: Date().addingTimeInterval(NSEvent.doubleClickInterval + 0.5))
        if let stuck = hideHintStuck("OK") {
            let owner = NSWindow.windowNumber(at: ok, belowWindowWithWindowNumber: 0)
            return "\(stuck) \(prepared) owner=\(owner) hint=\(HideHint.windowNumber) events=[\(seen)]"
        }
        UserDefaults.standard.set(true, forKey: HideHint.shownKey)
        hidePanel()
        HideHint.present()
        applicationDidBecomeActive(Notification(name: NSApplication.didBecomeActiveNotification))
        _ = panel.accessibilityFrame()
        _ = panel.accessibilityChildren()
        for window in NSApp.windows { _ = window.accessibilityFrame() }
        if panel.isVisible { return "AX query showed the hidden HUD" }
        if !HideHint.isShowing { return "AX query closed the hide hint" }
        _ = applicationShouldHandleReopen(NSApp, hasVisibleWindows: false)
        if let stuck = hideHintStuck("reopen") { return stuck }
        if !panel.isVisible { return "Dock reopen left the HUD hidden" }
        HideHint.present()
        guard let menu = statusItem?.menu else { return "no status menu" }
        HUDPanel.userOpeningMenu = true
        menuWillOpen(menu)
        if let stuck = hideHintStuck("menu") { return stuck }
        HideHint.present()
        let until = Date().addingTimeInterval(HideHint.seconds + 0.8)
        while Date() < until && HideHint.isShowing {
            RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.1))
        }
        if let stuck = hideHintStuck("timeout") { return stuck }
        for _ in 0..<8 {
            HideHint.present()
            if !HideHint.isShowing { return "hide hint did not reopen" }
            HideHint.dismiss()
            if HideHint.isShowing || HideHint.isListed { return "hide hint stayed up after close" }
        }
        return nil
    }

    /// A real session-tap right-click, the kind a trackpad sends. Not postToPid and not a hand-built NSEvent.
    func auditFirstRightClick() -> String? {
        guard let panel else { return "no panel" }
        guard let screen = panel.screen ?? NSScreen.main else { return "no screen" }
        if HUDPanel.userHidden || !panel.isVisible { revealPanel() }
        DockModel.shared.edge = nil
        DockModel.shared.open = false
        if !prefs.collapse.expanded { CollapseInput.send(.doubleClick) }
        let vis = screen.visibleFrame
        let size = NSSize(width: min(360, vis.width * 0.4), height: min(280, vis.height * 0.4))
        panel.place(NSRect(x: vis.midX - size.width / 2, y: vis.midY - size.height / 2,
                           width: size.width, height: size.height), reason: "audit-right-click")
        pump(0.3)
        if let problem = firstMouseProblem(panel) { return problem }
        if #available(macOS 14, *) { NSApp.deactivate() }
        pump(0.2)
        if let problem = sessionRightClick(named: "after launch", panel: panel) { return problem }
        if !bringTextEditFront() {
            let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "none"
            return "TextEdit did not leave Phosphor inactive (front=\(front))"
        }
        if let problem = sessionRightClick(named: "TextEdit front", panel: panel) { return problem }
        NSApp.setActivationPolicy(.accessory)
        return takeFrontBackFromTextEdit()
    }

    /// Later checks type into Phosphor. TextEdit quits asynchronously, so activation is
    /// retried until Phosphor is really frontmost instead of being asked for once.
    private func takeFrontBackFromTextEdit() -> String? {
        NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.TextEdit").forEach { $0.terminate() }
        let me = ProcessInfo.processInfo.processIdentifier
        let deadline = Date().addingTimeInterval(5)
        while Date() < deadline {
            NSApp.activate(ignoringOtherApps: true)
            pump(0.1)
            if NSApp.isActive || NSWorkspace.shared.frontmostApplication?.processIdentifier == me { return nil }
        }
        let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "none"
        return "Phosphor did not become active again after TextEdit (front=\(front))"
    }

    /// The view under the pointer must take the first click while Phosphor is inactive.
    /// A SwiftUI subview returns false, and the window server then drops the right-click.
    private func firstMouseProblem(_ panel: HUDPanel) -> String? {
        panel.layoutIfNeeded()
        panel.displayIfNeeded()
        let chrome = panel.contentView as? HUDChrome
        let host = chrome?.host
        let savedHostMenu = host?.menu
        let savedChromeMenu = chrome?.menu
        host?.menu = nil
        chrome?.menu = nil
        panel.resignKey()
        let before = HUDPanel.menuSessions
        let local = NSPoint(x: panel.frame.width / 2, y: max(36, panel.frame.height / 2))
        let fallback = statusItem?.menu
        // Repeats: a menu that opens after the first fire would otherwise track forever.
        let timer = Timer(timeInterval: 0.3, repeats: true) { _ in
            MainActor.assumeIsolated { (HUDPanel.trackingMenu ?? fallback)?.cancelTracking() }
        }
        RunLoop.current.add(timer, forMode: .common)
        RunLoop.current.add(timer, forMode: .eventTracking)
        defer { timer.invalidate() }
        if let probe = NSEvent.mouseEvent(with: .rightMouseDown, location: local, modifierFlags: [],
                                          timestamp: ProcessInfo.processInfo.systemUptime,
                                          windowNumber: panel.windowNumber, context: nil,
                                          eventNumber: 1, clickCount: 1, pressure: 1) {
            host?.rightMouseDown(with: probe)
        }
        if HUDPanel.menuSessions == before { pump(1.0) }
        fallback?.cancelTracking()
        host?.menu = savedHostMenu
        chrome?.menu = savedChromeMenu
        if HUDPanel.menuSessions == before {
            let name = host.map { String(describing: type(of: $0)) } ?? "nil"
            return "first right-click: \(name) did not open the menu from rightMouseDown while the panel was not key"
        }
        return nil
    }

    /// The app is not activated first. The window server must deliver this click.
    private func sessionRightClick(named name: String, panel: HUDPanel) -> String? {
        HUDPanel.menuSessions = 0
        let local = NSPoint(x: panel.frame.width / 2, y: panel.frame.height / 2)
        let point = panel.convertToScreen(NSRect(origin: local, size: .zero)).origin
        let menu = panel.contentView?.menu ?? statusItem?.menu
        let timer = Timer(timeInterval: 0.35, repeats: true) { _ in
            MainActor.assumeIsolated { (HUDPanel.trackingMenu ?? menu)?.cancelTracking() }
        }
        RunLoop.current.add(timer, forMode: .common)
        RunLoop.current.add(timer, forMode: .eventTracking)
        defer { timer.invalidate() }
        postSessionRightClick(at: point)
        let seen = drainRightClicks(until: Date().addingTimeInterval(1.2))
        if HUDPanel.menuSessions < 1 { pump(1.2) }
        menu?.cancelTracking()
        if HUDPanel.menuSessions < 1 {
            return "first right-click (\(name)) did not open the menu events=[\(seen)] active=\(NSApp.isActive ? 1 : 0)"
        }
        return nil
    }

    private var menuAuditRan = false
    private var menuAuditRetried = false
    private var menuAXAuditNote: String?
    private var submenuAuditNote: String?

    /// One context-menu session, with another app in front. VoiceOver must see the menu,
    /// and the first hover that crosses another row must open the submenu.
    func auditSubmenuTracking() -> String? {
        runMenuTrackingAudit()
        return submenuAuditNote
    }

    func auditMenuAccessibility() -> String? {
        runMenuTrackingAudit()
        return menuAXAuditNote
    }

    private func runMenuTrackingAudit() {
        if menuAuditRan { return }
        menuAuditRan = true
        guard let panel else {
            menuAXAuditNote = "no panel"
            submenuAuditNote = "no panel"
            return
        }
        if HUDPanel.userHidden || !panel.isVisible { revealPanel() }
        DockModel.shared.edge = nil
        DockModel.shared.open = false
        if !prefs.collapse.expanded { CollapseInput.send(.doubleClick) }
        pump(0.15)
        // Any first responder left over from a dialog swallows the next menu once another
        // app is front. Clear it before Finder activates.
        NSApp.keyWindow?.makeFirstResponder(nil)
        bringFinderFront()
        let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "none"
        if front != "com.apple.finder" {
            submenuAuditNote = "Finder was not front (front=\(front) active=\(NSApp.isActive ? 1 : 0))"
        }
        guard let chrome = panel.contentView as? HUDChrome else {
            menuAXAuditNote = "no HUD chrome"
            submenuAuditNote = submenuAuditNote ?? "no HUD chrome"
            NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.TextEdit").forEach { $0.terminate() }
            return
        }
        let host = chrome.host
        let menu = chrome.menu ?? host.menu ?? statusItem?.menu
        let probe = MenuTrackProbe()
        // One step per fire, and no nested tracking loop. A nested loop steals the
        // mouse events, so the menu never highlights the row the pointer crossed.
        let timer = Timer(timeInterval: 0.35, repeats: true) { _ in
            MainActor.assumeIsolated { self.stepSubmenu(probe, menu: menu) }
        }
        RunLoop.current.add(timer, forMode: .common)
        RunLoop.current.add(timer, forMode: .eventTracking)
        let cancel = Timer(timeInterval: 2.4, repeats: false) { _ in menu?.cancelTracking() }
        RunLoop.current.add(cancel, forMode: .common)
        RunLoop.current.add(cancel, forMode: .eventTracking)
        let local = NSPoint(x: panel.frame.width / 2, y: max(36, panel.frame.height * 0.35))
        if let event = NSEvent.mouseEvent(with: .rightMouseDown, location: local, modifierFlags: [],
                                          timestamp: ProcessInfo.processInfo.systemUptime,
                                          windowNumber: panel.windowNumber, context: nil,
                                          eventNumber: 7, clickCount: 1, pressure: 1) {
            host.rightMouseDown(with: event)
        }
        if !probe.ran { pump(3.0) }
        menu?.cancelTracking()
        probe.sawActive = probe.sawActive || NSApp.isActive
        timer.invalidate()
        cancel.invalidate()
        if let menu { disarmSubmenus(menu) }
        print("menu ax menus=\(probe.axMenus) items=\(probe.axItems) active=\(probe.activeAtOpen ? 1 : 0) opens=\(probe.opens) step=\(probe.step) crossed=\(probe.crossed ? 1 : 0)")
        fflush(stdout)
        if menuAXAuditNote == nil {
            if !probe.ran || !probe.sawActive || probe.axMenus < 1 || probe.axItems < 1 || !probe.sawMenuTitle {
                menuAXAuditNote = "context menu missing from the accessibility tree (menus=\(probe.axMenus) items=\(probe.axItems) active=\(probe.sawActive ? 1 : 0) ran=\(probe.ran ? 1 : 0) titles=[\(probe.axTitles.joined(separator: ","))])"
            }
        }
        if submenuAuditNote == nil {
            if !probe.ran {
                submenuAuditNote = "context menu did not stay open long enough to track a submenu"
            } else if !probe.crossed {
                submenuAuditNote = "pointer did not cross another menu row before the submenu (rows=[\(probe.titles.joined(separator: ","))] windows=\(probe.windows))"
            } else if probe.opens < 1 {
                submenuAuditNote = "submenu did not open after the pointer crossed another row with \(front) front (opens=\(probe.opens) rows=[\(probe.titles.joined(separator: ","))] windows=\(probe.windows))"
            }
        }
        // Synthetic hover on a CI runner can miss the first submenu. One retry, same assertion.
        if submenuAuditNote != nil, probe.opens < 1, !menuAuditRetried {
            menuAuditRetried = true
            menuAuditRan = false
            submenuAuditNote = nil
            runMenuTrackingAudit()
        }
        NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.TextEdit").forEach { $0.terminate() }
        NSApp.setActivationPolicy(.accessory)
        NSApp.activate(ignoringOtherApps: true)
    }

    /// Finder is already running. The submenu check uses it as the front app.
    @discardableResult
    private func bringFinderFront() -> Bool {
        panel?.resignKey()
        let deadline = Date().addingTimeInterval(6)
        while Date() < deadline {
            if #available(macOS 14, *) { NSApp.deactivate() }
            NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first?
                .activate(options: [.activateIgnoringOtherApps])
            let open = Process()
            open.executableURL = URL(fileURLWithPath: "/usr/bin/open")
            open.arguments = ["-a", "Finder"]
            try? open.run()
            open.waitUntilExit()
            RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.1))
            if NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.finder" { return true }
        }
        return NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.finder"
    }

    /// TextEdit in front and Phosphor inactive, the same setup as a right-click after switching apps.
    @discardableResult
    private func bringTextEditFront() -> Bool {
        NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.TextEdit").forEach { $0.terminate() }
        let gone = Date().addingTimeInterval(2)
        while Date() < gone, !NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.TextEdit").isEmpty {
            RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.05))
        }
        NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/TextEdit.app"))
        let deadline = Date().addingTimeInterval(10)
        while Date() < deadline {
            panel?.resignKey()
            if #available(macOS 14, *) { NSApp.deactivate() }
            let task = Process()
            task.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            task.arguments = ["-e", "tell application \"TextEdit\" to activate"]
            try? task.run()
            task.waitUntilExit()
            panel?.orderFrontRegardless()
            let settle = Date().addingTimeInterval(0.3)
            while Date() < settle {
                RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.05))
                let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
                if front == "com.apple.TextEdit", panel?.isVisible == true { return true }
            }
        }
        let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        return front == "com.apple.TextEdit" && panel?.isVisible == true
    }

    /// Each call posts one pointer move and returns, so menu tracking can see it.
    private func stepSubmenu(_ probe: MenuTrackProbe, menu: NSMenu?) {
        guard let menu else { return }
        if probe.step == 0 {
            probe.ran = true
            probe.sawActive = NSApp.isActive
            armSubmenus(menu)
            let snap = axMenuSnapshot()
            probe.axMenus = snap.menus
            probe.axItems = snap.items
            probe.axTitles = snap.titles
            probe.sawMenuTitle = snap.sawMenuTitle
            probe.activeAtOpen = NSApp.isActive
            probe.windows = NSApp.windows.filter(\.isVisible).map { "\(type(of: $0))" }.joined(separator: ",")
            let window = menuWindows().first
            let target = T.t("menu.activity")
            let other = T.t("menu.display")
            probe.other = window.flatMap { itemPoint(menu, window: $0, title: other) } ?? snap.points[other]
            probe.target = window.flatMap { itemPoint(menu, window: $0, title: target) } ?? snap.points[target]
            if let target = probe.target {
                probe.side = submenuSide(from: target, menuWindow: window)
            }
            probe.before = HUDPanel.submenuOpens
            if let other = probe.other { postPointer(other, kind: .rightMouseDragged) }
            probe.step = 1
            return
        }
        if probe.step == 1 {
            if let target = probe.target { postPointer(target, kind: .rightMouseDragged) }
            noteHighlight(menu, probe)
            probe.crossed = probe.other != nil && probe.target != nil
            probe.step = 2
            return
        }
        if probe.step == 2 {
            if let side = probe.side.first { postPointer(side, kind: .rightMouseDragged) }
            noteHighlight(menu, probe)
            probe.step = 3
            return
        }
        probe.opens = HUDPanel.submenuOpens - probe.before
        probe.sawActive = probe.sawActive || NSApp.isActive
        noteHighlight(menu, probe)
        if probe.side.count > 2, probe.opens < 1 {
            postPointer(probe.side[2], kind: .mouseMoved)
        }
        probe.step = 4
        menu.cancelTracking()
    }

    private func noteHighlight(_ menu: NSMenu, _ probe: MenuTrackProbe) {
        guard let title = menu.highlightedItem?.title, !title.isEmpty else { return }
        if probe.titles.last != title { probe.titles.append(title) }
    }

    private func submenuSide(from item: NSPoint, menuWindow: NSWindow?) -> [NSPoint] {
        let frame = menuWindow?.frame
        let right = (frame?.maxX ?? item.x) + 30
        let left = (frame?.minX ?? item.x) - 30
        return [
            NSPoint(x: right, y: item.y),
            NSPoint(x: right + 36, y: item.y),
            NSPoint(x: left, y: item.y),
            NSPoint(x: left - 36, y: item.y)
        ]
    }

    private func menuWindows() -> [NSWindow] {
        NSApp.windows.filter { window in
            guard window.isVisible, !(window is HUDPanel) else { return false }
            return String(describing: type(of: window)).localizedCaseInsensitiveContains("Menu")
        }
    }

    /// Item centers from the top of the menu window. AppKit lays rows out in this order.
    private func itemPoint(_ menu: NSMenu, window: NSWindow, title: String) -> NSPoint? {
        let frame = window.frame
        var y = frame.maxY - 4
        for item in menu.items {
            if item.isSeparatorItem {
                y -= 12
                continue
            }
            let height: CGFloat = 22
            y -= height
            if item.title == title {
                return NSPoint(x: frame.midX, y: y + height / 2)
            }
        }
        return nil
    }

    private func armSubmenus(_ menu: NSMenu) {
        for item in menu.items {
            guard let sub = item.submenu else { continue }
            sub.delegate = self
            armSubmenus(sub)
        }
    }

    private func disarmSubmenus(_ menu: NSMenu) {
        for item in menu.items {
            guard let sub = item.submenu else { continue }
            sub.delegate = nil
            disarmSubmenus(sub)
        }
    }

    private func postPointer(_ screen: NSPoint, kind: CGEventType) {
        let height = NSScreen.screens.first { $0.frame.origin == .zero }?.frame.height
            ?? NSScreen.main?.frame.height
            ?? screen.y
        let cg = CGPoint(x: screen.x, y: height - screen.y)
        CGWarpMouseCursorPosition(cg)
        let source = CGEventSource(stateID: .combinedSessionState)
        source?.localEventsSuppressionInterval = 0
        let button: CGMouseButton = kind == .mouseMoved ? .left : .right
        if let moved = CGEvent(mouseEventSource: source, mouseType: kind, mouseCursorPosition: cg, mouseButton: button) {
            moved.post(tap: .cgSessionEventTap)
        }
        guard let window = menuWindows().first else { return }
        let local = window.convertPoint(fromScreen: screen)
        let type: NSEvent.EventType = kind == .mouseMoved ? .mouseMoved : .rightMouseDragged
        guard let event = NSEvent.mouseEvent(with: type, location: local, modifierFlags: [],
                                             timestamp: ProcessInfo.processInfo.systemUptime,
                                             windowNumber: window.windowNumber, context: nil,
                                             eventNumber: 3, clickCount: 0, pressure: kind == .mouseMoved ? 0 : 1) else { return }
        NSApp.postEvent(event, atStart: false)
    }

    private func axMenuSnapshot() -> (menus: Int, items: Int, titles: [String], sawMenuTitle: Bool, points: [String: NSPoint]) {
        let app = AXUIElementCreateApplication(ProcessInfo.processInfo.processIdentifier)
        var stack: [AXUIElement] = [app]
        var seen = 0
        var menus = 0
        var items = 0
        var titles: [String] = []
        var points: [String: NSPoint] = [:]
        let wanted: Set<String> = [
            T.t("menu.activity"), T.t("menu.display"), T.t("menu.about"), T.t("menu.services")
        ]
        while !stack.isEmpty && seen < 800 {
            let element = stack.removeLast()
            seen += 1
            var roleValue: CFTypeRef?
            let role = AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &roleValue) == .success
                ? roleValue as? String : nil
            var titleValue: CFTypeRef?
            let title = AXUIElementCopyAttributeValue(element, kAXTitleAttribute as CFString, &titleValue) == .success
                ? titleValue as? String : nil
            if role == "AXMenu" { menus += 1 }
            if role == "AXMenuItem" {
                items += 1
                if let title, !title.isEmpty {
                    titles.append(title)
                    if wanted.contains(title), points[title] == nil, let point = axItemCenter(element) {
                        points[title] = point
                    }
                }
            }
            for attr in [kAXChildrenAttribute, kAXVisibleChildrenAttribute] as [String] {
                var value: CFTypeRef?
                if AXUIElementCopyAttributeValue(element, attr as CFString, &value) == .success,
                   let children = value as? [AXUIElement] {
                    stack.append(contentsOf: children)
                }
            }
        }
        let saw = titles.contains { wanted.contains($0) }
        return (menus, items, titles, saw, points)
    }

    /// Accessibility positions are top-left, in screen pixels. AppKit wants bottom-left.
    private func axItemCenter(_ element: AXUIElement) -> NSPoint? {
        var positionValue: CFTypeRef?
        var sizeValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &positionValue) == .success,
              AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &sizeValue) == .success,
              let positionValue, let sizeValue,
              CFGetTypeID(positionValue) == AXValueGetTypeID(),
              CFGetTypeID(sizeValue) == AXValueGetTypeID() else { return nil }
        var position = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(positionValue as! AXValue, .cgPoint, &position),
              AXValueGetValue(sizeValue as! AXValue, .cgSize, &size) else { return nil }
        let height = NSScreen.screens.first { $0.frame.origin == .zero }?.frame.height
            ?? NSScreen.main?.frame.height
            ?? 0
        let appKitY = height - position.y - size.height
        return NSPoint(x: position.x + size.width / 2, y: appKitY + size.height / 2)
    }

    /// Reset, then the relaunch path: the saved frame comes back and the content asks for the default width.
    /// A window that was on the right edge must come back at the default width, still on that edge.
    func auditResetWindowEdge() -> String? {
        guard let panel else { return "no panel" }
        guard let screen = panel.screen ?? NSScreen.main else { return "no screen" }
        if HUDPanel.userHidden || !panel.isVisible { revealPanel() }
        DockModel.shared.edge = nil
        DockModel.shared.open = false
        panel.dockEdge = nil
        panel.dockSize = nil
        if !prefs.collapse.expanded { CollapseInput.send(.doubleClick) }
        let savedUser = prefs.hudUserSized
        let savedW = prefs.hudWidth
        let savedH = prefs.hudHeight
        let savedFrame = panel.frame
        let savedContent = panel.contentWidth
        defer {
            prefs.hudUserSized = savedUser
            prefs.hudWidth = savedW
            prefs.hudHeight = savedH
            panel.contentWidth = savedContent
            panel.place(savedFrame, reason: "audit-reset-restore")
        }
        let wide: CGFloat = 520
        let height: CGFloat = 280
        let full = screen.frame
        prefs.hudUserSized = true
        prefs.hudWidth = wide
        prefs.hudHeight = height
        panel.contentWidth = wide
        panel.place(NSRect(x: full.maxX - wide, y: full.maxY - height - 36, width: wide, height: height),
                    reason: "audit-wide")
        let anchored = panel.frame.maxX
        panel.saveFrame(usingName: "PhosphorHUD")
        resetWindowSize()
        panel.contentWidth = 0
        let theme = ThemeRegistry.shared.theme(prefs.theme)
        let width = prefs.compact ? theme.compactWidth : theme.width
        resize(to: CGSize(width: width, height: height))
        let after = panel.frame
        if abs(after.width - width) > 8 {
            return "reset width is \(Int(after.width)), want \(Int(width))"
        }
        if abs(after.maxX - anchored) > 12 {
            return "reset detached from the right edge by \(Int(anchored - after.maxX))pt (width \(Int(after.width)))"
        }
        guard let saved = autosavedHUDFrame() else { return "relaunch has no saved frame" }
        if abs(saved.width - width) > 8 || abs(saved.maxX - anchored) > 12 {
            return "relaunch would restore width \(Int(saved.width)) detached by \(Int(anchored - saved.maxX))pt"
        }
        return nil
    }

    /// The frame AppKit writes for the next launch. A later setFrame would overwrite it.
    private func autosavedHUDFrame() -> NSRect? {
        guard let raw = UserDefaults.standard.string(forKey: "NSWindow Frame PhosphorHUD") else { return nil }
        let nums = raw.split(separator: " ").compactMap { Double($0) }
        guard nums.count >= 4 else { return nil }
        return NSRect(x: nums[0], y: nums[1], width: nums[2], height: nums[3])
    }

    /// A posted wheel and the scroll event the window delivers when the pointer is over the HUD.
    /// The content has to be taller than the window, or the check does not pass.
    func auditScrollWheel() -> String? {
        guard let panel, let chrome = panel.contentView as? HUDChrome else { return "no panel" }
        let host = chrome.host
        guard host.bounds.width > 40, host.bounds.height > 40 else { return "HUD has no area to scroll" }
        let scroll = NSScrollView(frame: host.bounds)
        scroll.hasVerticalScroller = true
        scroll.autoresizingMask = [.width, .height]
        scroll.drawsBackground = false
        let document = NSView(frame: NSRect(x: 0, y: 0, width: host.bounds.width, height: 2400))
        scroll.documentView = document
        host.addSubview(scroll)
        defer { scroll.removeFromSuperview() }
        scroll.layoutSubtreeIfNeeded()
        if (scroll.documentView?.frame.height ?? 0) <= scroll.contentSize.height + 40 {
            return "HUD content did not overflow, so the wheel was not tested"
        }
        let local = chrome.convert(NSPoint(x: scroll.bounds.midX, y: 48), from: scroll)
        let screen = panel.convertToScreen(NSRect(origin: local, size: .zero)).origin
        let height = NSScreen.screens.first { $0.frame.origin == .zero }?.frame.height ?? screen.y
        let cgPoint = CGPoint(x: screen.x, y: height - screen.y)
        CGWarpMouseCursorPosition(cgPoint)
        var reported = 0.0
        var moved = 0.0
        for delta in [Int32(-240), Int32(240)] {
            let origin = scroll.documentVisibleRect.origin.y
            guard let wheel = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1,
                                      wheel1: delta, wheel2: 0, wheel3: 0) else {
                return "could not make a scroll wheel event"
            }
            wheel.location = cgPoint
            wheel.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
            wheel.setIntegerValueField(.scrollWheelEventPointDeltaAxis1, value: Int64(delta))
            wheel.setIntegerValueField(.scrollWheelEventDeltaAxis1, value: Int64(delta))
            wheel.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: Double(delta))
            wheel.post(tap: .cgSessionEventTap)
            guard let event = NSEvent(cgEvent: wheel) else { return "scroll event had no AppKit form" }
            reported = event.scrollingDeltaY
            panel.sendEvent(event)
            chrome.hitTest(local)?.scrollWheel(with: event)
            moved = max(moved, abs(scroll.documentVisibleRect.origin.y - origin))
        }
        let until = Date().addingTimeInterval(0.3)
        while Date() < until {
            let slice = Date().addingTimeInterval(0.05)
            guard let event = NSApp.nextEvent(matching: .scrollWheel, until: slice, inMode: .default, dequeue: true) else { continue }
            panel.sendEvent(event)
        }
        if moved < 1 {
            let hit = chrome.hitTest(local).map { String(describing: type(of: $0)) } ?? "nil"
            return "scroll wheel did not move the HUD (delta \(Int(moved)) scrolling=\(Int(reported)) hit=\(hit))"
        }
        return nil
    }

    /// Ten HID right-clicks just after launch, with another app in front. The menu has to open during the press.
    func auditFreshRightClick() -> String? {
        guard let panel else { return "no panel" }
        prepareHUDForClicks(panel)
        if !bringTextEditFront() {
            let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "none"
            return "TextEdit was not front before the first click (front=\(front))"
        }
        for index in 1...10 {
            frontOtherApp()
            if let problem = hidRightClick(named: "fresh launch \(index)", panel: panel, hold: 0.2) {
                return problem
            }
        }
        return nil
    }

    /// Clicks that follow each other immediately. Each one has to open the menu during that press.
    func auditRapidRightClick() -> String? {
        guard let panel else { return "no panel" }
        prepareHUDForClicks(panel)
        var opened = 0
        for index in 1...48 {
            if hidRightClick(named: "rapid \(index)", panel: panel, hold: 0.05, move: index == 1) == nil { opened += 1 }
        }
        if opened < 48 { return "rapid right-clicks \(opened)/48" }
        return nil
    }

    /// The first right-click after Settings opens and closes has to show the menu.
    func auditSettingsRightClick() -> String? {
        guard let panel else { return "no panel" }
        prepareHUDForClicks(panel)
        SettingsWindow.show(store: store)
        pump(0.3)
        DockWatch.sample("settings")
        NSApp.keyWindow?.performClose(nil)
        SettingsWindow.show(store: store)
        pump(0.1)
        for window in NSApp.windows where window.identifier?.rawValue == "PhosphorSettings" {
            window.performClose(nil)
            window.orderOut(nil)
        }
        pump(0.4)
        DockWatch.sample("settings-closed")
        frontOtherApp()
        return hidRightClick(named: "after Settings", panel: panel, hold: 0.2)
    }

    /// The menu from the fresh-launch clicks has to be in the accessibility tree.
    func auditLaunchMenuAX() -> String? {
        guard let panel else { return "no panel" }
        prepareHUDForClicks(panel)
        frontOtherApp()
        return hidRightClick(named: "fresh launch accessibility", panel: panel, hold: 0.2, readAX: true)
    }

    /// The pointer is already over the HUD when another app becomes front. mouseEntered does not fire.
    func auditRestingPointerClick() -> String? {
        guard let panel else { return "no panel" }
        prepareHUDForClicks(panel)
        let local = NSPoint(x: panel.frame.width / 2, y: max(36, panel.frame.height * 0.35))
        let point = panel.convertToScreen(NSRect(origin: local, size: .zero)).origin
        moveCursorHID(to: point, panel: panel)
        if !bringTextEditFront() {
            let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "none"
            return "TextEdit was not front (front=\(front))"
        }
        if let problem = hidRightClick(named: "pointer resting, TextEdit front", panel: panel, hold: 0.2, move: false) {
            return problem
        }
        bringFinderFront()
        let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "none"
        if front != "com.apple.finder" { return "Finder was not front (front=\(front))" }
        return hidRightClick(named: "pointer resting, Finder front", panel: panel, hold: 0.2, move: false)
    }

    /// The pointer rests on the header, the body, and the footer, then another app comes front.
    /// The menu has to still be open after the button comes up.
    func auditRestingHeaderClick() -> String? {
        guard let panel else { return "no panel" }
        defer {
            NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.TextEdit").forEach { $0.terminate() }
        }
        if let problem = headerClaimsFirstClick(panel) { return problem }
        prepareHUDForClicks(panel)
        let zones: [(String, NSPoint)] = [
            ("header", NSPoint(x: panel.frame.midX, y: panel.frame.maxY - 12)),
            ("body", NSPoint(x: panel.frame.midX, y: panel.frame.midY)),
            ("footer", NSPoint(x: panel.frame.midX, y: panel.frame.minY + 28)),
        ]
        for (name, point) in zones {
            moveCursorHID(to: point, panel: panel)
            if !bringTextEditFront() {
                let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "none"
                return "\(name): TextEdit was not front (front=\(front))"
            }
            if let problem = restingClickStaysOpen(named: "\(name), TextEdit", at: point, panel: panel) {
                return problem
            }
        }
        let header = NSPoint(x: panel.frame.midX, y: panel.frame.maxY - 12)
        moveCursorHID(to: header, panel: panel)
        bringFinderFront()
        let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "none"
        if front != "com.apple.finder" { return "Finder was not front (front=\(front))" }
        return restingClickStaysOpen(named: "header, Finder", at: header, panel: panel)
    }

    /// The topmost on-screen window at a point.
    private func topWindowInfo(at point: NSPoint) -> [String: Any]? {
        let height = NSScreen.screens.first?.frame.height ?? 0
        let flipped = CGPoint(x: point.x, y: height - point.y)
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] ?? []
        return list.first { info in
            guard let bounds = info[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: bounds) else { return false }
            return rect.contains(flipped)
        }
    }

    private func topWindowPID(at point: NSPoint) -> pid_t? {
        (topWindowInfo(at: point)?[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value
    }

    /// The app and window that own the topmost on-screen window at a point, for failure notes.
    private func topWindowOwner(at point: NSPoint) -> String {
        for info in [topWindowInfo(at: point)].compactMap({ $0 }) {
            let owner = info[kCGWindowOwnerName as String] as? String ?? "?"
            let layer = info[kCGWindowLayer as String] as? Int ?? 0
            let name = info[kCGWindowName as String] as? String ?? ""
            return "\(owner)/\(name)/layer \(layer)"
        }
        return "none"
    }

    /// Mouse-down, a short hold, mouse-up. The menu must still be up after the release.
    private func restingClickStaysOpen(named name: String, at screen: NSPoint, panel: HUDPanel) -> String? {
        let menu = panel.contentView?.menu ?? statusItem?.menu
        var openAfterRelease = false
        let up = Timer(timeInterval: 0.15, repeats: false) { _ in
            MainActor.assumeIsolated { self.postHID(.rightMouseUp, at: screen) }
        }
        let check = Timer(timeInterval: 0.35, repeats: true) { _ in
            MainActor.assumeIsolated {
                if HUDPanel.menuIsOpen { openAfterRelease = true }
                menu?.cancelTracking()
            }
        }
        for mode in [RunLoop.Mode.common, .eventTracking, .modalPanel] {
            RunLoop.current.add(up, forMode: mode)
            RunLoop.current.add(check, forMode: mode)
        }
        // A Dock overlay (layer 20) can briefly cover the HUD while TextEdit launches.
        // Click only once the HUD is the window under the pointer.
        let clear = Date().addingTimeInterval(3)
        while topWindowPID(at: screen) != ProcessInfo.processInfo.processIdentifier, Date() < clear {
            RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.05))
        }
        let before = HUDPanel.menuSessions
        let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "none"
        postHID(.rightMouseDown, at: screen)
        let delivered = deliverOne(.rightMouseDown, within: 1.2)
        up.invalidate()
        check.invalidate()
        menu?.cancelTracking()
        // The button has to end up, and that mouse-up must not be waiting for the next menu.
        postHID(.rightMouseUp, at: screen)
        discardRightMouse(until: Date().addingTimeInterval(0.2))
        if !openAfterRelease {
            return "\(name) menu did not stay open after release (delivered=\(delivered) "
                + "opened=\(HUDPanel.menuSessions - before) front=\(front) top=\(topWindowOwner(at: screen)) "
                + "level=\(panel.level.rawValue))"
        }
        return nil
    }

    /// The view under the header has to accept the first click while another app is front.
    /// A SwiftUI child returns false, and the window server then drops the right-click.
    private func headerClaimsFirstClick(_ panel: HUDPanel) -> String? {
        panel.layoutIfNeeded()
        guard let chrome = panel.contentView else { return "no chrome" }
        let local = NSPoint(x: chrome.bounds.midX, y: chrome.bounds.maxY - 12)
        let hit = chrome.hitTest(chrome.convert(local, to: chrome.superview))
        let name = hit.map { String(describing: type(of: $0)) } ?? "nil"
        if hit?.acceptsFirstMouse(for: nil) != true {
            return "header hit \(name) does not accept the first click"
        }
        return nil
    }

    /// A press held past half a second, then released on empty space, has to leave the menu up.
    func auditLongPressMenu() -> String? {
        guard let panel else { return "no panel" }
        prepareHUDForClicks(panel)
        let local = NSPoint(x: panel.frame.width / 2, y: max(36, panel.frame.height * 0.35))
        let point = panel.convertToScreen(NSRect(origin: local, size: .zero)).origin
        moveCursorHID(to: point, panel: panel)
        let menu = panel.contentView?.menu ?? statusItem?.menu
        var openAfterRelease = false
        let up = Timer(timeInterval: 0.55, repeats: false) { _ in
            MainActor.assumeIsolated { self.postHID(.rightMouseUp, at: point) }
        }
        let check = Timer(timeInterval: 0.85, repeats: true) { _ in
            MainActor.assumeIsolated {
                if HUDPanel.menuIsOpen { openAfterRelease = true }
                menu?.cancelTracking()
            }
        }
        for mode in [RunLoop.Mode.common, .eventTracking, .modalPanel] {
            RunLoop.current.add(up, forMode: mode)
            RunLoop.current.add(check, forMode: mode)
        }
        postHID(.rightMouseDown, at: point)
        _ = deliverOne(.rightMouseDown, within: 2)
        up.invalidate()
        check.invalidate()
        menu?.cancelTracking()
        discardRightMouse(until: Date().addingTimeInterval(0.1))
        if !openAfterRelease { return "long press menu closed when the button came up" }
        return nil
    }

    /// Press durations the MacBook review used: 100, 150, 250, 600 and 1000 ms.
    /// Each zone has to open the menu and leave it open after the button comes up.
    func auditPressDurations() -> String? {
        guard let panel else { return "no panel" }
        prepareHUDForClicks(panel)
        guard let rowLocal = verifiedRowPoint(panel) else {
            return "no service row under the HUD to right-click"
        }
        let zones: [(String, NSPoint)] = [
            ("header", NSPoint(x: panel.frame.width / 2, y: panel.frame.height - 12)),
            ("body", NSPoint(x: panel.frame.width / 2, y: panel.frame.height / 2)),
            ("row", rowLocal),
            ("footer", NSPoint(x: panel.frame.width / 2, y: 28)),
        ]
        let holds: [TimeInterval] = [0.10, 0.15, 0.25, 0.60, 1.00]
        for (zone, local) in zones {
            let point = panel.convertToScreen(NSRect(origin: local, size: .zero)).origin
            for hold in holds {
                moveCursorHID(to: point, panel: panel)
                if let problem = pressStaysOpen(named: "\(zone) \(Int(hold * 1000))ms",
                                                at: point, panel: panel, hold: hold) {
                    return problem
                }
            }
        }
        let switched: [(String, NSPoint)] = [
            ("header", NSPoint(x: panel.frame.width / 2, y: panel.frame.height - 12)),
            ("body", NSPoint(x: panel.frame.width / 2, y: panel.frame.height / 2)),
            ("row", rowLocal),
            ("footer", NSPoint(x: panel.frame.width / 2, y: 28)),
        ]
        for (zone, local) in switched {
            let point = panel.convertToScreen(NSRect(origin: local, size: .zero)).origin
            moveCursorHID(to: point, panel: panel)
            if !bringTextEditFront() {
                return "switch: TextEdit was not front for \(zone)"
            }
            if let problem = pressStaysOpen(named: "\(zone) 150ms after TextEdit", at: point, panel: panel, hold: 0.15) {
                return problem
            }
            if !bringTextEditFront() {
                return "switch: TextEdit was not front for the \(zone) long hold"
            }
            if let problem = pressStaysOpen(named: "\(zone) 1000ms after TextEdit", at: point, panel: panel, hold: 1.00) {
                return problem
            }
        }
        return nil
    }

    /// A window point that `providerKey` actually reports as a service row.
    private func verifiedRowPoint(_ panel: HUDPanel) -> NSPoint? {
        var y = panel.frame.height - 56
        while y > 40 {
            let local = NSPoint(x: panel.frame.width / 2, y: y)
            if let key = panel.providerKey(at: local), !key.hasPrefix("group:") {
                return local
            }
            y -= 8
        }
        return nil
    }

    private func pressStaysOpen(named name: String, at screen: NSPoint, panel: HUDPanel, hold: TimeInterval) -> String? {
        let menu = panel.contentView?.menu ?? statusItem?.menu
        var openAfterRelease = false
        var escaped = false
        var reopened = false
        let clear = Date().addingTimeInterval(3)
        while topWindowPID(at: screen) != ProcessInfo.processInfo.processIdentifier, Date() < clear {
            RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.05))
        }
        // menu.popUp does not return while the menu stays open, so release, the stay-open
        // sample, and Escape all have to run from timers inside menu tracking.
        let up = Timer(timeInterval: hold, repeats: false) { _ in
            MainActor.assumeIsolated { self.postHID(.rightMouseUp, at: screen) }
        }
        let check = Timer(timeInterval: hold + 0.25, repeats: false) { _ in
            MainActor.assumeIsolated {
                if HUDPanel.menuIsOpen { openAfterRelease = true }
            }
        }
        let dismiss = Timer(timeInterval: hold + 0.45, repeats: false) { _ in
            MainActor.assumeIsolated {
                self.postKeyHID(KeyChord.escape)
                escaped = true
            }
        }
        let reopen = Timer(timeInterval: hold + 0.8, repeats: false) { _ in
            MainActor.assumeIsolated { reopened = HUDPanel.menuIsOpen }
        }
        // Last resort so a menu that ignored Escape cannot pin the audit inside popUp.
        let unblock = Timer(timeInterval: hold + 1.2, repeats: false) { _ in
            MainActor.assumeIsolated { menu?.cancelTracking() }
        }
        for timer in [up, check, dismiss, reopen, unblock] {
            for mode in [RunLoop.Mode.common, .eventTracking, .modalPanel] {
                RunLoop.current.add(timer, forMode: mode)
            }
        }
        let before = HUDPanel.menuSessions
        postHID(.rightMouseDown, at: screen)
        _ = deliverOne(.rightMouseDown, within: hold + 2.0)
        for timer in [up, check, dismiss, reopen, unblock] { timer.invalidate() }
        if HUDPanel.menuIsOpen { menu?.cancelTracking() }
        discardRightMouse(until: Date().addingTimeInterval(0.1))
        if HUDPanel.menuSessions == before {
            return "\(name) did not open the menu"
        }
        if !openAfterRelease {
            return "\(name) menu did not stay open after release"
        }
        if !escaped || HUDPanel.menuIsOpen || reopened {
            return "\(name) menu did not stay closed after Escape"
        }
        return nil
    }

    /// Clicking outside a standing menu closes it and does not open it again.
    func auditMenuClickAway() -> String? {
        guard let panel else { return "no panel" }
        prepareHUDForClicks(panel)
        let local = NSPoint(x: panel.frame.width / 2, y: panel.frame.height - 12)
        let point = panel.convertToScreen(NSRect(origin: local, size: .zero)).origin
        moveCursorHID(to: point, panel: panel)
        if let problem = pressStaysOpen(named: "click-away setup", at: point, panel: panel, hold: 0.15) {
            return problem
        }
        // pressStaysOpen already dismissed with Escape. Open once more, then click away.
        let menu = panel.contentView?.menu ?? statusItem?.menu
        var stayedOpen = false
        var reopened = false
        let before = HUDPanel.menuSessions
        let up = Timer(timeInterval: 0.15, repeats: false) { _ in
            MainActor.assumeIsolated { self.postHID(.rightMouseUp, at: point) }
        }
        let away = Timer(timeInterval: 0.45, repeats: false) { _ in
            MainActor.assumeIsolated {
                stayedOpen = HUDPanel.menuIsOpen
                let outside = NSPoint(x: panel.frame.minX - 40, y: panel.frame.midY)
                self.postScreenClick(at: outside)
            }
        }
        let reopen = Timer(timeInterval: 0.9, repeats: false) { _ in
            MainActor.assumeIsolated { reopened = HUDPanel.menuIsOpen }
        }
        let unblock = Timer(timeInterval: 1.3, repeats: false) { _ in
            MainActor.assumeIsolated { menu?.cancelTracking() }
        }
        for timer in [up, away, reopen, unblock] {
            for mode in [RunLoop.Mode.common, .eventTracking, .modalPanel] {
                RunLoop.current.add(timer, forMode: mode)
            }
        }
        postHID(.rightMouseDown, at: point)
        _ = deliverOne(.rightMouseDown, within: 2.2)
        for timer in [up, away, reopen, unblock] { timer.invalidate() }
        if HUDPanel.menuIsOpen { menu?.cancelTracking() }
        if HUDPanel.menuSessions == before {
            return "click-away: menu did not open"
        }
        if !stayedOpen {
            return "click-away: menu did not stay open before the outside click"
        }
        if HUDPanel.menuIsOpen || reopened {
            return "click-away did not leave the menu closed"
        }
        return nil
    }

    /// Visible windows that are not the HUD, a menu, or a Phosphor window we meant to show.
    static func strayWindow() -> String? {
        let strays = NSApp.windows.filter { window in
            guard window.isVisible else { return false }
            if window is HUDPanel { return false }
            let id = window.identifier?.rawValue ?? ""
            if id == "PhosphorSettings" || id == "PhosphorPhone" { return false }
            let kind = String(describing: type(of: window))
            if kind.contains("StatusBar") || kind.contains("Menu") || kind.contains("Tooltip") || kind.contains("ToolTip") {
                return false
            }
            return true
        }
        guard !strays.isEmpty else { return nil }
        let desc = strays.map { window in
            let kind = String(describing: type(of: window))
            let title = window.title
            let id = window.identifier?.rawValue ?? ""
            return "\(kind) '\(title)' id=\(id) \(Int(window.frame.width))x\(Int(window.frame.height))"
        }.joined(separator: "; ")
        return "stray window: \(desc)"
    }

    /// Typing several characters into each dialog field has to leave the whole string.
    func auditTypedFields() -> String? {
        let word = "abcdef"
        let cases: [(String, () -> (NSAlert, [NSView]))] = [
            ("github account", {
                let alert = NSAlert()
                alert.messageText = "GitHub"
                alert.addButton(withTitle: "Cancel")
                let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
                alert.accessoryView = field
                return (alert, [field])
            }),
            ("github account with the HUD key", {
                let alert = NSAlert()
                alert.messageText = "GitHub"
                alert.addButton(withTitle: "Cancel")
                let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
                alert.accessoryView = field
                return (alert, [field])
            }),
            ("reset feed", {
                let alert = NSAlert()
                alert.messageText = "Feed"
                alert.addButton(withTitle: "Cancel")
                let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 320, height: 24))
                alert.accessoryView = field
                return (alert, [field])
            }),
            ("thresholds", {
                let alert = NSAlert()
                alert.messageText = "Thresholds"
                alert.addButton(withTitle: "Cancel")
                let box = NSView(frame: NSRect(x: 0, y: 0, width: 280, height: 78))
                let fields = (0..<3).map { i -> NSTextField in
                    let field = NSTextField(frame: NSRect(x: 0, y: CGFloat(52 - i * 26), width: 280, height: 22))
                    box.addSubview(field)
                    return field
                }
                alert.accessoryView = box
                return (alert, fields)
            }),
            ("extra accounts", {
                let alert = NSAlert()
                alert.messageText = "Extra accounts"
                alert.addButton(withTitle: "Save")
                alert.addButton(withTitle: "Cancel")
                let text = NSTextView(frame: NSRect(x: 0, y: 0, width: 420, height: 140))
                text.string = "{\n  \"profiles\": []\n}\n"
                let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 420, height: 140))
                scroll.documentView = text
                alert.accessoryView = scroll
                Connect.armCancelDefault(alert)
                return (alert, [text])
            }),
        ]
        func value(_ view: NSView) -> String {
            (view as? NSTextField)?.stringValue ?? (view as? NSTextView)?.string ?? ""
        }
        for (name, make) in cases {
            let (alert, fields) = make()
            var note: String?
            DispatchQueue.main.async {
                DispatchQueue.main.async {
                    let window = alert.window
                    // The alert puts the default button back in front after show. Typing
                    // has to land in the field anyway, without a click on it.
                    if let button = alert.buttons.first {
                        window.makeFirstResponder(button)
                    }
                    // CI saw the HUD panel keep key while the dialog was modal.
                    if name.hasSuffix("HUD key") { self.panel?.makeKey() }
                    // Type immediately. The MacBook failure was the first key after the dialog opened.
                    self.typeLetters(word)
                    let got = fields.map(value).joined(separator: "|")
                    let first = fields.first.map(value) ?? ""
                    if first != word && !(fields.first is NSTextView && first.contains(word)) {
                        let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "none"
                        let responder = window.firstResponder.map { String(describing: type(of: $0)) } ?? "none"
                        note = "\(name) kept '\(got)' (front=\(front) active=\(NSApp.isActive) key=\(window.isKeyWindow) responder=\(responder) keyWindow=\(NSApp.keyWindow.map { String(describing: type(of: $0)) } ?? "nil"))"
                    }
                    if Connect.clickEscape(in: window) == false {
                        NSApp.stopModal(withCode: .cancel)
                    }
                }
            }
            _ = Connect.run(alert)
            if let note { return note }
            if alert.window.isVisible {
                NSApp.stopModal(withCode: .cancel)
                alert.window.orderOut(nil)
                return "\(name) stayed open after Escape"
            }
        }
        return nil
    }

    /// The first key after a dialog opens must compose with Korean 2-Set, including Extra accounts.
    /// A missing input source is a failure, not a skip.
    func auditKoreanFirstKey() -> String? {
        guard let source = koreanInputSource() else {
            return "Korean 2-Set is not installed"
        }
        TISEnableInputSource(source)
        let previous = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue()
        TISSelectInputSource(source)
        defer {
            if let previous { TISSelectInputSource(previous) }
        }
        if let problem = koreanType(intoTextView: false) { return problem }
        return koreanType(intoTextView: true)
    }

    private func koreanType(intoTextView: Bool) -> String? {
        let alert = NSAlert()
        alert.messageText = intoTextView ? "Korean accounts" : "Korean"
        alert.addButton(withTitle: "Cancel")
        let field: NSView
        if intoTextView {
            let text = NSTextView(frame: NSRect(x: 0, y: 0, width: 320, height: 80))
            text.string = ""
            let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 320, height: 80))
            scroll.documentView = text
            alert.accessoryView = scroll
            field = text
        } else {
            let line = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
            alert.accessoryView = line
            field = line
        }
        var note: String?
        DispatchQueue.main.async {
            DispatchQueue.main.async {
                let window = alert.window
                // Focus the dialog and the field before the key, the same order a user gets
                // after Connect.run. Then post a HID key and let the run loop deliver it.
                // sendEvent would hand the key straight to the window and skip the input method.
                if window.canBecomeKey { window.makeKeyAndOrderFront(nil) }
                window.makeFirstResponder(field)
                (window.firstResponder as? NSTextView)?.inputContext?.activate()
                let sourceID = Self.inputSourceID(TISCopyCurrentKeyboardInputSource()?.takeRetainedValue())
                let layoutID = Self.inputSourceID(TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue())
                let stamped = Self.hidKeyCharacters(0)
                var arrived = "none"
                let probe = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
                    arrived = event.characters ?? ""
                    return event
                }
                self.typeLettersThroughInputMethod("a")
                if let probe { NSEvent.removeMonitor(probe) }
                let editor = window.firstResponder as? NSTextView
                let got = (field as? NSTextField)?.stringValue ?? (field as? NSTextView)?.string ?? ""
                let marked = editor?.hasMarkedText() == true
                let markedText = editor?.string ?? ""
                print("korean evidence source=\(sourceID) layout=\(layoutID) hidChars=\(stamped) arrived=\(arrived) field=\(got) marked=\(marked ? 1 : 0)")
                fflush(stdout)
                if got == "a" || markedText == "a" || (got.isEmpty && !marked) {
                    note = "Korean first key stayed Latin or empty ('\(got)' marked=\(marked ? 1 : 0) hid=\(stamped) arrived=\(arrived) source=\(sourceID))"
                }
                if Connect.clickEscape(in: window) == false {
                    NSApp.stopModal(withCode: .cancel)
                }
            }
        }
        _ = Connect.run(alert)
        return note
    }

    /// HID keys, delivered by the run loop. Does not call sendEvent.
    private func typeLettersThroughInputMethod(_ text: String) {
        let codes: [Character: CGKeyCode] = ["a": 0, "b": 11, "c": 8, "d": 2, "e": 14, "f": 3]
        for character in text {
            guard let code = codes[character] else { continue }
            postKeyHID(code)
            let until = Date().addingTimeInterval(0.12)
            while Date() < until {
                RunLoop.current.run(mode: .modalPanel, before: Date().addingTimeInterval(0.02))
            }
        }
    }

    private static func hidKeyCharacters(_ code: CGKeyCode) -> String {
        let source = CGEventSource(stateID: .hidSystemState)
        guard let event = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: true) else { return "" }
        var length = 0
        var chars = [UniChar](repeating: 0, count: 8)
        event.keyboardGetUnicodeString(maxStringLength: 8, actualStringLength: &length, unicodeString: &chars)
        return String(utf16CodeUnits: chars, count: length)
    }

    private static func inputSourceID(_ source: TISInputSource?) -> String {
        guard let source,
              let raw = TISGetInputSourceProperty(source, kTISPropertyInputSourceID) else { return "none" }
        return Unmanaged<CFString>.fromOpaque(raw).takeUnretainedValue() as String
    }

    private func koreanInputSource() -> TISInputSource? {
        let criteria = [kTISPropertyInputSourceID as String: "com.apple.inputmethod.Korean.2SetKorean"] as CFDictionary
        let list = TISCreateInputSourceList(criteria, true)?.takeRetainedValue() as? [TISInputSource]
        return list?.first
    }

    /// Header drags, including ones that do not move the window. A stack overflow fails the process.
    func auditHeaderDragStress() -> String? {
        guard let panel else { return "no panel" }
        prepareHUDForClicks(panel)
        print("DRAG STRESS start")
        fflush(stdout)
        let header = NSPoint(x: panel.frame.midX, y: panel.frame.maxY - 16)
        for index in 0..<160 {
            let end: NSPoint
            let steps: Int
            if index % 3 == 0 {
                end = header
                steps = 0
            } else if index % 3 == 1 {
                end = NSPoint(x: header.x + 6, y: header.y)
                steps = 1
            } else {
                end = NSPoint(x: header.x + 36, y: header.y - 8)
                steps = 3
            }
            hidDrag(from: header, to: end, steps: steps)
        }
        let body = NSPoint(x: panel.frame.midX, y: panel.frame.midY)
        for _ in 0..<40 {
            hidDrag(from: body, to: body, steps: 0)
        }
        if let screen = panel.screen ?? NSScreen.main {
            let vis = screen.visibleFrame
            panel.place(NSRect(x: vis.midX - 165, y: vis.midY - 140, width: 330, height: 280), reason: "after-drag-stress")
        }
        print("DRAG STRESS done")
        fflush(stdout)
        return nil
    }

    private func typeLetters(_ text: String) {
        let codes: [Character: CGKeyCode] = ["a": 0, "b": 11, "c": 8, "d": 2, "e": 14, "f": 3]
        for character in text {
            guard let code = codes[character] else { continue }
            postKeyHID(code)
            _ = deliverMouse(until: Date().addingTimeInterval(0.04), matching: [.keyDown, .keyUp])
        }
    }

    private func postKeyHID(_ code: CGKeyCode) {
        let source = CGEventSource(stateID: .hidSystemState)
        source?.localEventsSuppressionInterval = 0
        guard let down = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: false) else { return }
        down.flags = []
        up.flags = []
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
    }

    private func hidDrag(from start: NSPoint, to end: NSPoint, steps: Int) {
        // The whole gesture is queued before it is delivered. The drag loop waits until mouse-up.
        postHID(.leftMouseDown, at: start, button: .left)
        if steps > 0 {
            for step in 1...steps {
                let t = CGFloat(step) / CGFloat(steps)
                let point = NSPoint(x: start.x + (end.x - start.x) * t, y: start.y + (end.y - start.y) * t)
                postHID(.leftMouseDragged, at: point, button: .left)
            }
        }
        postHID(.leftMouseUp, at: end, button: .left)
        _ = deliverMouse(until: Date().addingTimeInterval(0.08),
                         matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp])
    }

    /// Every dialog and Settings must stay a menu-bar app, including after Return or Escape.
    func auditDockWhileOpen() -> String? {
        pump(0.4)
        DockWatch.sample("after dialogs")
        return DockWatch.problem
    }

    private func prepareHUDForClicks(_ panel: HUDPanel) {
        if HUDPanel.userHidden || !panel.isVisible { revealPanel() }
        DockModel.shared.edge = nil
        DockModel.shared.open = false
        if !prefs.collapse.expanded { CollapseInput.send(.doubleClick) }
    }

    /// TextEdit stays in front. The click itself must not be a direct view call.
    private func frontOtherApp() {
        if #available(macOS 14, *) { NSApp.deactivate() }
        NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.TextEdit").first?
            .activate(options: [.activateIgnoringOtherApps])
        pump(0.12)
    }

    /// A hardware-style right-click: the cursor moves, the button stays down, then it comes up.
    /// The menu has to open before this returns from the mouse-down, which is during the press.
    private func hidRightClick(named name: String, panel: HUDPanel, hold: TimeInterval, readAX: Bool = false, move: Bool = true) -> String? {
        let local = NSPoint(x: panel.frame.width / 2, y: max(36, panel.frame.height * 0.35))
        let point = panel.convertToScreen(NSRect(origin: local, size: .zero)).origin
        return hidRightClick(at: point, named: name, panel: panel, hold: hold, readAX: readAX, move: move)
    }

    private func hidRightClick(at point: NSPoint, named name: String, panel: HUDPanel, hold: TimeInterval, readAX: Bool = false, move: Bool = true) -> String? {
        let menu = panel.contentView?.menu ?? statusItem?.menu
        let before = HUDPanel.menuSessions
        let snap = MenuTrackProbe()
        if move { moveCursorHID(to: point, panel: panel) }
        // Arm the cancel only after the pointer is in place. A timer that fires during
        // the move leaves the menu tracking with nothing to close it.
        let cancel = Timer(timeInterval: max(0.25, hold), repeats: true) { _ in
            MainActor.assumeIsolated { (HUDPanel.trackingMenu ?? menu)?.cancelTracking() }
        }
        let axTimer = Timer(timeInterval: 0.05, repeats: false) { _ in
            MainActor.assumeIsolated {
                guard readAX else { return }
                let ax = self.axMenuSnapshot()
                snap.axMenus = ax.menus
                snap.axItems = ax.items
                snap.sawMenuTitle = ax.sawMenuTitle
                snap.ran = true
            }
        }
        for mode in [RunLoop.Mode.common, .eventTracking, .modalPanel] {
            RunLoop.current.add(cancel, forMode: mode)
            RunLoop.current.add(axTimer, forMode: mode)
        }
        postHID(.rightMouseDown, at: point)
        let delivered = deliverOne(.rightMouseDown, within: 0.6)
        let during = HUDPanel.menuSessions > before
        postHID(.rightMouseUp, at: point)
        _ = deliverMouse(until: Date().addingTimeInterval(0.08), matching: [.rightMouseUp, .rightMouseDown])
        cancel.invalidate()
        axTimer.invalidate()
        menu?.cancelTracking()
        if !delivered {
            return "\(name) HID right-click was not delivered"
        }
        if !during {
            return "\(name) did not open the menu during the press active=\(NSApp.isActive ? 1 : 0) front=\(NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "none")"
        }
        if readAX && (!snap.ran || snap.axMenus < 1 || snap.axItems < 8 || !snap.sawMenuTitle) {
            return "\(name) menu missing from the accessibility tree (menus=\(snap.axMenus) items=\(snap.axItems) ran=\(snap.ran ? 1 : 0))"
        }
        return nil
    }

    private func moveCursorHID(to screen: NSPoint, panel: HUDPanel) {
        let start = NSPoint(x: panel.frame.minX - 90, y: panel.frame.midY)
        for step in 0...6 {
            let t = CGFloat(step) / 6
            let point = NSPoint(x: start.x + (screen.x - start.x) * t, y: start.y + (screen.y - start.y) * t)
            postHID(.mouseMoved, at: point, button: .left)
        }
        _ = deliverMouse(until: Date().addingTimeInterval(0.15), matching: [.mouseMoved, .mouseEntered, .mouseExited])
    }

    private func postHID(_ type: CGEventType, at screen: NSPoint, button: CGMouseButton = .right) {
        let source = CGEventSource(stateID: .hidSystemState)
        source?.localEventsSuppressionInterval = 0
        guard let event = CGEvent(mouseEventSource: source, mouseType: type,
                                  mouseCursorPosition: cgPoint(from: screen), mouseButton: button) else { return }
        event.post(tap: .cghidEventTap)
    }

    private func cgPoint(from screen: NSPoint) -> CGPoint {
        let primary = NSScreen.screens.first { $0.frame.origin == .zero }?.frame.height
            ?? NSScreen.main?.frame.height
            ?? screen.y
        return CGPoint(x: screen.x, y: primary - screen.y)
    }

    private func deliverOne(_ type: NSEvent.EventType, within: TimeInterval) -> Bool {
        let limit = Date().addingTimeInterval(within)
        while Date() < limit {
            let mask: NSEvent.EventTypeMask = [.rightMouseDown, .rightMouseUp, .mouseMoved]
            guard let event = NSApp.nextEvent(matching: mask,
                                              until: Date().addingTimeInterval(0.05),
                                              inMode: .default, dequeue: true) else { continue }
            NSApp.sendEvent(event)
            if event.type == type { return true }
        }
        return false
    }

    /// Drop queued right-button events. Sending them opens or dismisses a menu.
    private func discardRightMouse(until limit: Date) {
        let mask: NSEvent.EventTypeMask = [.rightMouseDown, .rightMouseUp, .rightMouseDragged]
        while Date() < limit {
            guard NSApp.nextEvent(matching: mask, until: Date().addingTimeInterval(0.02),
                                 inMode: .default, dequeue: true) != nil else { continue }
        }
    }

    private func deliverMouse(until limit: Date, matching mask: NSEvent.EventTypeMask) -> Int {
        var count = 0
        while Date() < limit {
            guard let event = NSApp.nextEvent(matching: mask, until: Date().addingTimeInterval(0.03),
                                              inMode: .default, dequeue: true) else { continue }
            NSApp.sendEvent(event)
            count += 1
        }
        return count
    }

    /// Right-click, Show, and Hide must leave Phosphor as a menu-bar app. A Dock icon means the policy left accessory.
    func auditNoDockIcon() -> String? {
        func dock(_ when: String) -> String? {
            let policy = NSApp.activationPolicy()
            if policy == .accessory { return nil }
            let name: String
            switch policy {
            case .regular: name = "regular"
            case .prohibited: name = "prohibited"
            @unknown default: name = "other"
            }
            return "Dock icon is showing after \(when) (policy \(name))"
        }
        if let problem = dock("right-click") { return problem }
        revealFromHotKey()
        if let problem = dock("Cmd-Shift-M") { return problem }
        hidePanel()
        if let problem = dock("Hide") { return problem }
        revealPanel()
        if let panel, HUDPanel.userHidden || !panel.isVisible { return "Show left the HUD hidden" }
        return dock("Show")
    }

    /// Reset on a panel taller than the screen must keep the header and footer reachable by scrolling.
    func auditResetScrolls() -> String? {
        guard ProcessInfo.processInfo.environment["PHOSPHOR_AUDIT_TALL"] == "1" else {
            return "tall content was not enabled"
        }
        guard let panel else { return "no panel" }
        if HUDPanel.userHidden || !panel.isVisible { revealPanel() }
        DockModel.shared.edge = nil
        DockModel.shared.open = false
        if !prefs.collapse.expanded { CollapseInput.send(.doubleClick) }
        pump(0.6)
        resetWindowSize()
        pump(0.8)
        let screenH = (panel.screen ?? NSScreen.main)?.visibleFrame.height ?? panel.frame.height
        let scrolls = scrollViews(in: panel.contentView)
        let nearScreen = panel.frame.height > screenH - 80
        if scrolls.isEmpty {
            return "reset grew to \(Int(panel.frame.height)) and does not scroll (screen \(Int(screenH)) near=\(nearScreen ? 1 : 0))"
        }
        guard let scroll = scrolls.first else { return "reset has no scroll view" }
        let before = scroll.documentVisibleRect.origin.y
        guard let wheel = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1,
                                  wheel1: -400, wheel2: 0, wheel3: 0),
              let event = NSEvent(cgEvent: wheel) else { return "could not make a scroll wheel event" }
        scroll.scrollWheel(with: event)
        let host = (panel.contentView as? HUDChrome)?.host
        host?.scrollWheel(with: event)
        if abs(scroll.documentVisibleRect.origin.y - before) < 1 {
            return "reset window does not scroll with the wheel (height \(Int(panel.frame.height)))"
        }
        return nil
    }

    private func scrollViews(in view: NSView?) -> [NSScrollView] {
        guard let view else { return [] }
        var found: [NSScrollView] = []
        if let scroll = view as? NSScrollView { found.append(scroll) }
        for sub in view.subviews { found.append(contentsOf: scrollViews(in: sub)) }
        return found
    }

    /// Reading windows while the HUD is hidden must leave it hidden and leave the note up.
    func auditAXWhileHidden() -> String? {
        guard let panel else { return "no panel" }
        UserDefaults.standard.set(true, forKey: HideHint.shownKey)
        if !panel.isVisible { revealPanel() }
        hidePanel()
        HideHint.present()
        applicationDidBecomeActive(Notification(name: NSApplication.didBecomeActiveNotification))
        let walked = walkAccessibilityTree()
        pump(1.0)
        if panel.isVisible { return "AX tree walk showed the hidden HUD (\(walked))" }
        if !HideHint.isShowing { return "AX tree walk closed the hide hint (\(walked))" }
        revealPanel()
        if !panel.isVisible { return "Show left the HUD hidden after the AX query" }
        if HideHint.isShowing { return "Show left the hide hint up after the AX query" }
        return nil
    }

    /// Idle with the HUD on screen. A hidden panel is not this measurement.
    func auditIdleCPU() -> String? {
        guard let panel else { return "no panel" }
        UserDefaults.standard.set(true, forKey: HideHint.shownKey)
        HideHint.dismiss()
        if HUDPanel.userHidden || !panel.isVisible { revealPanel() }
        HUDPresence.shared.shown = true
        pump(0.4)
        if let host = panel.contentView {
            let busy = visualEffects(in: host).filter { $0.state == .active || $0.blendingMode == .behindWindow }
            if !busy.isEmpty {
                return "HUD backdrop keeps redrawing while idle (\(busy.count) effect views)"
            }
        }
        let builds = UsageLogs.chartBuilds
        let start = processCPUSeconds()
        let wall = Date()
        pump(1.5)
        let used = processCPUSeconds() - start
        let elapsed = Date().timeIntervalSince(wall)
        if UsageLogs.chartBuilds > builds + 1 {
            return "usage stats were rebuilt while the HUD was idle"
        }
        if start < 0 || used < 0 { return "could not sample process CPU" }
        let ratio = elapsed > 0 ? used / elapsed : 1
        print(String(format: "visible idle CPU %.2f%%", ratio * 100))
        fflush(stdout)
        if ratio > 0.01 {
            return String(format: "visible idle CPU %.1f%%", ratio * 100)
        }
        return nil
    }

    private func visualEffects(in view: NSView) -> [NSVisualEffectView] {
        var found: [NSVisualEffectView] = []
        if let effect = view as? NSVisualEffectView { found.append(effect) }
        for sub in view.subviews { found.append(contentsOf: visualEffects(in: sub)) }
        return found
    }

    /// The menu and Settings read one sound setting.
    func auditSharedSound() -> String? {
        let before = store.alertSettings.soundEnabled
        var next = store.alertSettings
        next.soundEnabled = !before
        store.alertSettings = next
        let live = store.alertSettings.soundEnabled
        let disk = (try? Data(contentsOf: UsageStore.alertSettingsFile)).map(AlertSettings.decode)?.soundEnabled
        next.soundEnabled = before
        store.alertSettings = next
        if live == before { return "the sound setting did not change" }
        if disk != !before { return "Settings would still show the old sound checkbox" }
        return nil
    }

    /// Every Connect dialog icon is a drawable logo or monogram, and the bundle has an app icon.
    func auditDialogIcons() -> String? {
        let ids = ["claude", "codex", "gemini", "cursor", "copilot", "grok", "deepseek", "no-such-provider"]
        for id in ids {
            let alert = NSAlert()
            alert.messageText = id
            alert.icon = ServiceIcon.mark(id)
            guard let image = alert.icon else { return "\(id) dialog has no icon" }
            if image === NSApp.applicationIconImage { return "\(id) dialog uses the blank app icon" }
            if let named = NSImage(named: NSImage.applicationIconName), image === named {
                return "\(id) dialog uses the blank app icon"
            }
            if let problem = iconDraws(image, name: id) { return problem }
        }
        guard let iconURL = Bundle.main.url(forResource: "AppIcon", withExtension: "icns") else {
            return "the app bundle has no AppIcon.icns"
        }
        let iconFile = Bundle.main.object(forInfoDictionaryKey: "CFBundleIconFile") as? String ?? ""
        if iconFile != "AppIcon" && iconFile != "AppIcon.icns" {
            return "CFBundleIconFile is \(iconFile.isEmpty ? "missing" : iconFile)"
        }
        if (try? Data(contentsOf: iconURL).count) ?? 0 < 1000 {
            return "AppIcon.icns is empty"
        }
        return nil
    }

    func auditBranding() -> String? {
        let want = "Φ · Phosphor · \(Phosphor.version)"
        if Phosphor.identity != want { return "menu title is \(Phosphor.identity), want \(want)" }
        let commit = Bundle.main.object(forInfoDictionaryKey: "PhosphorCommit") as? String ?? ""
        if commit.count < 7 || commit.contains(where: { !$0.isHexDigit }) {
            return "PhosphorCommit is missing from the app"
        }
        if let expected = ProcessInfo.processInfo.environment["PHOSPHOR_BRANCH_SHA"]?
            .trimmingCharacters(in: .whitespacesAndNewlines), !expected.isEmpty {
            let want = String(expected.prefix(12)).lowercased()
            if commit.lowercased() != want {
                return "PhosphorCommit is \(commit), branch head is \(want)"
            }
        }
        print("build commit \(commit)")
        fflush(stdout)
        return nil
    }

    private func iconDraws(_ image: NSImage, name: String) -> String? {
        let rep = image.representations.compactMap { $0 as? NSBitmapImageRep }
            .first { $0.pixelsWide == 64 && $0.pixelsHigh == 64 }
        guard let rep else {
            return "\(name) dialog icon is not a 64-point bitmap, so the alert shows an empty placeholder"
        }
        let step = 8
        var ink = 0
        var y = 0
        while y < rep.pixelsHigh {
            var x = 0
            while x < rep.pixelsWide {
                if let color = rep.colorAt(x: x, y: y), color.alphaComponent > 0.2 { ink += 1 }
                x += step
            }
            y += step
        }
        if ink == 0 { return "\(name) dialog icon bitmap is blank" }
        return nil
    }

    /// A right-click on the HUD background. The window does not have to be key already.
    private func openHUDContextMenu(_ event: NSEvent) -> Bool {
        guard let panel, panel.isVisible, !HUDPanel.userHidden, NSApp.modalWindow == nil else { return false }
        let local: NSPoint
        if event.window === panel {
            local = event.locationInWindow
        } else {
            let screen = event.window.map {
                $0.convertToScreen(NSRect(origin: event.locationInWindow, size: .zero)).origin
            } ?? NSEvent.mouseLocation
            guard panel.frame.insetBy(dx: -2, dy: -2).contains(screen) else { return false }
            local = panel.convertPoint(fromScreen: screen)
        }
        // Every HUD right-click, including a provider row, uses this one NSMenu.
        // menuNeedsUpdate adds Hide / Connect for the row under lastRightClick.
        panel.lastRightClick = local
        guard let view = panel.contentView, let menu = view.menu ?? statusItem?.menu else { return false }
        // A click that arrives while a menu is already up closes that menu and opens this one.
        if menuTracking {
            menu.cancelTracking()
            menuTracking = false
        }
        menuTracking = true
        defer { menuTracking = false }
        // Stay a menu-bar app. Activate before the menu so submenu hover works, then show
        // a standing popup. popUp is not press-drag-release, so a 100 ms click and a 1 s
        // hold both leave the menu open after the button comes up.
        keepMenuBar()
        activateBeforeMenu()
        if NSApp.isActive, !panel.isKeyWindow { panel.makeKey() }
        HUDTips.dismiss()
        menu.update()
        let point = view.convert(local, from: nil)
        let started = Date()
        // Swallow the release of this click so a standing popup is not dismissed by the
        // same press that opened it. Later clicks still reach the menu.
        var swallowedOpeningRelease = false
        let releaseMonitor = NSEvent.addLocalMonitorForEvents(matching: .rightMouseUp) { event in
            if !swallowedOpeningRelease {
                swallowedOpeningRelease = true
                return nil
            }
            return event
        }
        // One popup. Escape, a click outside, or choosing an item all end here.
        // Showing the menu again after that close would undo the user's dismiss.
        menu.popUp(positioning: nil, at: point, in: view)
        if let releaseMonitor { NSEvent.removeMonitor(releaseMonitor) }
        if DialogAudit.enabled {
            print(String(format: "menu pop %.2fs standing=1 chose=%d swallowed=%d",
                         Date().timeIntervalSince(started), menuChoseItem ? 1 : 0,
                         swallowedOpeningRelease ? 1 : 0))
        }
        discardQueuedRightMouseUp()
        menuChoseItem = false
        panel.lastRightClick = nil
        return true
    }

    /// Right after a switch from another app NSApp.isActive can still read true, so the
    /// frontmost app decides too. Wait for the activation notification and handle it here, then
    /// put back the input that arrived meanwhile, such as the release of a short click.
    private static let userInput: NSEvent.EventTypeMask = [
        .leftMouseDown, .leftMouseUp, .leftMouseDragged, .rightMouseDown, .rightMouseUp, .rightMouseDragged,
        .otherMouseDown, .otherMouseUp, .otherMouseDragged, .mouseMoved, .scrollWheel, .keyDown, .keyUp, .flagsChanged,
    ]

    private func activateBeforeMenu() {
        let me = ProcessInfo.processInfo.processIdentifier
        guard !NSApp.isActive || NSWorkspace.shared.frontmostApplication?.processIdentifier != me else { return }
        NSApp.activate(ignoringOtherApps: true)
        let until = Date().addingTimeInterval(0.15)
        var held: [NSEvent] = []
        while held.count < 64,
              let next = NSApp.nextEvent(matching: .any, until: until, inMode: .eventTracking, dequeue: true) {
            if next.type.rawValue == 21 || (next.type == .appKitDefined && next.subtype == .applicationActivated) {
                NSApp.sendEvent(next)
                break
            }
            // Window and app notifications belong to activation. Queued for the menu, they close it.
            guard NSEvent.EventTypeMask(rawValue: 1 << next.type.rawValue).isSubset(of: Self.userInput) else {
                NSApp.sendEvent(next)
                continue
            }
            held.append(next)
        }
        for event in held.reversed() { NSApp.postEvent(event, atStart: true) }
    }

    /// Drop mouse-ups that are already queued. Waiting would let a cancel timer fire first.
    private func discardQueuedRightMouseUp() {
        let mask: NSEvent.EventTypeMask = [.rightMouseUp]
        let until = Date().addingTimeInterval(0.01)
        var dropped = 0
        while dropped < 8, NSApp.nextEvent(matching: mask, until: until, inMode: .default, dequeue: true) != nil {
            dropped += 1
        }
    }

    /// Phosphor is a menu-bar app. A Dock icon means the policy left accessory.
    private func keepMenuBar() {
        if NSApp.activationPolicy() != .accessory {
            NSApp.setActivationPolicy(.accessory)
        }
    }

    private func postRightClick(at point: NSPoint) {
        warpMouse(point)
        let primary = NSScreen.screens.first { $0.frame.origin == .zero }?.frame.height
            ?? NSScreen.main?.frame.height
            ?? point.y
        let cg = CGPoint(x: point.x, y: primary - point.y)
        let source = CGEventSource(stateID: .combinedSessionState)
        source?.localEventsSuppressionInterval = 0
        for type in [CGEventType.rightMouseDown, CGEventType.rightMouseUp] {
            guard let event = CGEvent(mouseEventSource: source, mouseType: type,
                                      mouseCursorPosition: cg, mouseButton: .right) else { continue }
            event.post(tap: .cgSessionEventTap)
        }
    }

    /// Session tap only. postToPid skips the window server, so it cannot see a swallowed first click.
    private func postSessionRightClick(at point: NSPoint) {
        warpMouse(point)
        let primary = NSScreen.screens.first { $0.frame.origin == .zero }?.frame.height
            ?? NSScreen.main?.frame.height
            ?? point.y
        let cg = CGPoint(x: point.x, y: primary - point.y)
        let source = CGEventSource(stateID: .combinedSessionState)
        source?.localEventsSuppressionInterval = 0
        for type in [CGEventType.rightMouseDown, CGEventType.rightMouseUp] {
            guard let event = CGEvent(mouseEventSource: source, mouseType: type,
                                      mouseCursorPosition: cg, mouseButton: .right) else { continue }
            event.post(tap: .cgSessionEventTap)
        }
    }

    /// VoiceOver-style walk: AXChildren, AXRole, and AXTitle on every element.
    private func walkAccessibilityTree() -> String {
        let app = AXUIElementCreateApplication(ProcessInfo.processInfo.processIdentifier)
        var stack: [AXUIElement] = [app]
        var seen = 0
        let attrs = [kAXRoleAttribute, kAXTitleAttribute, kAXChildrenAttribute] as [String]
        while !stack.isEmpty && seen < 500 {
            let element = stack.removeLast()
            seen += 1
            for attr in attrs {
                var value: CFTypeRef?
                AXUIElementCopyAttributeValue(element, attr as CFString, &value)
                if attr == kAXChildrenAttribute as String, let children = value as? [AXUIElement] {
                    stack.append(contentsOf: children)
                }
            }
        }
        return "elements=\(seen)"
    }

    private func drainRightClicks(until limit: Date) -> String {
        var seen: [String] = []
        while Date() < limit {
            let slice = Date().addingTimeInterval(0.05)
            guard let event = NSApp.nextEvent(matching: [.rightMouseDown, .rightMouseUp],
                                              until: slice, inMode: .default, dequeue: true) else { continue }
            seen.append("\(event.type.rawValue)@\(event.window?.windowNumber ?? -1)")
            NSApp.sendEvent(event)
        }
        return seen.joined(separator: ",")
    }

    private func processCPUSeconds() -> Double {
        var usage = rusage()
        guard getrusage(RUSAGE_SELF, &usage) == 0 else { return -1 }
        let user = Double(usage.ru_utime.tv_sec) + Double(usage.ru_utime.tv_usec) / 1_000_000
        let system = Double(usage.ru_stime.tv_sec) + Double(usage.ru_stime.tv_usec) / 1_000_000
        return user + system
    }

    /// Idle means no dock timer and no hover timer. Those run only while docked or while the pointer moves.
    func auditIdleTimers() -> String? {
        if DockModel.shared.edge == nil, dockPoll != nil {
            return "dock poll is running while the panel is not docked"
        }
        if hoverPoll != nil {
            return "a hover timer is running while the pointer is still"
        }
        return nil
    }

    /// A closed dialog must not leave a window on screen.
    func auditNoLeftoverWindow() -> String? {
        let stray = NSApp.windows.filter { window in
            guard window.isVisible else { return false }
            if window is HUDPanel || window.identifier?.rawValue == HideHint.windowID { return false }
            let id = window.identifier?.rawValue ?? ""
            if id == "PhosphorSettings" || id == "PhosphorPhone" { return false }
            let kind = String(describing: type(of: window))
            if kind.contains("StatusBar") { return false }
            return true
        }
        guard stray.isEmpty else {
            let names = stray.map { "\($0.windowNumber):\($0.title)" }.joined(separator: ", ")
            return "a dialog window is still visible (\(names))"
        }
        return nil
    }

    /// Dismissed means invisible and gone from the window list. orderOut alone left a zombie alert.
    private func hideHintStuck(_ route: String) -> String? {
        if HideHint.isShowing || HideHint.isListed { return "\(route) left the hide hint up" }
        return nil
    }

    /// Command-Shift-M is a system hotkey, so it shows the HUD while another app is front.
    func auditShowHotKey() -> String? {
        guard let panel else { return "no panel" }
        guard ShowHotKey.shared.isInstalled else { return "Command-Shift-M is not registered with the system" }
        UserDefaults.standard.set(true, forKey: HideHint.shownKey)
        HideHint.dismiss()
        panel.orderOut(nil)
        if panel.isVisible { return "Hide left the panel visible" }
        if !ShowHotKey.shared.isInstalled { return "Command-Shift-M was unregistered when the HUD hid" }
        NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/TextEdit.app"))
        let deadline = Date().addingTimeInterval(4)
        while Date() < deadline {
            let frontNow = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
            if frontNow == "com.apple.TextEdit", !NSApp.isActive { break }
            RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.05))
        }
        let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "unknown"
        if front != "com.apple.TextEdit" { return "TextEdit did not become front (\(front))" }
        HideHint.present()
        pump(0.3)
        guard let ok = HideHint.okPoint else { return "hide hint has no OK button" }
        let prepared = HideHint.prepareClick()
        postScreenClick(at: ok)
        let seen = drainPostedClicks(until: Date().addingTimeInterval(NSEvent.doubleClickInterval + 0.5))
        if HideHint.isShowing || HideHint.isListed {
            return "OK left the hide hint up while \(front) was front \(prepared) events=[\(seen)]"
        }
        HideHint.present()
        postKeyChord(key: KeyChord.escape, flags: [])
        let keys = drainPostedClicks(until: Date().addingTimeInterval(0.6))
        if HideHint.isShowing || HideHint.isListed {
            return "Escape left the hide hint up while \(front) was front events=[\(keys)]"
        }
        // Carbon does not deliver a session-posted Command-Shift-M, so this chord is not a CI check.
        // RegisterEventHotKey status=0 and installed=1, above, are the CI check.
        print("MANUAL show hotkey: Carbon does not deliver a session-posted Command-Shift-M. CI checks RegisterEventHotKey status=0 installed=1. On a MacBook, with TextEdit frontmost and Caps Lock on, press Command-Shift-M. The HUD must show and the hide note must close.")
        fflush(stdout)
        NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.TextEdit").first?.terminate()
        HideHint.dismiss()
        NSApp.setActivationPolicy(.accessory)
        NSApp.activate(ignoringOtherApps: true)
        return nil
    }

    private func postKeyChord(key: CGKeyCode, flags: CGEventFlags) {
        let source = CGEventSource(stateID: .combinedSessionState)
        source?.localEventsSuppressionInterval = 0
        guard let down = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: false) else { return }
        down.flags = flags
        up.flags = flags
        // A session tap delivers the key to whichever app is front. Escape must still
        // reach this process while TextEdit is front, without treating activation as a Show.
        let pid = ProcessInfo.processInfo.processIdentifier
        down.postToPid(pid)
        up.postToPid(pid)
    }

    private func postShowChord(extra: CGEventFlags = []) {
        let flags: CGEventFlags = [.maskCommand, .maskShift]
        postKeyChord(key: KeyChord.m, flags: flags.union(extra))
    }

    /// One left click, posted to the session tap. Quartz is top-left; AppKit is bottom-left.
    private func postScreenClick(at point: NSPoint) {
        warpMouse(point)
        for event in headerDoubleClickEvents(at: point).prefix(2) {
            event.post(tap: .cgSessionEventTap)
        }
    }

    /// A double-click that does not move the window must not make the next wall drop tuck.
    func auditStaleDoubleClickThenWall() -> String? {
        guard let panel else { return "no panel" }
        guard let screen = panel.screen ?? NSScreen.main else { return "no screen" }
        let vis = screen.visibleFrame
        let size = NSSize(width: min(320, vis.width * 0.35), height: min(280, vis.height * 0.35))
        if !prefs.collapse.expanded { CollapseInput.send(.doubleClick) }
        panel.place(NSRect(x: vis.midX - size.width / 2, y: vis.midY - size.height / 2, width: size.width, height: size.height),
                    reason: "audit-stale")
        // A double-click that collapses is undone, so the window is open again before the drop.
        CollapseInput.send(.doubleClick)
        if !prefs.collapse.expanded { CollapseInput.send(.doubleClick) }
        for (name, x) in [("right", vis.maxX - size.width), ("left", vis.minX)] {
            DockModel.shared.edge = nil
            DockModel.shared.explicitHide = false
            panel.dockEdge = nil
            var peek = prefs.collapse
            peek.expanded = true
            peek.hoverPeek = true
            peek.armed = true
            prefs.collapse = peek
            let drop = NSPoint(x: x, y: vis.midY - size.height / 2)
            panel.finishDrag(at: drop, size: size, pointer: NSPoint(x: drop.x + size.width / 2, y: drop.y + 20))
            warpMouse(NSPoint(x: vis.midX, y: vis.minY + 8))
            let until = Date().addingTimeInterval(0.55)
            while Date() < until {
                RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.05))
            }
            let got = panel.frame
            let hidden = DockModel.shared.tucked || got.width <= EdgeDock.thickness + 2 || got.height < 100
            if hidden || abs(got.minX - drop.x) > 1 || abs(got.minY - drop.y) > 1 {
                return "\(name) drop tucked or moved to (\(Int(got.minX)),\(Int(got.minY))) \(Int(got.width))x\(Int(got.height))"
            }
            // A stale hover-peek must not tuck just because the pointer then leaves the wall.
            var again = prefs.collapse
            again.expanded = true
            again.hoverPeek = true
            again.armed = false
            prefs.collapse = again
            CollapseInput.send(.pointerExited)
            if DockModel.shared.tucked || panel.frame.width <= EdgeDock.thickness + 2 {
                return "\(name) pointer exit tucked after a stale peek"
            }
            if !prefs.collapse.expanded { CollapseInput.send(.doubleClick) }
        }
        return nil
    }

    /// A normal window under a flush top-right HUD. A clear header pixel belongs to that window.
    /// The painted header must own the center and the right, and a press there must drag.
    func auditHeaderOverForeignWindow() -> [String] {
        guard let panel else { return ["header under window: no panel"] }
        guard let screen = panel.screen ?? NSScreen.main else { return ["header under window: no screen"] }
        HUDPanel.userHidden = false
        let vis = screen.visibleFrame
        let saved = panel.frame
        let savedWidth = panel.contentWidth
        let savedSized = prefs.hudUserSized
        let savedHudWidth = prefs.hudWidth
        let wasThrough = prefs.clickThrough
        prefs.clickThrough = false
        panel.ignoresMouseEvents = false
        defer {
            prefs.clickThrough = wasThrough
            prefs.hudUserSized = savedSized
            prefs.hudWidth = savedHudWidth
            panel.contentWidth = savedWidth
            panel.orderFrontRegardless()
            panel.place(saved, reason: "audit-header-restore")
        }
        let size = NSSize(width: min(438, vis.width - 40), height: min(520, max(200, vis.height - 80)))
        let origin = NSPoint(x: max(vis.minX + 24, vis.maxX - size.width - 36), y: vis.maxY - size.height - 36)
        let parked = NSRect(origin: origin, size: size)

        // Stay below the HUD's top edge. A window that sticks out above it owns the first row of samples.
        let under = NSWindow(contentRect: NSRect(x: origin.x - 80, y: origin.y + size.height - 284,
                                                  width: size.width + 160, height: 280),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable],
                              backing: .buffered, defer: false)
        under.title = "Under"
        under.level = .normal
        under.isOpaque = true
        under.backgroundColor = .windowBackgroundColor
        under.isReleasedWhenClosed = false
        let catcher = UnderWindowCatcher(frame: .zero)
        under.contentView = catcher
        defer { under.close() }
        under.orderFrontRegardless()

        let ear = NSPoint(x: under.frame.minX + 12, y: under.frame.midY)
        let earAlpha = under.pixelAlpha(atScreen: ear)
        let captureOK = earAlpha >= 0.5

        panel.orderOut(nil)
        let standin = clearHeaderStandIn(frame: parked)
        defer { standin.close() }
        standin.orderFrontRegardless()
        standin.display()
        pump(0.25)
        let repro: [(String, CGFloat, CGFloat)] = [("center", 219, 22), ("right", 400, 22)]
        for (name, x, dy) in repro {
            let localY = parked.height - dy
            let screenPoint = NSPoint(x: parked.minX + x, y: parked.minY + localY)
            let alpha = standin.pixelAlpha(atScreen: screenPoint)
            let owner = NSWindow.windowNumber(at: screenPoint, belowWindowWithWindowNumber: 0)
            NSLog("Phosphor header probe 0.4.35 %@ local=(%.0f, dy %.0f) alpha=%.3f owner=%d standin=%d under=%d",
                  name, x, dy, alpha, owner, standin.windowNumber, under.windowNumber)
            if owner == under.windowNumber || alpha == 0 {
                print("FAIL header under window 0.4.35 \(name) alpha=\(String(format: "%.3f", alpha)) owner=\(owner) under=\(under.windowNumber)")
            } else {
                print("NOTE header under window 0.4.35 \(name) alpha=\(String(format: "%.3f", alpha)) owner=\(owner) under=\(under.windowNumber) capture=\(captureOK)")
            }
            fflush(stdout)
        }
        standin.orderOut(nil)

        DockModel.shared.edge = nil
        DockModel.shared.open = false
        DockModel.shared.explicitHide = false
        DockModel.shared.pinned = false
        panel.dockEdge = nil
        panel.dockSize = nil
        panel.contentWidth = size.width
        prefs.hudUserSized = true
        prefs.hudWidth = size.width
        panel.place(parked, reason: "audit-header-under")
        panel.orderFrontRegardless()
        (panel.contentView as? HeaderShieldHost)?.installHeaderShield()
        panel.display()
        pump(0.4)
        var failures: [String] = []
        HUDTips.dismiss()
        HideHint.dismiss()
        panel.level = .floating
        panel.ignoresMouseEvents = false
        under.level = .normal
        panel.place(parked, reason: "audit-header-under")
        panel.order(.above, relativeTo: under.windowNumber)
        let savedLevel = panel.level
        panel.level = .statusBar
        panel.orderFrontRegardless()
        (panel.contentView as? HeaderShieldHost)?.installHeaderShield()
        panel.display()
        let frame = panel.frame
        let xs = headerSamples(frame.width)
        let dys = headerSamples(WallDrag.headerDepth)
        var missed = 0
        var noted: [String] = []
        for x in xs {
            for dy in dys {
                let local = NSPoint(x: x, y: frame.height - dy)
                let screenPoint = NSPoint(x: frame.minX + x, y: frame.minY + local.y)
                let hit = panel.contentView?.hitTest(local)
                let alpha = panel.pixelAlpha(atScreen: screenPoint)
                let owner = NSWindow.windowNumber(at: screenPoint, belowWindowWithWindowNumber: 0)
                let owned = owner == panel.windowNumber && hit?.window === panel && alpha > 0
                if !owned {
                    missed += 1
                    if noted.count < 6 {
                        let hitName = hit.map { String(describing: type(of: $0)) } ?? "nil"
                        noted.append(String(format: "(%.0f, dy %.0f) alpha=%.3f owner=%d hud=%d hit=%@",
                                             x, dy, alpha, owner, panel.windowNumber, hitName))
                    }
                }
            }
        }
        NSLog("Phosphor header grid %d x %d missed %d", xs.count, dys.count, missed)
        panel.level = savedLevel
        if missed > 0 {
            let line = "grid missed \(missed) of \(xs.count * dys.count): \(noted.joined(separator: "; "))"
            failures.append("header under window \(line)")
            print("FAIL header under window \(line)")
        }
        for (name, x, dy) in [("center", frame.width / 2, CGFloat(22)),
                              ("right", max(0, frame.width - 38), CGFloat(22))] {
            panel.place(parked, reason: "audit-header-under")
            (panel.contentView as? HeaderShieldHost)?.installHeaderShield()
            let local = NSPoint(x: x, y: panel.frame.height - dy)
            catcher.presses = 0
            let before = panel.frame.origin
            let moved = headerDrag(panel, local: local, dx: -36, dy: -24)
            if catcher.presses > 0 {
                let line = "\(name) click reached the window underneath"
                failures.append("header under window \(line)")
                print("FAIL header under window \(line)")
            }
            if !moved {
                let line = "\(name) drag moved (\(Int(panel.frame.origin.x - before.x)), \(Int(panel.frame.origin.y - before.y)))"
                failures.append("header under window \(line)")
                print("FAIL header under window \(line)")
            }
        }
        if failures.isEmpty { print("PASS header under window") }
        fflush(stdout)
        return failures
    }

    /// The 0.4.35 header: a title on the left, and nothing painted in the center or on the right.
    private func clearHeaderStandIn(frame: NSRect) -> NSPanel {
        let standin = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                              backing: .buffered, defer: false)
        standin.isFloatingPanel = true
        standin.level = .floating
        standin.isOpaque = false
        standin.backgroundColor = .clear
        standin.hasShadow = false
        standin.hidesOnDeactivate = false
        standin.isReleasedWhenClosed = false
        let canvas = ClearHeaderCanvas(frame: NSRect(origin: .zero, size: frame.size))
        let title = NSTextField(labelWithString: "PHOSPHOR")
        title.drawsBackground = false
        title.isBezeled = false
        title.textColor = .white
        title.frame = NSRect(x: 16, y: frame.height - 36, width: 110, height: 18)
        canvas.addSubview(title)
        standin.contentView = canvas
        return standin
    }

    /// Points every 4pt across a length, including a sample just inside each end.
    private func headerSamples(_ length: CGFloat) -> [CGFloat] {
        guard length > 1 else { return [1] }
        // The outer point is the window edge. The window server gives that row to the window behind.
        var values: [CGFloat] = [4]
        var v: CGFloat = 4
        while v < length - 0.5 {
            values.append(v)
            v += 4
        }
        values.append(max(1, length - 1))
        return values
    }

    private func pump(_ seconds: TimeInterval) {
        let until = Date().addingTimeInterval(seconds)
        while Date() < until {
            RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.05))
        }
    }

    /// Posts a short drag at `local` and reports whether the panel followed it.
    private func headerDrag(_ panel: HUDPanel, local: NSPoint, dx: CGFloat, dy: CGFloat) -> Bool {
        var ticket = 0
        func mouse(_ type: NSEvent.EventType, _ point: NSPoint) -> NSEvent {
            ticket += 1
            return NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                                      timestamp: ProcessInfo.processInfo.systemUptime,
                                      windowNumber: panel.windowNumber, context: nil,
                                      eventNumber: ticket, clickCount: 1, pressure: 1)!
        }
        let moved = NSPoint(x: local.x + dx, y: local.y + dy)
        NSApp.postEvent(mouse(.leftMouseDragged, moved), atStart: false)
        NSApp.postEvent(mouse(.leftMouseUp, moved), atStart: false)
        let before = panel.frame.origin
        panel.sendEvent(mouse(.leftMouseDown, local))
        let after = panel.frame.origin
        return after.x - before.x < -20 && after.y - before.y < -12
            && panel.frame.width > EdgeDock.thickness + 2
            && !DockModel.shared.tucked
    }

    /// Drops the panel at several heights on every display. A mid-screen release must stay there.
    func dragAudit() -> [String] {
        guard let panel else { return ["drag: no panel"] }
        let screens = NSScreen.screens
        if screens.isEmpty { return ["drag: no display"] }
        var failures: [String] = []
        for screen in screens {
            let vis = screen.visibleFrame
            // A short panel never puts its top near the menu bar. The MacBook's 35% case does.
            // Shorter than the screen, so a 35% release is not also touching the opposite edge.
            let size = NSSize(width: min(320, vis.width * 0.4), height: min(360, vis.height * 0.45))
            for fraction in [0.35, 0.5, 0.65] as [CGFloat] {
                DockModel.shared.edge = nil
                DockModel.shared.open = false
                DockModel.shared.pinned = false
                panel.dockEdge = nil
                panel.dockSize = nil
                let y = vis.minY + (vis.height - size.height) * fraction
                let x = vis.minX + (vis.width - size.width) * 0.45
                panel.place(NSRect(x: vis.minX + 20, y: vis.minY + 20, width: size.width, height: size.height),
                            reason: "audit-drag-start")
                panel.finishDrag(at: NSPoint(x: x, y: y), size: size)
                let got = panel.frame
                let name = "\(screen.localizedName) \(Int(fraction * 100))%"
                if abs(got.minY - y) > 2 || abs(got.minX - x) > 2 {
                    failures.append("drag \(name) landed (\(Int(got.minX)),\(Int(got.minY))) wanted (\(Int(x)),\(Int(y)))")
                    print("FAIL drag \(name)")
                } else {
                    print("PASS drag \(name)")
                }
            }
            // The MacBook's 35% release sits about 12pt under the menu bar and lands about 10pt
            // high, because the snap threshold minus the gap is 10. The pointer is on the title
            // bar, not in the last 8pt of the screen, so this release must stay.
            let nearHeight = size.height
            let nearY = vis.maxY - nearHeight - 12
            let nearX = vis.minX + (vis.width - size.width) * 0.45
            panel.place(NSRect(x: vis.minX + 20, y: vis.minY + 20, width: size.width, height: nearHeight),
                        reason: "audit-drag-start")
            panel.finishDrag(at: NSPoint(x: nearX, y: nearY), size: size,
                             pointer: NSPoint(x: nearX + size.width / 2, y: vis.maxY - 14))
            let near = panel.frame
            if abs(near.minY - nearY) > 2 {
                failures.append("drag \(screen.localizedName) menu bar landed \(Int(near.minY)) wanted \(Int(nearY))")
                print("FAIL drag \(screen.localizedName) menu bar")
            } else {
                print("PASS drag \(screen.localizedName) menu bar")
            }
            let screenRect = SnapRect(x: vis.minX, y: vis.minY, width: vis.width, height: vis.height)
            // Five vertical slides along each wall at 0, 4, and 8pt. A drop must stay there.
            for gap in [0, 4, 8] as [CGFloat] {
                for side in ["left", "right"] {
                    var hits = 0
                    for _ in 0..<5 {
                        let x = side == "left" ? vis.minX + gap : vis.maxX - size.width - gap
                        let start = NSPoint(x: x, y: vis.minY + 30)
                        let end = NSPoint(x: x, y: vis.midY)
                        if !steppedDrop(panel, from: start, to: end, size: size, screen: screenRect) {
                            continue
                        }
                        warpMouse(NSPoint(x: vis.midX, y: vis.midY))
                        let until = Date().addingTimeInterval(0.45)
                        while Date() < until {
                            RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.05))
                        }
                        let got = panel.frame
                        let hidden = DockModel.shared.tucked || got.width <= EdgeDock.thickness + 2 || got.height <= EdgeDock.thickness + 2
                        if !hidden && abs(got.minX - end.x) <= 1 && abs(got.minY - end.y) <= 1 { hits += 1 }
                    }
                    let name = "\(screen.localizedName) \(side) gap \(gap)"
                    if hits == 5 {
                        print("PASS drag \(name) 5/5")
                    } else {
                        failures.append("drag \(name) \(hits)/5")
                        print("FAIL drag \(name) \(hits)/5")
                    }
                }
            }
            // Five corner-to-corner drags in each direction. The release is the corner, with no snap.
            let corners: [(String, NSPoint, NSPoint)] = [
                ("BL-TR", NSPoint(x: vis.minX, y: vis.minY), NSPoint(x: vis.maxX - size.width, y: vis.maxY - size.height)),
                ("TR-BL", NSPoint(x: vis.maxX - size.width, y: vis.maxY - size.height), NSPoint(x: vis.minX, y: vis.minY)),
                ("TL-BR", NSPoint(x: vis.minX, y: vis.maxY - size.height), NSPoint(x: vis.maxX - size.width, y: vis.minY)),
                ("BR-TL", NSPoint(x: vis.maxX - size.width, y: vis.minY), NSPoint(x: vis.minX, y: vis.maxY - size.height)),
            ]
            for (name, from, to) in corners {
                var hits = 0
                for _ in 0..<5 {
                    if steppedDrop(panel, from: from, to: to, size: size, screen: screenRect) { hits += 1 }
                }
                if hits == 5 {
                    print("PASS drag \(screen.localizedName) \(name) 5/5")
                } else {
                    failures.append("drag \(screen.localizedName) \(name) \(hits)/5")
                    print("FAIL drag \(screen.localizedName) \(name) \(hits)/5")
                }
            }
            // Every x inside a 14-point strip, full height, is a drag handle on both walls.
            let wide = NSSize(width: 438, height: max(400, size.height))
            var stripOK = true
            for edge in [DockEdge.left, DockEdge.right] {
                for x in 0...14 {
                    let localX = edge == .left ? CGFloat(x) : wide.width - CGFloat(x)
                    for y in [0, wide.height / 2, wide.height - 1] as [CGFloat] {
                        let local = NSPoint(x: localX, y: y)
                        let intent = WallDrag.intent(local: local, size: wide, docked: edge, inGrip: true)
                        if intent != .dragWindow {
                            stripOK = false
                            failures.append("strip \(edge) x=\(x) y=\(Int(y)) is \(intent)")
                            print("FAIL strip \(edge) x=\(x)")
                        }
                    }
                }
            }
            if stripOK { print("PASS strip drag handle") }
            // Header center, 22pt under the top, must drag even flush right and just under the menu bar.
            let headerSize = NSSize(width: 438, height: min(1000, vis.height - 40))
            let headerLocal = NSPoint(x: 219, y: headerSize.height - 22)
            for edge in [nil, DockEdge.right, DockEdge.top, DockEdge.left] as [DockEdge?] {
                let intent = WallDrag.intent(local: headerLocal, size: headerSize, docked: edge, inGrip: true)
                if intent != .dragWindow {
                    failures.append("header drag \(edge?.rawValue ?? "free") is \(intent)")
                    print("FAIL header drag")
                }
            }
            let top = vis.maxY - headerSize.height - 12
            let flushRight = vis.maxX - headerSize.width
            let bounds = EdgeDock.dragScreen(
                display: SnapRect(x: screen.frame.minX, y: screen.frame.minY, width: screen.frame.width, height: screen.frame.height),
                visible: screenRect)
            let parked = SnapRect(x: flushRight, y: top, width: headerSize.width, height: headerSize.height)
            let shifted = parked.offset(dx: -40, dy: 0)
            let moved = PanelFrame.inside(PanelDrag.moving(shifted, screen: bounds), screen: bounds, edge: nil)
            if abs(moved.x - shifted.x) > 1 || abs(moved.y - shifted.y) > 1 {
                failures.append("header drag near the menu bar stuck at \(Int(moved.x)),\(Int(moved.y))")
                print("FAIL header drag move")
            } else {
                print("PASS header drag")
            }
            let flushLeft = SnapRect(x: screen.frame.minX, y: 150, width: headerSize.width, height: min(headerSize.height, bounds.height - 160))
            let leftKept = PanelFrame.inside(flushLeft, screen: bounds, edge: nil)
            if abs(leftKept.x - screen.frame.minX) > 1 {
                failures.append("left flush landed at \(Int(leftKept.x))")
                print("FAIL left flush")
            } else {
                print("PASS left flush")
            }
        }
        return failures
    }

    /// Steps along the drag. Each step must equal the pointer, and the release must stay there.
    private func steppedDrop(_ panel: HUDPanel, from: NSPoint, to: NSPoint, size: NSSize, screen: SnapRect) -> Bool {
        for step in 1...5 {
            let t = CGFloat(step) / 5
            let x = from.x + (to.x - from.x) * t
            let y = from.y + (to.y - from.y) * t
            let moved = PanelDrag.moving(SnapRect(x: x, y: y, width: size.width, height: size.height), screen: screen)
            if abs(moved.x - x) > 1 || abs(moved.y - y) > 1 { return false }
        }
        DockModel.shared.edge = nil
        DockModel.shared.open = false
        DockModel.shared.explicitHide = false
        panel.dockEdge = nil
        panel.finishDrag(at: to, size: size, pointer: NSPoint(x: to.x + size.width / 2, y: to.y + size.height / 2))
        let got = panel.frame
        return abs(got.minX - to.x) <= 1 && abs(got.minY - to.y) <= 1 && !DockModel.shared.tucked
    }

    private func warpMouse(_ point: NSPoint) {
        let height = NSScreen.screens.first { $0.frame.origin == .zero }?.frame.height
            ?? NSScreen.main?.frame.height
            ?? point.y
        let cg = CGPoint(x: point.x, y: height - point.y)
        // Dissociate so the warp actually moves the cursor the poll reads back.
        for _ in 0..<5 {
            CGAssociateMouseAndMouseCursorPosition(boolean_t(0))
            CGWarpMouseCursorPosition(cg)
            CGAssociateMouseAndMouseCursorPosition(boolean_t(1))
            let got = CGEvent(source: nil)?.location ?? .zero
            if abs(got.x - cg.x) < 3, abs(got.y - cg.y) < 3 { return }
        }
    }

    /// Hover, click, or a posted mouse event opens the 14-point strip into the full panel.
    private func openTuckedStrip() {
        guard DockModel.shared.edge != nil, DockModel.shared.tucked else { return }
        DockModel.shared.open = true
        applyDock(open: true, animate: false)
    }

    private func applyDock(open: Bool, animate: Bool) {
        guard let edge = DockModel.shared.edge, let home = dockHome, let panel else { return }
        let screen = dockScreen(for: panel)
        if open {
            // Set before minSize. Growing to the minimum size keeps the strip origin unless
            // constrainFrameRect already knows the dock is open.
            var basis = fullDockHome(home)
            if basis.width < Double(HUDPanel.minWidth) { basis.width = Double(HUDPanel.minWidth) }
            panel.dockEdge = edge
            panel.dockSize = NSSize(width: basis.width, height: basis.height)
            panel.minSize = NSSize(width: HUDPanel.minWidth, height: HUDPanel.minHeight)
            panel.maxSize = NSSize(width: 10000, height: 10000)
            let target = EdgeDock.fitted(basis, edge: edge, screen: screen)
            dockHome = target
            panel.place(NSRect(x: target.x, y: target.y, width: target.width, height: target.height),
                        reason: "dock-open")
            settleOpenDock()
        } else {
            panel.dockEdge = edge
            panel.dockSize = nil
            panel.minSize = NSSize(width: 8, height: 8)
            panel.maxSize = NSSize(width: 10000, height: 10000)
            let display = dockBounds ?? displayScreen(for: panel)
            let target = EdgeDock.strip(home, edge: edge, screen: display)
            panel.place(NSRect(x: target.x, y: target.y, width: target.width, height: target.height),
                        reason: "dock-close", animate: animate)
        }
        panel.invalidateShadow()
    }

    /// Display frame, so a tucked strip sits on the screen edge rather than the Dock inset.
    private func displayScreen(for panel: HUDPanel) -> SnapRect {
        let frame = panel.frame
        let probe = NSPoint(x: frame.minX + 1, y: frame.midY)
        let host = NSScreen.screens.first { $0.frame.contains(probe) } ?? panel.screen ?? NSScreen.main
        let full = host?.frame ?? frame
        return SnapRect(x: full.minX, y: full.minY, width: full.width, height: full.height)
    }

    /// The screen under the strip, not the screen a too-wide frame mostly hangs over.
    private func dockScreen(for panel: HUDPanel) -> SnapRect {
        let frame = panel.frame
        let probe = NSPoint(x: frame.minX + 1, y: frame.midY)
        let host = NSScreen.screens.first { $0.frame.contains(probe) } ?? panel.screen ?? NSScreen.main
        let vis = host?.visibleFrame ?? frame
        return SnapRect(x: vis.minX, y: vis.minY, width: vis.width, height: vis.height)
    }

    /// Run after the current layout and after any in-flight frame animation, then log the frame
    /// the tester will measure.
    private func settleOpenDock() {
        DispatchQueue.main.async { [weak self] in
            guard let self, let panel = self.panel, DockModel.shared.edge != nil, !DockModel.shared.tucked else { return }
            let before = panel.frame
            let fitted = panel.constrainFrameRect(before, to: panel.screen)
            if abs(fitted.minX - before.minX) > 0.5 || abs(fitted.minY - before.minY) > 0.5
                || abs(fitted.width - before.width) > 0.5 || abs(fitted.height - before.height) > 0.5 {
                panel.place(fitted, reason: "settled")
            }
            self.logDockFrame("settled")
        }
    }

    private func logDockFrame(_ reason: String) {
        guard let panel else { return }
        let vis = panel.screen?.visibleFrame
        let f = panel.frame
        let line = String(format: "Phosphor dock %@: screen=(%.0f,%.0f,%.0f,%.0f) frame=(%.0f,%.0f,%.0f,%.0f) edge=%@",
                          reason,
                          vis?.minX ?? -1, vis?.minY ?? -1, vis?.width ?? -1, vis?.height ?? -1,
                          f.minX, f.minY, f.width, f.height,
                          DockModel.shared.edge?.rawValue ?? "none")
        NSLog("%@", line)
        let url = Paths.support.appendingPathComponent("dock.log")
        try? FileManager.default.createDirectory(at: Paths.support, withIntermediateDirectories: true)
        let text = line + "\n"
        if FileManager.default.fileExists(atPath: url.path), let handle = try? FileHandle(forWritingTo: url) {
            handle.seekToEndOfFile()
            handle.write(Data(text.utf8))
            try? handle.close()
        } else {
            try? Data(text.utf8).write(to: url)
        }
    }

    /// Screen edge the open panel is touching, within `Collapse.edgeBand` of the display edge.
    /// The display frame is used, not visibleFrame: a Dock inset would make a flush window look 80pt away.
    private func autoDockEdge() -> DockEdge? {
        guard let panel, let host = panel.screen else {
            _ = DockLog.write("Phosphor dock auto-collapse: no screen", directory: Paths.support)
            return nil
        }
        let frame = SnapRect(x: panel.frame.minX, y: panel.frame.minY, width: panel.frame.width, height: panel.frame.height)
        let full = SnapRect(x: host.frame.minX, y: host.frame.minY, width: host.frame.width, height: host.frame.height)
        let vis = host.visibleFrame
        let visible = SnapRect(x: vis.minX, y: vis.minY, width: vis.width, height: vis.height)
        let onDisplay = EdgeDock.edgeDistances(frame, on: full)
        let onVisible = EdgeDock.edgeDistances(frame, on: visible)
        let choice = Collapse.dockEdge(of: frame, on: full)
        let line = String(format: "Phosphor dock auto-collapse: frame=(%.0f,%.0f,%.0f,%.0f) screen=(%.0f,%.0f,%.0f,%.0f) visible=(%.0f,%.0f,%.0f,%.0f) dist screen L=%.0f R=%.0f B=%.0f T=%.0f visible L=%.0f R=%.0f B=%.0f T=%.0f choice=%@ docked=%@",
                          frame.x, frame.y, frame.width, frame.height,
                          full.x, full.y, full.width, full.height,
                          visible.x, visible.y, visible.width, visible.height,
                          onDisplay.left, onDisplay.right, onDisplay.bottom, onDisplay.top,
                          onVisible.left, onVisible.right, onVisible.bottom, onVisible.top,
                          choice?.rawValue ?? "none",
                          DockModel.shared.edge?.rawValue ?? "none")
        _ = DockLog.write(line, directory: Paths.support)
        NSLog("%@", line)
        return choice
    }

    /// Auto-collapse for a panel already on a screen edge: the thin strip, not a shorter window.
    private func tuckIntoEdge(_ edge: DockEdge) {
        guard let panel else { return }
        let frame = SnapRect(x: panel.frame.minX, y: panel.frame.minY, width: panel.frame.width, height: panel.frame.height)
        dockHome = frame
        DockModel.shared.explicitHide = true
        DockModel.shared.edge = edge
        DockModel.shared.open = false
        applyDock(open: false, animate: false)
        startDockPoll()
    }

    private func undock(restoreAt origin: NSPoint) {
        let home = dockHome
        dockHome = nil
        dockBounds = nil
        DockModel.shared.edge = nil
        DockModel.shared.open = false
        DockModel.shared.pinned = false
        DockModel.shared.explicitHide = false
        panel?.dockEdge = nil
        panel?.dockSize = nil
        guard let home, let panel else { return }
        panel.minSize = NSSize(width: HUDPanel.minWidth, height: HUDPanel.minHeight)
        panel.place(NSRect(x: origin.x, y: origin.y, width: home.width, height: home.height),
                    reason: "undock")
    }

    /// Auto-collapse watches the pointer against the window, including while another app is key.
    private func updateHoverPoll() {
        // Hover follows the pointer. A timer here kept the process busy while the mouse was still.
        hoverPoll?.invalidate()
        hoverPoll = nil
        if prefs.collapse.mode != .auto && prefs.collapse.mode != .doubleClick {
            hoverInside = false
        }
    }

    private func pollHover() {
        guard let panel, panel.isVisible, !HUDPanel.userHidden else { return }
        guard prefs.collapse.mode == .auto || prefs.collapse.mode == .doubleClick else { return }
        let inside = DetailWindows.contains(NSEvent.mouseLocation, panel: panel) && !panel.ignoresMouseEvents
        if prefs.collapse.mode == .doubleClick {
            if !inside {
                headerFoldPinned = false
                if prefs.collapse.hoverPeek { sendCollapse(.pointerExited) }
            } else if !headerFoldPinned && !prefs.collapse.expanded {
                sendCollapse(.pointerEntered)
            }
            hoverInside = inside
            return
        }
        // A click can set the hold after the pointer was already recorded as outside.
        // Send the leave anyway, or the panel stays open for the rest of the session.
        if !inside && prefs.collapse.held && prefs.collapse.expanded {
            hoverInside = false
            sendCollapse(.pointerExited)
            return
        }
        guard inside != hoverInside else { return }
        hoverInside = inside
        sendCollapse(inside ? .pointerEntered : .pointerExited)
    }

    private func updateMouseThrough() {
        let through = prefs.clickThrough && !NSEvent.modifierFlags.contains(.option)
        if panel.ignoresMouseEvents != through { panel.ignoresMouseEvents = through }
    }

    private func updateStatusIcon(_ snaps: [ProviderSnapshot]) {
        let gauges = snaps.filter { prefs.include($0) }.flatMap { snap in
            snap.gauges.map { (snap: snap, window: $0) }
        }
        let primary = gauges.max { $0.window.usedPercent < $1.window.usedPercent }
        let fill = (primary?.window.usedPercent ?? 0) / 100
        let mode = IconColor.Mode(rawValue: prefs.iconColorMode) ?? .pace
        let band: IconColor.Band
        if let window = primary?.window {
            band = IconColor.band(mode: mode, usedPercent: window.usedPercent,
                                  elapsedFraction: window.pacePercent.map { $0 / 100 },
                                  forecast: window.forecast)
        } else {
            band = .neutral
        }
        let key = "\(Int((fill * 100).rounded()))-\(band.rawValue)-\(mode.rawValue)"
        if key != iconKey {
            iconKey = key
            statusItem.button?.image = CRTIcon.image(fill: fill, band: band)
        }
        if let window = primary?.window {
            statusItem.button?.toolTip = "\(Int(window.usedPercent.rounded()))% · \(mode.rawValue)"
        } else {
            statusItem.button?.toolTip = "Phosphor"
        }
    }

    private var iconKey = ""

    // MARK: Menu (shared by the menu bar item and right-click on the HUD)

    private func makeMenu() -> NSMenu {
        let m = NSMenu()
        m.autoenablesItems = false
        m.delegate = self
        m.setAccessibilityLabel("Phosphor")
        return m
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        AppUpdateCenter.shared.checkIfStale()
        menu.removeAllItems()

        if let pt = panel.lastRightClick, let key = panel.providerKey(at: pt), !key.hasPrefix("group:") {
            let name = store.snapshots.first { $0.id == key }?.info.name ?? ProviderInfo.lookup(key).name
            let hide = item(T.t("menu.hideProvider", name), #selector(hideProvider(_:)))
            hide.representedObject = key
            menu.addItem(hide)
            let base = String(key.split(separator: "@").first ?? Substring(key))
            if SubscriptionRows.ids.contains(base), ProviderCatalog.spec(base)?.billingURL != nil {
                let usage = item(T.t("menu.openUsage"), #selector(openUsagePage(_:)))
                usage.representedObject = base
                menu.addItem(usage)
            }
            if ProviderCatalog.spec(base)?.secondaryURL != nil {
                let billing = item(T.t("menu.openBilling"), #selector(openBillingPage(_:)))
                billing.representedObject = base
                menu.addItem(billing)
            }
            if let snap = store.snapshots.first(where: { $0.id == key }),
               snap.needsSignIn || snap.windows.contains(where: { $0.notice == "l10n:sub.keyNeeded" }) {
                switch ServiceConnect.kind(for: base) {
                case .apiKey, .cli, .subscription:
                    let connect = item(T.t("menu.connect", name), #selector(connectProvider(_:)))
                    connect.representedObject = base
                    menu.addItem(connect)
                case nil:
                    break
                }
            }
            menu.addItem(.separator())
        }

        menu.addItem(item(T.t("menu.showHUD"), #selector(showMenuFromItem), key: "m", modifiers: [.command, .shift]))
        let hud = item(panel.isVisible ? T.t("menu.hideHUD") : T.t("menu.showHUD"), #selector(toggleHUD),
                       key: panel.isVisible ? "w" : "")
        menu.addItem(hud)
        menu.addItem(item(T.t("menu.refreshNow"), #selector(refreshNow), key: "r"))
        menu.addItem(.separator())

        let services = NSMenu()
        let keys = NSMenu()
        for id in ServiceConnect.apiKeyIDs + SubscriptionRows.ids.sorted() {
            let name = ProviderCatalog.spec(id)?.name ?? id
            let saved = ProviderRegistry.shared.detected[id] != nil
            let base = saved ? "\(name) · \(T.t("menu.keySaved"))" : name
            let row = item(base.hasSuffix("…") ? base : base + "…", #selector(editServiceKey(_:)))
            row.representedObject = id
            keys.addItem(row)
        }
        services.addItem(submenu(T.t("menu.apiKeys"), keys))

        let registry = ThemeRegistry.shared
        registry.reload()   // pick up new/edited files in ~/.config/phosphor/themes
        let themes = NSMenu()
        for t in registry.themes {
            let i = item(themeTitle(t.id, fallback: t.name), #selector(pickTheme(_:)))
            i.representedObject = t.id
            i.state = registry.theme(prefs.theme).id == t.id ? .on : .off
            themes.addItem(i)
        }
        themes.addItem(.separator())
        for p in registry.problems {
            let i = NSMenuItem(title: p, action: nil, keyEquivalent: "")
            i.isEnabled = false
            themes.addItem(i)
        }
        themes.addItem(item(T.t("menu.openThemes"), #selector(openThemes)))

        let display = NSMenu()
        let compact = item(T.t("menu.compact"), #selector(toggleCompact))
        compact.state = prefs.compact ? .on : .off
        display.addItem(compact)
        let simple = item(T.t("menu.simpleView"), #selector(toggleSimpleView), key: "j", modifiers: [.command, .shift])
        simple.state = prefs.simpleView ? .on : .off
        display.addItem(simple)
        display.addItem(submenu(T.t("menu.theme"), themes))

        let folds = NSMenu()
        for mode in CollapseMode.allCases {
            let title: String
            switch mode {
            case .pin: title = T.t("menu.collapsePin")
            case .doubleClick: title = T.t("menu.collapseDouble")
            case .auto: title = T.t("menu.collapseAuto")
            }
            let i = item(title, #selector(pickCollapseMode(_:)))
            i.representedObject = mode.rawValue
            i.state = prefs.collapse.mode == mode ? .on : .off
            folds.addItem(i)
        }
        display.addItem(submenu(T.t("menu.collapse"), folds))

        let opacity = NSMenu()
        for v in [1.0, 0.85, 0.7, 0.5, 0.3] {
            let i = item("\(Int(v * 100))%", #selector(pickOpacity(_:)))
            i.representedObject = v
            i.state = abs(prefs.opacity - v) < 0.01 ? .on : .off
            opacity.addItem(i)
        }
        display.addItem(submenu(T.t("menu.opacity"), opacity))

        let through = item(T.t("menu.clickThrough"), #selector(toggleClickThrough))
        through.state = prefs.clickThrough ? .on : .off
        display.addItem(through)

        let langs = NSMenu()
        for lang in AppLanguage.allCases {
            let title: String
            switch lang {
            case .english: title = T.t("lang.english")
            case .korean: title = T.t("lang.korean")
            case .system: title = T.t("lang.system")
            }
            let i = item(title, #selector(pickLanguage(_:)))
            i.representedObject = lang.rawValue
            i.state = prefs.appLanguage == lang ? .on : .off
            langs.addItem(i)
        }
        display.addItem(submenu(T.t("menu.language"), langs))

        let providers = NSMenu()
        let visibleHdr = NSMenuItem(title: T.t("menu.visibleServices"), action: nil, keyEquivalent: "")
        visibleHdr.isEnabled = false
        providers.addItem(visibleHdr)
        for unit in FamilyLayout.units(store.snapshots.map(\.id)) {
            let rows: [ProviderSnapshot]
            let family: ProviderFamily?
            switch unit {
            case .single(let id):
                family = nil
                rows = store.snapshots.filter { $0.id == id }
            case .family(let fam, let ids):
                family = fam
                rows = ids.compactMap { id in store.snapshots.first { $0.id == id } }
                let h = NSMenuItem(title: fam.name, action: nil, keyEquivalent: ""); h.isEnabled = false
                providers.addItem(h)
            }
            for s in rows {
                var label = rowTitle(s.id, s.info.name)
                switch s.state {
                case .unavailable(let why): label += " — \(T.surface(why))"
                case .error(let why): label += " — \(T.surface(why))"
                default: break
                }
                let stale = store.accounts[s.id]?.staleText.map { " — \($0.lowercased())" } ?? ""
                let down = store.status.health[s.id].map { " — " + T.t("health.\($0.level)") } ?? ""
                let i = item(label + stale + down, #selector(toggleProvider(_:)))
                i.indentationLevel = family == nil ? 0 : 1
                i.representedObject = s.id
                i.state = prefs.display(for: s.id) == .hidden ? .off : .on
                providers.addItem(i)
            }
        }
        let offline = store.snapshots.filter {
            UsageStore.tier(of: $0) != .unused && !$0.isConnected && Connect.supported.contains($0.id)
        }
        if !offline.isEmpty {
            providers.addItem(.separator())
            for s in offline {
                let i = item(T.t("menu.connect", s.info.name), #selector(connectProvider(_:)))
                i.representedObject = s.id
                providers.addItem(i)
            }
        }
        if !store.snapshots.isEmpty { providers.addItem(.separator()) }

        // Catalog: everything Phosphor knows, on when installed; toggle any of them.
        let more = NSMenu()
        let reg = store.registry
        let groups: [(String, [ProviderSpec])] = [
            (T.t("menu.installedOnMac"), groupedFirst(reg.extras.filter { reg.installed[$0.id] != nil })),
            (T.t("menu.notFound"), groupedFirst(reg.extras.filter { reg.installed[$0.id] == nil })),
        ]
        for (title, specs) in groups where !specs.isEmpty {
            let h = NSMenuItem(title: title, action: nil, keyEquivalent: ""); h.isEnabled = false
            more.addItem(h)
            for spec in specs {
                let rawHow = reg.detected[spec.id] ?? reg.installed[spec.id]
                    ?? (spec.sources.contains(.apiKey) ? APIKeys.howTo(spec) : T.t("menu.notInstalled"))
                let how = T.surface(rawHow)
                let fam = ProviderFamilies.family(of: spec.id).map { "\($0.name) › " } ?? ""
                let i = item("\(fam)\(rowTitle(spec.id, spec.name)) — \(how)", #selector(toggleCatalogProvider(_:)))
                i.representedObject = spec.id
                i.state = reg.isEnabled(spec.id) ? .on : .off
                more.addItem(i)
            }
            more.addItem(.separator())
        }
        more.addItem(item(T.t("menu.rescan"), #selector(rescanProviders)))
        providers.addItem(submenu(T.t("menu.moreProviders", "\(reg.installed.filter { !ProviderRegistry.native.contains($0.key) }.count)", "\(reg.extras.count)"), more))

        let accountsMenu = NSMenu()
        for p in reg.profiles {
            let i = NSMenuItem(title: "\(ProviderInfo.lookup(p.id).name) — \(p.home ?? p.configDir ?? p.keychainService ?? "")", action: nil, keyEquivalent: "")
            i.isEnabled = false; accountsMenu.addItem(i)
        }
        for problem in reg.profileProblems {
            let i = NSMenuItem(title: problem, action: nil, keyEquivalent: ""); i.isEnabled = false
            accountsMenu.addItem(i)
        }
        if !reg.profiles.isEmpty || !reg.profileProblems.isEmpty { accountsMenu.addItem(.separator()) }
        accountsMenu.addItem(item(T.t("menu.editAccounts"), #selector(openAccounts)))
        providers.addItem(submenu(T.t("menu.extraAccounts", "\(reg.profiles.count)"), accountsMenu))
        providers.addItem(.separator())
        let showOff = item(T.t("menu.showUnavailable"), #selector(toggleShowUnavailable))
        showOff.state = prefs.showUnavailable ? .on : .off
        providers.addItem(showOff)
        providers.addItem(item(T.t("menu.addCustom"), #selector(openConfig)))
        let resets = item(T.t("menu.claudeResets"), #selector(toggleClaudeResets))
        resets.state = prefs.claudeResetCredits ? .on : .off
        providers.addItem(resets)
        providers.addItem(.separator())
        providers.addItem(item(T.t("menu.downloadLogos"), #selector(downloadLogos)))
        if Logos.hasDownloaded { providers.addItem(item(T.t("menu.removeLogos"), #selector(removeLogos))) }
        services.addItem(submenu(T.t("menu.providers"), providers))
        let reset = item(T.t("menu.resetOrder"), #selector(resetOrder))
        reset.isEnabled = !prefs.rowOrder.isEmpty
        services.addItem(reset)
        menu.addItem(submenu(T.t("menu.services"), services))

        if prefs.hudUserSized {
            display.addItem(item(T.t("menu.resetWindowSize"), #selector(resetWindowSize)))
        }
        let every = NSMenu()
        for (title, secs) in [(T.t("menu.every1"), 60.0), (T.t("menu.every3"), 180.0),
                              (T.t("menu.every5"), 300.0), (T.t("menu.every10"), 600.0)] {
            let i = item(title, #selector(pickInterval(_:)))
            i.representedObject = secs
            i.state = prefs.refreshSeconds == secs ? .on : .off
            every.addItem(i)
        }
        display.addItem(submenu(T.t("menu.refreshEvery"), every))
        let login = item(T.t("menu.launchAtLogin"), #selector(toggleLogin))
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        display.addItem(login)
        let colours = NSMenu()
        for (title, mode) in [(T.t("menu.iconPace"), IconColor.Mode.pace.rawValue),
                              (T.t("menu.iconUsage"), IconColor.Mode.usage.rawValue)] {
            let i = item(title, #selector(pickIconColor(_:)))
            i.representedObject = mode
            i.state = prefs.iconColorMode == mode ? .on : .off
            colours.addItem(i)
        }
        display.addItem(submenu(T.t("menu.iconColor"), colours))
        menu.addItem(item(T.t("menu.settings"), #selector(openSettingsWindow), key: ","))
        menu.addItem(submenu(T.t("menu.display"), display))

        let activity = NSMenu()
        let chart = item(T.t("menu.chart"), #selector(toggleChart))
        chart.state = prefs.showChart ? .on : .off
        activity.addItem(chart)
        activity.addItem(.separator())
        let devStats = item(T.t("menu.devStats"), #selector(toggleDevStats))
        devStats.state = prefs.showDevStats ? .on : .off
        activity.addItem(devStats)
        let privatePRs = item(T.t("menu.privatePRs"), #selector(togglePrivatePRs))
        privatePRs.state = prefs.includePrivatePRs ? .on : .off
        activity.addItem(privatePRs)
        let basis = NSMenu()
        for (title, value) in [(T.t("menu.rankWorld"), "world"), (T.t("menu.rankKorea"), "korea")] {
            let i = item(title, #selector(pickRankBasis(_:)))
            i.representedObject = value
            i.state = prefs.rankBasis == value ? .on : .off
            basis.addItem(i)
        }
        activity.addItem(submenu(T.t("menu.rankBasis"), basis))
        activity.addItem(githubAccountItem())
        activity.addItem(item(T.t("menu.repoRoots"), #selector(pickRepoRoots)))
        if !prefs.localRepoRoots.isEmpty {
            activity.addItem(item(T.t("menu.repoRootsReset"), #selector(resetRepoRoots)))
        }
        activity.addItem(.separator())
        let phone = item(T.t("menu.phoneSync"), #selector(showPhoneSync))
        phone.state = prefs.phoneSync ? .on : .off
        activity.addItem(phone)
        let ticker = item(T.t("menu.showResetTicker"), #selector(toggleResetTicker))
        ticker.state = prefs.showResetTicker ? .on : .off
        activity.addItem(ticker)
        let rumors = item(T.t("menu.includeRumors"), #selector(toggleRumors))
        rumors.state = prefs.includeRumors ? .on : .off
        activity.addItem(rumors)
        activity.addItem(item(T.t("menu.resetFeedURL"), #selector(editResetFeedURL)))
        activity.addItem(.separator())
        if prefs.showDevStats, store.dev.counts != nil {
            activity.addItem(item(T.t("menu.saveReceipt"), #selector(saveReceipt)))
        }

        let a = store.alertSettings
        let notes = NSMenu()
        let billKey = a.billDaysBefore == 1 ? "menu.billDueOne" : "menu.billDue"
        for (title, key, on) in [(T.t("menu.warnAt", "\(Int(a.warnAt))"), "warn", a.warnEnabled),
                                 (T.t("menu.criticalAt", "\(Int(a.criticalAt))"), "critical", a.criticalEnabled),
                                 (T.t("menu.windowReset", "\(Int(a.resetFrom))"), "reset", a.resetEnabled),
                                 (T.t(billKey, "\(a.billDaysBefore)"), "bill", a.billEnabled),
                                 (T.t("menu.creditExpiry", "\(a.creditDaysBefore)"), "credit", a.creditEnabled),
                                 (T.t("menu.alertSound"), "sound", a.soundEnabled)] {
            let i = item(title, #selector(toggleAlert(_:)))
            i.representedObject = key
            i.state = on ? .on : .off
            notes.addItem(i)
        }
        notes.addItem(.separator())
        notes.addItem(item(T.t("menu.editAlerts"), #selector(openAlerts)))
        activity.addItem(submenu(T.t("menu.notifications"), notes))
        activity.addItem(.separator())

        let stale = store.snapshots.filter { store.accounts[$0.id]?.staleText != nil }
        let forcedBilling = ProcessInfo.processInfo.environment["PHOSPHOR_FORCE_BILLING"] == "1"
        logBillingRefresh(stale.map(\.info.name), forced: forcedBilling)
        if !stale.isEmpty || forcedBilling {
            let names = stale.isEmpty ? "Claude" : stale.map(\.info.name).joined(separator: ", ")
            activity.addItem(item(T.t("menu.billingStale", names), #selector(openBillingScreens)))
        }
        activity.addItem(item(T.t("menu.calendarExport", "\(store.exportedEvents)"), #selector(openExport)))
        menu.addItem(submenu(T.t("menu.activity"), activity))

        let about = NSMenu()
        let versionItem = NSMenuItem(title: Phosphor.identity, action: nil, keyEquivalent: "")
        versionItem.isEnabled = false
        versionItem.setAccessibilityLabel(T.t("menu.about"))
        versionItem.setAccessibilityValue(Phosphor.version)
        about.addItem(versionItem)
        about.addItem(item(AppUpdateCenter.shared.menuTitle, #selector(checkForUpdate)))
        about.addItem(item(T.t("menu.logs"), #selector(openLogs)))
        menu.addItem(submenu(T.t("menu.about"), about))
        menu.addItem(.separator())
        menu.addItem(item(T.t("menu.quit"), #selector(quit), key: "q"))
    }

    /// Built-in theme names follow the selected language. A theme the user added keeps its own name.
    private func themeTitle(_ id: String, fallback: String) -> String {
        switch id {
        case "clean", "retro", "matrix", "glasses", "raid": return T.t("theme.\(id)")
        default: return fallback
        }
    }

    /// Subscription rows and API-billing rows use different short labels.
    private func rowTitle(_ id: String, _ name: String) -> String {
        let base = String(id.split(separator: "@").first ?? Substring(id))
        let shown = T.surface(name)
        switch BillingLabel.kind(of: base) {
        case "subscription": return "\(shown) — \(T.t("menu.kindSubscription"))"
        case "api":
            let admin = base == "openai-api" || base == "anthropic-api"
            return admin ? "\(shown) — \(T.t("menu.kindAdmin")), \(T.t("menu.kindAPI"))" : "\(shown) — \(T.t("menu.kindAPI"))"
        default: return shown
        }
    }

    func menuDidClose(_ menu: NSMenu) {
        HUDPanel.menuIsOpen = false
        if HUDPanel.trackingMenu === menu { HUDPanel.trackingMenu = nil }
    }

    func menuWillOpen(_ menu: NSMenu) {
        HUDPanel.menuSessions += 1
        if menu.supermenu == nil { HUDPanel.trackingMenu = menu }
        if menu !== statusItem?.menu, menu !== panel.contentView?.menu {
            HUDPanel.submenuOpens += 1
        }
        HUDPanel.menuIsOpen = true
        clearPendingCollapse()
        HUDTips.dismiss()
        for window in NSApp.windows {
            let kind = String(describing: type(of: window))
            if kind.contains("ToolTip") || kind.contains("Tooltip") { window.orderOut(nil) }
        }
        menu.setAccessibilityLabel("Phosphor")
        let userEvent = NSApp.currentEvent?.type == .leftMouseDown || NSApp.currentEvent?.type == .rightMouseDown
        if menu === statusItem?.menu, HUDPanel.userOpeningMenu || userEvent {
            NSApp.activate(ignoringOtherApps: true)
            HideHint.dismiss()
            if panel != nil, !panel.isVisible { revealPanel() }
        }
        HUDPanel.userOpeningMenu = false
    }

    private func item(_ title: String, _ action: Selector, key: String = "",
                      modifiers: NSEvent.ModifierFlags = [.command]) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
        if !key.isEmpty { i.keyEquivalentModifierMask = modifiers }
        i.target = self
        i.setAccessibilityLabel(title)
        return i
    }

    private func githubAccountItem() -> NSMenuItem {
        let shown = prefs.devAccount.isEmpty ? (store.dev.counts?.login ?? "") : prefs.devAccount
        let title = shown.isEmpty ? T.t("menu.githubAccountUnset") : T.t("menu.githubAccount", shown)
        let accounts = NSMenu()
        let current = item(T.t("menu.githubCurrent"), #selector(pickGitHubAccount(_:)))
        current.representedObject = ""
        current.state = GHAuthAccounts.mark(saved: prefs.devAccount, login: "", isCurrentRow: true) ? .on : .off
        accounts.addItem(current)
        let listed = GHAuthAccounts.listed(saved: prefs.devAccount, known: store.dev.knownAccounts, current: store.dev.counts?.login)
        for login in listed {
            let i = item("@\(login)", #selector(pickGitHubAccount(_:)))
            i.representedObject = login
            i.state = GHAuthAccounts.mark(saved: prefs.devAccount, login: login, isCurrentRow: false) ? .on : .off
            accounts.addItem(i)
        }
        accounts.addItem(.separator())
        accounts.addItem(item(T.t("menu.githubOther"), #selector(editGitHubAccount)))
        return submenu(title, accounts)
    }

    private func submenu(_ title: String, _ menu: NSMenu) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        i.submenu = menu
        i.setAccessibilityLabel(title)
        menu.autoenablesItems = false
        menu.setAccessibilityLabel(title)
        return i
    }

    /// Command-Shift-M shows the panel again, including when the menu-bar icon is hidden.
    @objc private func showMenuFromItem() { revealPanel() }

    /// The system hotkey. It is not an NSEvent monitor, so it runs while another app is front.
    private func revealFromHotKey() { revealPanel() }

    @objc private func openSettingsWindow() { SettingsWindow.show(store: store) }

    private func revealPanel() {
        HUDPanel.userHidden = false
        HUDPresence.shared.shown = true
        HideHint.dismiss()
        keepMenuBar()
        NSApp.activate(ignoringOtherApps: true)
        panel.orderFrontRegardless()
        if panel.canBecomeKey { panel.makeKeyAndOrderFront(nil) }
    }

    /// Command-W hides the panel and, the first time, says how to bring it back.
    private func hidePanel() {
        let showHint = !UserDefaults.standard.bool(forKey: HideHint.shownKey)
        HUDPanel.userHidden = true
        HUDPresence.shared.shown = false
        HUDTips.dismiss()
        keepMenuBar()
        panel.orderOut(nil)
        // The menu is still tracking when Hide is chosen. Showing the hint on this
        // turn makes the first click close the menu instead of OK.
        if showHint { afterMenu { HideHint.present() } }
    }

    // MARK: Actions

    /// Command-Shift-M, or a right-click on the HUD background. The menu-bar icon can sit in the overflow.
    private func showHUDMenu() {
        let menu = panel.contentView?.menu ?? statusItem.menu
        guard let menu, let panel else { return }
        keepMenuBar()
        NSApp.activate(ignoringOtherApps: true)
        if !panel.isKeyWindow { panel.makeKey() }
        menu.popUp(positioning: nil, at: NSPoint(x: panel.frame.midX, y: panel.frame.maxY), in: nil)
    }
    @objc private func toggleHUD() {
        if panel.isVisible { hidePanel() } else { revealPanel() }
    }
    @objc private func refreshNow() { store.refresh(); store.refreshAccounts() }
    @objc private func checkForUpdate() { AppUpdateCenter.shared.activate() }
    @objc private func togglePrivatePRs() { prefs.includePrivatePRs.toggle() }
    @objc private func pickRankBasis(_ sender: NSMenuItem) {
        if let value = sender.representedObject as? String { prefs.rankBasis = value }
    }
    @objc private func connectProvider(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        afterMenu { [weak self] in self?.store.connect(id) }
    }
    @objc private func pickTheme(_ s: NSMenuItem) {
        if let id = s.representedObject as? String { prefs.theme = id }
    }
    @objc private func pickLanguage(_ s: NSMenuItem) {
        if let raw = s.representedObject as? String, AppLanguage(rawValue: raw) != nil {
            prefs.language = raw
        }
    }
    @objc private func toggleCompact() { prefs.compact.toggle() }
    @objc private func toggleSimpleView() { prefs.simpleView.toggle() }
    @objc private func pickCollapseMode(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let mode = CollapseMode(rawValue: raw) else { return }
        sendCollapse(.choose(mode))
    }
    @objc private func pickOpacity(_ s: NSMenuItem) { if let v = s.representedObject as? Double { prefs.opacity = v } }
    @objc private func toggleClickThrough() { prefs.clickThrough.toggle() }
    @objc private func toggleShowUnavailable() { prefs.showUnavailable.toggle() }
    @objc private func toggleClaudeResets() {
        prefs.claudeResetCredits.toggle()
        store.refreshAccounts()
        guard prefs.claudeResetCredits else { return }
        afterMenu { [weak self] in self?.showClaudeResetResult() }
    }

    private func showClaudeResetResult() {
        guard prefs.claudeResetCredits else { return }
        Task { @MainActor in
            let alert = NSAlert()
            alert.messageText = T.t("menu.claudeResets")
            alert.icon = ServiceIcon.mark("claude")
            do {
                let credits = try await ClaudeSource().resetCredits()
                if credits.isEmpty {
                    alert.informativeText = T.t("menu.claudeNone")
                } else {
                    let lines = credits.map { "\(T.credit($0.title)) · \($0.amount)" }.joined(separator: "\n")
                    alert.informativeText = T.t("menu.claudeFound", lines)
                }
            } catch {
                let why = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                alert.informativeText = T.t("menu.claudeError", why)
            }
            alert.addButton(withTitle: T.t("menu.githubCancel"))
            Connect.armCancelDefault(alert)
            Connect.run(alert)
        }
    }
    @objc private func toggleProvider(_ s: NSMenuItem) {
        guard let id = s.representedObject as? String else { return }
        if prefs.display(for: id) == .hidden { prefs.setDisplay(id, .auto) } else { prefs.setDisplay(id, .hidden) }
        updateStatusIcon(store.snapshots)
    }
    @objc private func hideProvider(_ s: NSMenuItem) {
        guard let id = s.representedObject as? String else { return }
        prefs.hideProvider(id)
        updateStatusIcon(store.snapshots)
    }
    @objc private func resetWindowSize() {
        prefs.hudUserSized = false
        prefs.hudWidth = 0
        prefs.hudHeight = 0
        prefs.objectWillChange.send()
        guard let panel else { return }
        // A stale content width would force the next frame back to the stretched size.
        panel.contentWidth = 0
        let theme = ThemeRegistry.shared.theme(prefs.theme)
        let width = prefs.compact ? theme.compactWidth : theme.width
        resize(to: CGSize(width: max(width, HUDPanel.minWidth), height: max(panel.frame.height, HUDPanel.minHeight)))
        panel.saveFrame(usingName: "PhosphorHUD")
    }
    @objc private func pickInterval(_ s: NSMenuItem) {
        if let v = s.representedObject as? Double { prefs.refreshSeconds = v; store.reschedule() }
    }
    @objc private func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() }
            else { try SMAppService.mainApp.register() }
        } catch {
            store.note(T.t("hud.loginFailed"))
        }
    }
    /// Dialogs opened from a popped-up menu must wait until menu tracking ends.
    private func afterMenu(_ work: @escaping () -> Void) {
        NSApp.activate(ignoringOtherApps: true)
        DispatchQueue.main.async(execute: work)
    }

    @objc private func openConfig() {
        afterMenu { [weak self] in self?.presentCustomProviders() }
    }

    private func presentCustomProviders() {
        let url = Paths.customProviders
        let fm = FileManager.default
        if fm.fileExists(atPath: url.path) {
            NSWorkspace.shared.activateFileViewerSelecting([url])
            return
        }
        let alert = NSAlert()
        alert.messageText = T.t("menu.addCustom")
        alert.informativeText = T.t("menu.customProvidersHelp")
        alert.addButton(withTitle: T.t("menu.githubSave"))
        alert.addButton(withTitle: T.t("menu.githubCancel"))
        Connect.armConfirmDefault(alert)
        guard Connect.run(alert) == .alertFirstButtonReturn else { return }
        try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let sample = """
        [
          {
            "id": "example",
            "name": "Example",
            "color": "#20B8CD",
            "command": "echo '{\\"plan\\":\\"Pro\\",\\"windows\\":[{\\"label\\":\\"1D\\",\\"used\\":12,\\"windowSeconds\\":86400}]}'"
          }
        ]
        """
        try? sample.write(to: url, atomically: true, encoding: .utf8)
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }
    @objc private func openBillingScreens() {
        afterMenu { [weak self] in self?.presentBillingScreens() }
    }

    /// `~/Library/Application Support/Phosphor/billing.log` records whether the refresh item was shown.
    /// Launch with PHOSPHOR_FORCE_BILLING=1 to show the item when nothing is stale. It opens Claude's billing page.
    private func logBillingRefresh(_ names: [String], forced: Bool) {
        let line = "billing-refresh: \(names.isEmpty ? "none" : names.joined(separator: ", ")) forced=\(forced)\n"
        let url = Paths.support.appendingPathComponent("billing.log")
        try? FileManager.default.createDirectory(at: Paths.support, withIntermediateDirectories: true)
        if FileManager.default.fileExists(atPath: url.path), let handle = try? FileHandle(forWritingTo: url) {
            handle.seekToEndOfFile()
            handle.write(Data(line.utf8))
            try? handle.close()
        } else {
            try? Data(line.utf8).write(to: url)
        }
        NSLog("%@", line.trimmingCharacters(in: .newlines))
    }

    private func presentBillingScreens() {
        let stale = store.snapshots.filter { store.accounts[$0.id]?.staleText != nil }
        var opened = false
        for snap in stale {
            let base = String(snap.id.split(separator: "@").first ?? Substring(snap.id))
            if let raw = ProviderCatalog.spec(base)?.billingURL, let url = URL(string: raw) {
                NSWorkspace.shared.open(url)
                opened = true
            }
        }
        if !opened, ProcessInfo.processInfo.environment["PHOSPHOR_FORCE_BILLING"] == "1",
           let raw = ProviderCatalog.spec("claude")?.billingURL, let url = URL(string: raw) {
            NSWorkspace.shared.open(url)
            opened = true
        }
        if !opened { store.note(T.t("hud.noBillingPage")) }
    }
    @objc private func openLogs() {
        let dir = Paths.support
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        NSWorkspace.shared.open(dir)
    }
    @objc private func openThemes() {
        afterMenu { [weak self] in self?.presentThemes() }
    }

    private func presentThemes() {
        let alert = NSAlert()
        alert.messageText = T.t("menu.openThemes")
        alert.informativeText = T.t("menu.themesConfirm")
        alert.addButton(withTitle: T.t("menu.githubCancel"))
        alert.addButton(withTitle: T.t("connect.continue"))
        Connect.armCancelDefault(alert)
        guard Connect.run(alert) == .alertSecondButtonReturn else { return }
        let dir = ThemeRegistry.userDir
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        NSWorkspace.shared.open(dir)
    }
    @objc private func toggleCatalogProvider(_ s: NSMenuItem) {
        guard let id = s.representedObject as? String else { return }
        store.registry.toggle(id)
        prefs.hidden.remove(id)
        store.refresh()
    }
    /// Family members (Google AI) listed together, ahead of the rest.
    private func groupedFirst(_ specs: [ProviderSpec]) -> [ProviderSpec] {
        let fam = specs.filter { ProviderFamilies.family(of: $0.id) != nil }
        return fam + specs.filter { ProviderFamilies.family(of: $0.id) == nil }
    }
    @objc private func resetOrder() { store.resetOrder() }
    @objc private func rescanProviders() { Task { await store.registry.rescan(); store.refresh() } }
    /// The export panel waits until the menu stops tracking. Opening the receipt panel
    /// inside the menu action eats the first Cancel click.
    @objc private func saveReceipt() {
        afterMenu { [weak self] in
            guard let self else { return }
            Receipt.save(store: self.store)
        }
    }
    @objc private func toggleDevStats() {
        prefs.showDevStats.toggle()
        if prefs.showDevStats { store.dev.refreshIfDue(force: true); store.logs.refreshIfDue() }
    }
    @objc private func pickGitHubAccount(_ sender: NSMenuItem) {
        store.dev.useAccount((sender.representedObject as? String) ?? "")
    }
    @objc private func editGitHubAccount() {
        afterMenu { [weak self] in self?.presentGitHubAccount() }
    }

    private func presentGitHubAccount() {
        let alert = NSAlert()
        alert.messageText = T.t("menu.githubAccountTitle")
        alert.informativeText = T.t("menu.githubAccountHelp")
        alert.addButton(withTitle: T.t("menu.githubSave"))
        alert.addButton(withTitle: T.t("menu.githubCancel"))
        Connect.armConfirmDefault(alert)
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
        field.stringValue = prefs.devAccount
        field.placeholderString = T.t("menu.githubLoginPlaceholder")
        alert.accessoryView = field
        if let login = Connect.confirmOptional(alert, fields: [field])?.first, !login.isEmpty {
            store.dev.useAccount(login)
        }
    }
    @objc private func pickRepoRoots() {
        afterMenu { [weak self] in self?.presentRepoRoots() }
    }

    private func presentRepoRoots() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.prompt = T.t("menu.choose")
        panel.center()
        guard Connect.run(panel) == .OK else { return }
        store.dev.useRepoRoots(panel.urls.map(\.path))
    }
    @objc private func resetRepoRoots() {
        store.dev.useRepoRoots([])
    }
    @objc private func toggleResetTicker() {
        prefs.showResetTicker.toggle()
        if prefs.showResetTicker { store.resetNews.refreshIfDue(force: true) }
    }
    @objc private func toggleRumors() { prefs.includeRumors.toggle() }
    @objc private func openUsagePage(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String,
              let raw = ProviderCatalog.spec(id)?.billingURL, let url = URL(string: raw) else { return }
        afterMenu { NSWorkspace.shared.open(url) }
    }

    @objc private func openBillingPage(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String,
              let raw = ProviderCatalog.spec(id)?.secondaryURL, let url = URL(string: raw) else { return }
        afterMenu { NSWorkspace.shared.open(url) }
    }

    @objc private func editServiceKey(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        afterMenu { [weak self] in self?.store.connect(id) }
    }

    @objc private func editResetFeedURL() {
        afterMenu { [weak self] in self?.presentResetFeed() }
    }

    private func presentResetFeed() {
        let alert = NSAlert()
        alert.messageText = T.t("menu.resetFeedTitle")
        alert.informativeText = T.t("menu.resetFeedHelp")
        alert.addButton(withTitle: T.t("menu.githubSave"))
        alert.addButton(withTitle: T.t("menu.githubCancel"))
        Connect.armConfirmDefault(alert)
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 320, height: 24))
        field.stringValue = prefs.resetFeedURL
        field.placeholderString = ResetFeed.feedURLPlaceholder
        alert.accessoryView = field
        if let url = Connect.confirmOptional(alert, fields: [field])?.first {
            // A blank Save clears a custom feed and returns to the public status feeds.
            prefs.resetFeedURL = url
            store.resetNews.refreshIfDue(force: true)
        }
    }
    @objc private func pickIconColor(_ sender: NSMenuItem) {
        guard let mode = sender.representedObject as? String else { return }
        prefs.iconColorMode = mode
        updateStatusIcon(store.snapshots)
    }
    @objc private func showPhoneSync() { afterMenu { [weak self] in guard let self else { return }; PhoneSyncPanel.shared.show(store: self.store) } }
    @objc private func toggleChart() { prefs.showChart.toggle(); if prefs.showChart { store.logs.refreshIfDue() } }
    @objc private func toggleAlert(_ s: NSMenuItem) {
        guard let key = s.representedObject as? String else { return }
        var a = store.alertSettings
        switch key {
        case "warn": a.warnEnabled.toggle()
        case "critical": a.criticalEnabled.toggle()
        case "reset": a.resetEnabled.toggle()
        case "bill": a.billEnabled.toggle()
        case "credit": a.creditEnabled.toggle()
        case "sound": a.soundEnabled.toggle()
        default: return
        }
        store.alertSettings = a
    }
    private func reveal(_ url: URL, sample: String) {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if !FileManager.default.fileExists(atPath: url.path) { try? sample.write(to: url, atomically: true, encoding: .utf8) }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }
    @objc private func openAlerts() {
        afterMenu { [weak self] in self?.presentAlerts() }
    }

    private func presentAlerts() {
        let current = store.alertSettings
        let alert = NSAlert()
        alert.messageText = T.t("menu.editAlerts")
        alert.informativeText = T.t("menu.thresholdsHelp")
        alert.addButton(withTitle: T.t("menu.githubCancel"))
        alert.addButton(withTitle: T.t("menu.githubSave"))
        let warn = numberField(T.t("menu.warnPercent"), current.warnAt)
        let critical = numberField(T.t("menu.criticalPercent"), current.criticalAt)
        let reset = numberField(T.t("menu.resetPercent"), current.resetFrom)
        let box = NSView(frame: NSRect(x: 0, y: 0, width: 280, height: 78))
        for (i, field) in [warn, critical, reset].enumerated() {
            field.frame.origin = NSPoint(x: 0, y: CGFloat(52 - i * 26))
            box.addSubview(field)
        }
        alert.accessoryView = box
        Connect.armCancelDefault(alert)
        guard Connect.run(alert) == .alertSecondButtonReturn else { return }
        var next = current
        next.warnAt = Double(warn.stringValue) ?? current.warnAt
        next.criticalAt = Double(critical.stringValue) ?? current.criticalAt
        next.resetFrom = Double(reset.stringValue) ?? current.resetFrom
        store.alertSettings = next
    }

    private func numberField(_ placeholder: String, _ value: Double) -> NSTextField {
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 22))
        field.placeholderString = placeholder
        field.stringValue = String(Int(value.rounded()))
        return field
    }
    @objc private func openAccounts() {
        afterMenu { [weak self] in self?.presentAccounts() }
    }

    private func presentAccounts() {
        let url = Paths.config.appendingPathComponent(ProfilesConfig.fileName)
        let existing = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        let alert = NSAlert()
        alert.messageText = T.t("menu.editAccounts")
        alert.informativeText = T.t("menu.accountsHelp")
        alert.addButton(withTitle: T.t("menu.githubCancel"))
        alert.addButton(withTitle: T.t("menu.githubSave"))
        let text = NSTextView(frame: NSRect(x: 0, y: 0, width: 420, height: 140))
        text.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        text.string = existing.isEmpty ? "{\n  \"profiles\": []\n}\n" : existing
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 420, height: 140))
        scroll.documentView = text
        scroll.hasVerticalScroller = true
        alert.accessoryView = scroll
        alert.window.initialFirstResponder = text
        Connect.armCancelDefault(alert)
        guard Connect.run(alert) == .alertSecondButtonReturn else { return }
        let body = text.string
        guard body.data(using: .utf8) != nil else { store.note(T.t("hud.accountsUnreadable")); return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? body.write(to: url, atomically: true, encoding: .utf8)
        store.registry.loadProfiles()
        store.refresh()
    }
    @objc private func openExport() {
        afterMenu { [weak self] in self?.presentExport() }
    }

    private func presentExport() {
        let url = Paths.config.appendingPathComponent(EventsExport.fileName)
        guard let data = try? Data(contentsOf: url), !data.isEmpty else {
            let alert = NSAlert()
            alert.messageText = T.t("menu.exportPrompt")
            alert.informativeText = T.t("menu.exportEmpty")
            alert.addButton(withTitle: T.t("menu.githubCancel"))
            Connect.armCancelDefault(alert)
            Connect.run(alert)
            return
        }
        let panel = NSSavePanel()
        panel.prompt = T.t("menu.githubSave")
        panel.nameFieldStringValue = EventsExport.fileName
        guard Connect.run(panel) == .OK, let dest = panel.url else { return }
        try? data.write(to: dest, options: .atomic)
    }
    @objc private func quit() { NSApp.terminate(nil) }
}

/// Records a click that passed through the HUD into the app underneath.
private final class UnderWindowCatcher: NSView {
    var presses = 0
    override var isOpaque: Bool { true }
    override func mouseDown(with event: NSEvent) {
        presses += 1
        NSLog("Phosphor under-window mouseDown local=(%.0f,%.0f) window=%d",
              event.locationInWindow.x, event.locationInWindow.y, window?.windowNumber ?? -1)
    }
}

/// Empty header used to reproduce a clear pixel. Only the title string is painted.
private final class ClearHeaderCanvas: NSView {
    override var isOpaque: Bool { false }
}

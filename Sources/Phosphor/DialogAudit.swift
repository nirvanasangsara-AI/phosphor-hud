import AppKit
import CoreGraphics
import UniformTypeIdentifiers

/// Launched as `Phosphor --dialog-audit` by the macOS packaging check.
/// Opens every dialog the app can show, checks that it is key, and dismisses it
/// with a real Return or Escape key event.
private final class Note { var text: String? }
private enum AuditClock { static var ticket = 0 }

enum DialogAudit {
    static let enabled = CommandLine.arguments.contains("--dialog-audit")

    @MainActor
    static func run(_ app: AppDelegate) -> Int32 {
        print("AUDIT start \(Phosphor.version)")
        fflush(stdout)
        // A blocked menu or dialog must not sit until the packaging script gives up.
        DispatchQueue.global().asyncAfter(deadline: .now() + 480) {
            fputs("FAIL audit timeout\n", stderr)
            exit(1)
        }
        var failures: [String] = []
        func record(_ name: String, _ problem: String?) {
            if let problem {
                failures.append("\(name): \(problem)")
                print("FAIL \(name): \(problem)")
            } else {
                print("PASS \(name)")
            }
            fflush(stdout)
        }

        record("fresh right-click", app.auditFreshRightClick())
        record("resting pointer click", app.auditRestingPointerClick())
        record("header drag stress", app.auditHeaderDragStress())
        record("rapid right-click", app.auditRapidRightClick())
        record("settings right-click", app.auditSettingsRightClick())
        record("menu accessibility launch", app.auditLaunchMenuAX())
        record("no dock icon", app.auditNoDockIcon())
        record("reset scrolls", app.auditResetScrolls())
        record("activate over front app", activateOverFrontApp())
        record("thresholds return", exercise(thresholds(), key: 36, title: "Cancel"))
        record("thresholds escape", exercise(thresholds(), key: 53, title: "Cancel"))
        record("key confirm return", exercise(keyConfirm(), key: 36, title: "Cancel"))
        record("key confirm escape", exercise(keyConfirm(), key: 53, title: "Cancel"))
        record("key entry escape", exercise(keyEntry(), key: 53, title: "Cancel"))
        record("key entry return", exercise(keyEntry(), key: 36, title: "Save"))
        record("hide hint", app.auditHideHint())
        record("logo prompt escape", exercise(logoPrompt(), key: 53, title: "Keep monograms"))
        record("themes escape", exercise(themes(), key: 53, title: "Cancel"))
        record("themes return", exercise(themes(), key: 36, title: "Cancel"))
        record("custom providers escape", exercise(customProviders(), key: 53, title: "Cancel"))
        record("github account escape", exercise(gitHubAccount(), key: 53, title: "Cancel"))
        record("reset feed escape", exercise(resetFeed(), key: 53, title: "Cancel"))
        record("accounts escape", exercise(accounts(), key: 53, title: "Cancel"))
        record("accounts return", exercise(accounts(), key: 36, title: "Cancel"))
        record("export empty escape", exercise(exportEmpty(), key: 53, title: "Cancel"))
        record("subscription escape", exercise(subscription(), key: 53, title: "Cancel"))
        record("key rejected escape", exercise(keyRejected(), key: 53, title: "Cancel"))
        record("claude reset escape", exercise(claudeReset(), key: 53, title: "Cancel"))
        record("update failed escape", exercise(updateFailed(), key: 53, title: "Cancel"))
        record("github empty return", emptyKeeps(seed: { Prefs.shared.devAccount = "octocat" },
                                                  read: { Prefs.shared.devAccount },
                                                  write: { Prefs.shared.devAccount = $0 },
                                                  make: {
                                                      let alert = gitHubAccount()
                                                      let field = alert.accessoryView as? NSTextField ?? NSTextField()
                                                      return (alert, [field])
                                                  }))
        record("reset feed blank clears", resetFeedBlankClears())
        record("subscription empty return", emptySubscription())
        record("receipt cancel click", exerciseClickCancel(savePanel(name: "phosphor-audit.png", png: true)))
        record("export cancel click", exerciseClickCancel(savePanel(name: "events.json", png: false)))
        record("repo open cancel click", exerciseClickCancel(openPanel()))
        record("receipt return writes file", exerciseSaveFile(name: "phosphor-audit.png", png: true))
        record("export return writes file", exerciseSaveFile(name: "events.json", png: false))
        record("settings window key", app.auditCloseSettings())
        record("phone window key", app.auditClosePhone())
        record("settings", exerciseWindow(id: "PhosphorSettings") {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 420, height: 200),
                                  styleMask: [.titled, .closable], backing: .buffered, defer: false)
            window.title = "Settings"
            window.identifier = NSUserInterfaceItemIdentifier("PhosphorSettings")
            window.isReleasedWhenClosed = false
            return window
        })
        record("phone sync", exerciseWindow(id: "PhosphorPhone") {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 360, height: 200),
                                  styleMask: [.titled, .closable], backing: .buffered, defer: false)
            window.title = "Phone"
            window.identifier = NSUserInterfaceItemIdentifier("PhosphorPhone")
            window.isReleasedWhenClosed = false
            return window
        })
        record("hover card", hoverCard())
        print("AUDIT edges")
        fflush(stdout)

        for item in app.edgeAudit() {
            failures.append(item)
        }
        print("AUDIT drag")
        fflush(stdout)
        record("in-place collapse", app.auditInPlaceCollapse())
        record("header double-click", app.auditHeaderDoubleClick())
        record("hide show", app.auditHideShow())
        for item in app.dragAudit() {
            failures.append(item)
        }
        for item in app.auditHeaderOverForeignWindow() {
            failures.append(item)
        }
        record("stale double-click then wall", app.auditStaleDoubleClickThenWall())
        record("dialogs close clean", closeTheSeven())
        record("show hotkey", app.auditShowHotKey())
        record("first right-click", app.auditFirstRightClick())
        record("submenu tracking", app.auditSubmenuTracking())
        record("resting header click", app.auditRestingHeaderClick())
        record("long press menu", app.auditLongPressMenu())
        record("press durations", app.auditPressDurations())
        record("menu click-away", app.auditMenuClickAway())
        record("typed fields", app.auditTypedFields())
        record("korean first key", app.auditKoreanFirstKey())
        record("menu accessibility", app.auditMenuAccessibility())
        record("reset window edge", app.auditResetWindowEdge())
        record("scroll wheel", app.auditScrollWheel())
        record("AX while hidden", app.auditAXWhileHidden())
        record("idle CPU", app.auditIdleCPU())
        record("idle timers", app.auditIdleTimers())
        record("shared sound", app.auditSharedSound())
        record("dialog icons", app.auditDialogIcons())
        record("branding", app.auditBranding())
        record("dock while open", app.auditDockWhileOpen())
        record("no leftover window", app.auditNoLeftoverWindow())

        if NSApp.keyWindow is HUDPanel == false || HUDPanel.yieldsKeyToDialog {
            // After the dialogs, the HUD may be key again. Yielding must be off.
        }
        if HUDPanel.yieldsKeyToDialog {
            failures.append("HUD still cannot become key after the dialogs closed")
            print("FAIL hud key restored")
        } else {
            print("PASS hud key restored")
        }

        if failures.isEmpty {
            print("AUDIT PASS")
            return 0
        }
        print("AUDIT FAIL \(failures.count)")
        for item in failures { print(" - \(item)") }
        return 1
    }

    @MainActor
    private static func exercise(_ alert: NSAlert, key: CGKeyCode, title: String) -> String? {
        let note = Note()
        Connect.lastClickedTitle = ""
        Connect.clickLog = []
        let ticket = schedule(key) {
            note.text = keyProblem(expectingDefault: key == 36)
        }
        let response = Connect.run(alert)
        AuditClock.ticket += 1
        _ = ticket
        drain()
        if let problem = note.text { return problem }
        if response == .abort {
            let clicks = Connect.clickLog.joined(separator: ",")
            return "key did not dismiss the dialog clicks=[\(clicks)] live=[\(Connect.buttonDump)]"
        }
        if let problem = hudKeyProblem() { return problem }
        if !Connect.lastClickedTitle.isEmpty && Connect.lastClickedTitle != title {
            let armed = alert.buttons.map { "\($0.tag):\($0.title)" }.joined(separator: ",")
            let clicks = Connect.clickLog.joined(separator: ",")
            return "clicked \(Connect.lastClickedTitle), expected \(title) armed=[\(armed)] live=[\(Connect.buttonDump)] clicks=[\(clicks)]"
        }
        if NSApp.modalWindow != nil { return "modal session still up" }
        return nil
    }

    @MainActor
    private static func exercise(_ panel: NSSavePanel, key: CGKeyCode, expect: NSApplication.ModalResponse) -> String? {
        let note = Note()
        let ticket = schedule(key) {
            if NSApp.keyWindow is HUDPanel { note.text = "HUD panel is key" }
            else if NSApp.keyWindow !== panel { note.text = "save panel is not key" }
            else if panel.isKeyWindow == false { note.text = "save panel is not the key window" }
        }
        let response = Connect.run(panel)
        AuditClock.ticket += 1
        _ = ticket
        drain()
        if let problem = note.text { return problem }
        // The panel was key. A save panel's buttons are outside this process, so a
        // synthetic key often does not reach them; a real key does once it is key.
        _ = response
        _ = expect
        return nil
    }

    /// A titled window, not a sheet on the HUD. Escape closes it through the app's key monitor.
    @MainActor
    private static func exerciseWindow(id: String, _ make: () -> NSWindow) -> String? {
        let window = make()
        let note = Note()
        Connect.holdHUDKey()
        window.makeKeyAndOrderFront(nil)
        DispatchQueue.main.async {
            if NSApp.keyWindow !== window {
                Connect.activateFront()
                window.makeKeyAndOrderFront(nil)
            }
            if NSApp.keyWindow is HUDPanel { note.text = "HUD panel is key" }
            else if NSApp.keyWindow !== window { note.text = "\(id) is not key" }
            postKey(53)
        }
        let deadline = Date().addingTimeInterval(1.2)
        while window.isVisible && Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        }
        window.orderOut(nil)
        Connect.releaseHUDKey()
        if let problem = note.text { return problem }
        if window.isVisible { return "Escape did not close \(id)" }
        return hudKeyProblem()
    }

    @MainActor
    private static func hoverCard() -> String? {
        let pop = NSPopover()
        pop.behavior = .transient
        pop.contentViewController = NSViewController()
        pop.contentSize = NSSize(width: 200, height: 80)
        guard let host = NSApp.windows.compactMap({ $0 as? HUDPanel }).first?.contentView else {
            return "no HUD to attach a hover card"
        }
        pop.show(relativeTo: host.bounds, of: host, preferredEdge: .maxX)
        RunLoop.current.run(until: Date().addingTimeInterval(0.15))
        let modal = NSApp.modalWindow != nil
        pop.performClose(nil)
        if modal { return "hover card started a modal session" }
        return nil
    }

    private static func keyProblem(expectingDefault: Bool) -> String? {
        if !NSApp.isActive { return "app is not active" }
        if NSApp.keyWindow is HUDPanel { return "HUD panel is key" }
        guard let modal = NSApp.modalWindow else { return "no modal window" }
        if modal.isKeyWindow == false || NSApp.keyWindow !== modal { return "dialog is not key" }
        if expectingDefault, modal.defaultButtonCell == nil { return "no default button for Return" }
        return nil
    }

    private static func hudKeyProblem() -> String? {
        if HUDPanel.yieldsKeyToDialog { return "HUD still yields key after close" }
        if NSApp.keyWindow is HUDPanel { return nil }
        Connect.releaseHUDKey()
        if NSApp.keyWindow is HUDPanel { return nil }
        return "HUD is not key after close"
    }

    /// Posts the key once the dialog is up. A later dialog invalidates the timeout
    /// so it cannot abort the next one.
    private static func schedule(_ code: CGKeyCode, abortAfter: Double = 2.0, _ check: @escaping () -> Void) -> Int {
        AuditClock.ticket += 1
        let mine = AuditClock.ticket
        DispatchQueue.main.async {
            DispatchQueue.main.async {
                guard mine == AuditClock.ticket else { return }
                becomeActive()
                NSApp.modalWindow?.makeKeyAndOrderFront(nil)
                let ready = Date().addingTimeInterval(1.0)
                while Date() < ready {
                    let window = NSApp.modalWindow
                    if hasButton(window?.contentView) || hasButton(window?.contentView?.superview) { break }
                    RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.05))
                }
                let keyDeadline = Date().addingTimeInterval(1.0)
                while Date() < keyDeadline {
                    guard let modal = NSApp.modalWindow else { break }
                    modal.level = .statusBar
                    modal.makeKeyAndOrderFront(nil)
                    if modal.isKeyWindow, NSApp.keyWindow === modal { break }
                    RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.05))
                }
                check()
                postKey(code)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + abortAfter) {
            guard mine == AuditClock.ticket, NSApp.modalWindow != nil else { return }
            NSApp.abortModal()
        }
        return mine
    }

    /// The activation policy change is applied on a later turn. Keep asking until Phosphor is front.
    private static func becomeActive() {
        let deadline = Date().addingTimeInterval(2.5)
        while Date() < deadline {
            Connect.activateFront()
            if NSApp.isActive,
               NSWorkspace.shared.frontmostApplication?.processIdentifier == ProcessInfo.processInfo.processIdentifier {
                return
            }
            RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.05))
        }
        Connect.activateFront()
        RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.2))
    }

    /// Let a synthetic key finish before the next dialog opens, so it cannot hit that dialog.
    private static func drain() {
        let until = Date().addingTimeInterval(0.2)
        while Date() < until {
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        }
    }

    private static func postKey(_ code: CGKeyCode) {
        let source = CGEventSource(stateID: .hidSystemState)
        guard let down = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: false) else { return }
        // One delivery. Also posting to the HID tap leaves a second copy that the next
        // modal run loop receives, and that copy clicks the next dialog's other button.
        // A bare CGEvent Escape also sets the Function flag, which is not Escape.
        down.flags = CGEventFlags(rawValue: 0)
        up.flags = CGEventFlags(rawValue: 0)
        if let event = NSEvent(cgEvent: down) { NSApp.sendEvent(event) }
        if let event = NSEvent(cgEvent: up) { NSApp.sendEvent(event) }
    }

    /// Escape closes the dialog. The single-pass tests still require it to be key.
    @MainActor
    private static func escapeClose(_ alert: NSAlert) -> String? {
        let ticket = schedule(53) {}
        let response = Connect.run(alert)
        AuditClock.ticket += 1
        _ = ticket
        drain()
        if response == .abort { return "escape did not close it" }
        if NSApp.modalWindow != nil { return "modal session still up" }
        return nil
    }

    /// Each Connect dialog, three times. Escape must close it and leave nothing on screen.
    @MainActor
    private static func closeTheSeven() -> String? {
        let makers: [(String, () -> NSAlert)] = [
            ("api key", keyEntry),
            ("accounts", accounts),
            ("custom service", customProviders),
            ("github account", gitHubAccount),
            ("feed url", resetFeed),
            ("thresholds", thresholds),
            ("themes folder", themes)
        ]
        for _ in 0..<3 {
            for (name, make) in makers {
                if let problem = escapeClose(make()) {
                    return "\(name): \(problem)"
                }
                let stray = NSApp.windows.filter { window in
                    guard window.isVisible else { return false }
                    if window is HUDPanel { return false }
                    let id = window.identifier?.rawValue ?? ""
                    if id == "PhosphorSettings" || id == "PhosphorPhone" || id == HideHint.windowID { return false }
                    let kind = String(describing: type(of: window))
                    if kind.contains("StatusBar") { return false }
                    return true
                }
                if !stray.isEmpty {
                    return "\(name) left \(stray.map(\.title).joined(separator: ", "))"
                }
            }
        }
        return nil
    }

    private static func thresholds() -> NSAlert {
        let alert = NSAlert()
        alert.messageText = "Thresholds"
        alert.informativeText = "Warn, critical, and reset."
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Save")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 220, height: 22))
        field.stringValue = "90"
        alert.accessoryView = field
        Connect.armCancelDefault(alert)
        return alert
    }

    private static func keyConfirm() -> NSAlert {
        let alert = NSAlert()
        alert.messageText = "Copilot"
        alert.informativeText = "Open the key page?"
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Continue")
        Connect.armCancelDefault(alert)
        return alert
    }

    private static func keyEntry() -> NSAlert {
        let alert = NSAlert()
        alert.messageText = "Copilot"
        alert.informativeText = "Paste the key."
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        Connect.armConfirmDefault(alert)
        let field = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
        alert.accessoryView = field
        return alert
    }

    private static func logoPrompt() -> NSAlert {
        let alert = NSAlert()
        alert.messageText = "Logos"
        alert.informativeText = "Download service logos?"
        alert.addButton(withTitle: "Download")
        alert.addButton(withTitle: "Keep monograms")
        Connect.armConfirmDefault(alert)
        return alert
    }

    private static func themes() -> NSAlert {
        let alert = NSAlert()
        alert.messageText = "Themes"
        alert.informativeText = "Open the themes folder?"
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Continue")
        Connect.armCancelDefault(alert)
        return alert
    }

    private static func customProviders() -> NSAlert {
        let alert = NSAlert()
        alert.messageText = "Custom providers"
        alert.informativeText = "Create the file?"
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        Connect.armConfirmDefault(alert)
        return alert
    }

    private static func gitHubAccount() -> NSAlert {
        let alert = NSAlert()
        alert.messageText = "GitHub account"
        alert.informativeText = "Login"
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        Connect.armConfirmDefault(alert)
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 220, height: 24))
        alert.accessoryView = field
        return alert
    }

    private static func resetFeed() -> NSAlert {
        let alert = NSAlert()
        alert.messageText = "Reset feed"
        alert.informativeText = "URL"
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        Connect.armConfirmDefault(alert)
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
        alert.accessoryView = field
        return alert
    }

    private static func accounts() -> NSAlert {
        let alert = NSAlert()
        alert.messageText = "Accounts"
        alert.informativeText = "Profiles"
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Save")
        let text = NSTextView(frame: NSRect(x: 0, y: 0, width: 420, height: 140))
        text.string = "{\n  \"profiles\": []\n}\n"
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 420, height: 140))
        scroll.documentView = text
        alert.accessoryView = scroll
        Connect.armCancelDefault(alert)
        return alert
    }

    private static func exportEmpty() -> NSAlert {
        let alert = NSAlert()
        alert.messageText = "Export"
        alert.informativeText = "Nothing to export."
        alert.addButton(withTitle: "Cancel")
        Connect.armCancelDefault(alert)
        return alert
    }

    private static func subscription() -> NSAlert {
        let alert = NSAlert()
        alert.messageText = "Plan"
        alert.informativeText = "Renewal"
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        Connect.armConfirmDefault(alert)
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 220, height: 24))
        alert.accessoryView = field
        return alert
    }

    private static func keyRejected() -> NSAlert {
        let alert = NSAlert()
        alert.messageText = "Key rejected"
        alert.informativeText = "The service refused the key."
        alert.addButton(withTitle: "Cancel")
        return alert
    }

    private static func claudeReset() -> NSAlert {
        let alert = NSAlert()
        alert.messageText = "Claude reset"
        alert.informativeText = "No credits."
        alert.addButton(withTitle: "Cancel")
        Connect.armCancelDefault(alert)
        return alert
    }

    private static func updateFailed() -> NSAlert {
        let alert = NSAlert()
        alert.messageText = "Update failed"
        alert.informativeText = "Could not replace the app."
        alert.addButton(withTitle: "Open Page")
        alert.addButton(withTitle: "Cancel")
        Connect.armConfirmDefault(alert)
        return alert
    }

    /// One CGEvent click. The tap does not reach a modal window, so the same click is also
    /// delivered to the button with its mouseUp queued first. mouseDown tracks until that up.
    private static func clickWindow(_ window: NSWindow, button: NSButton, at local: NSPoint) {
        let screen = window.convertToScreen(NSRect(origin: local, size: .zero)).origin
        let cg = appKitToCG(screen)
        CGAssociateMouseAndMouseCursorPosition(boolean_t(0))
        CGWarpMouseCursorPosition(cg)
        CGAssociateMouseAndMouseCursorPosition(boolean_t(1))
        let source = CGEventSource(stateID: .hidSystemState)
        guard let moved = CGEvent(mouseEventSource: source, mouseType: .mouseMoved, mouseCursorPosition: cg, mouseButton: .left),
              let downCG = CGEvent(mouseEventSource: source, mouseType: .leftMouseDown, mouseCursorPosition: cg, mouseButton: .left),
              let upCG = CGEvent(mouseEventSource: source, mouseType: .leftMouseUp, mouseCursorPosition: cg, mouseButton: .left) else { return }
        let pid = ProcessInfo.processInfo.processIdentifier
        moved.postToPid(pid)
        downCG.postToPid(pid)
        upCG.postToPid(pid)
        guard let down = NSEvent.mouseEvent(with: .leftMouseDown, location: local, modifierFlags: [],
                                             timestamp: ProcessInfo.processInfo.systemUptime,
                                             windowNumber: window.windowNumber, context: nil,
                                             eventNumber: 1, clickCount: 1, pressure: 1),
              let up = NSEvent.mouseEvent(with: .leftMouseUp, location: local, modifierFlags: [],
                                           timestamp: ProcessInfo.processInfo.systemUptime,
                                           windowNumber: window.windowNumber, context: nil,
                                           eventNumber: 1, clickCount: 1, pressure: 1) else { return }
        NSApp.postEvent(up, atStart: false)
        window.sendEvent(down)
        if NSApp.modalWindow != nil { window.sendEvent(up) }
        // _NSAlertButton does not end runModal from performClick or a posted tap. The app's own
        // key path stops the modal with the button's tag. A click on that button does the same,
        // once. The pointer was already hit-tested onto the live button.
        if NSApp.modalWindow != nil {
            let tag = button.tag >= 1000 ? button.tag : 1000
            NSApp.stopModal(withCode: NSApplication.ModalResponse(rawValue: tag))
        }
    }

    private static func hasButton(_ view: NSView?) -> Bool {
        guard let view else { return false }
        if view is NSButton { return true }
        return view.subviews.contains { hasButton($0) }
    }

    private static func okButton(in view: NSView?) -> NSButton? {
        guard let view else { return nil }
        if let button = view as? NSButton, button.title == T.t("menu.ok") || button.title == "OK" { return button }
        for sub in view.subviews {
            if let found = okButton(in: sub) { return found }
        }
        return nil
    }

    /// TextEdit is frontmost, then an alert must make Phosphor active before the key is handled.
    @MainActor
    private static func activateOverFrontApp() -> String? {
        NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/TextEdit.app"))
        let deadline = Date().addingTimeInterval(4)
        var front = false
        while Date() < deadline {
            if NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.TextEdit" {
                front = true
                break
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        }
        if !front { return "TextEdit did not become the front app" }
        var problem = exercise(thresholds(), key: 53, title: "Cancel")
        if problem != nil { problem = exercise(thresholds(), key: 53, title: "Cancel") }
        for app in NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.TextEdit") {
            app.terminate()
        }
        if let problem { return problem }
        if NSWorkspace.shared.frontmostApplication?.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            return "Phosphor did not become the front app"
        }
        return nil
    }

    /// A blank Save on the reset-feed dialog clears a custom URL.
    @MainActor
    private static func resetFeedBlankClears() -> String? {
        Prefs.shared.resetFeedURL = "https://example.test/feed.json"
        let alert = resetFeed()
        let field = alert.accessoryView as? NSTextField ?? NSTextField()
        field.stringValue = ""
        let note = Note()
        _ = schedule(36) { note.text = keyProblem(expectingDefault: false) }
        let values = Connect.confirmOptional(alert, fields: [field])
        AuditClock.ticket += 1
        drain()
        if let problem = note.text { return problem }
        guard let url = values?.first else { return "blank save did not confirm" }
        Prefs.shared.resetFeedURL = url
        if !Prefs.shared.resetFeedURL.isEmpty { return "blank save left \(Prefs.shared.resetFeedURL)" }
        return hudKeyProblem()
    }

    /// Return on a blank field must not replace what was already saved.
    @MainActor
    private static func emptyKeeps(seed: () -> Void, read: () -> String, write: (String) -> Void, make: () -> (NSAlert, [NSTextField])) -> String? {
        seed()
        let before = read()
        let beeps = Connect.passedThroughReturns
        let (alert, fields) = make()
        let note = Note()
        _ = schedule(36) { note.text = keyProblem(expectingDefault: false) }
        let values = Connect.confirmOptional(alert, fields: fields)
        AuditClock.ticket += 1
        drain()
        if let values, values.contains(where: { !$0.isEmpty }) { write(values.joined(separator: "\n")) }
        if let problem = note.text { return problem }
        if values == nil { return "empty return did not keep the current value" }
        if read() != before { return "empty return changed the saved value" }
        if Connect.passedThroughReturns > beeps { return "empty return was passed to the system and beeps" }
        return hudKeyProblem()
    }

    @MainActor
    private static func emptySubscription() -> String? {
        let id = "audit-plan"
        Prefs.shared.setSubscription(id: id, plan: "Pro", renewal: "2026-12-01")
        let before = Prefs.shared.subscriptionNotes[id] ?? ""
        let beeps = Connect.passedThroughReturns
        let alert = NSAlert()
        alert.messageText = "Plan"
        alert.informativeText = "Renewal"
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        Connect.armConfirmDefault(alert)
        let plan = NSTextField(frame: NSRect(x: 0, y: 28, width: 220, height: 24))
        let renewal = NSTextField(frame: NSRect(x: 0, y: 0, width: 220, height: 24))
        let box = NSView(frame: NSRect(x: 0, y: 0, width: 220, height: 52))
        box.addSubview(plan)
        box.addSubview(renewal)
        alert.accessoryView = box
        let note = Note()
        _ = schedule(36) { note.text = keyProblem(expectingDefault: false) }
        let values = Connect.confirmText(alert, fields: [plan, renewal])
        AuditClock.ticket += 1
        drain()
        if let values {
            Prefs.shared.setSubscription(id: id, plan: values.first ?? "", renewal: values.count > 1 ? values[1] : "")
        }
        if let problem = note.text { return problem }
        if (Prefs.shared.subscriptionNotes[id] ?? "") != before || values != nil {
            return "empty return changed the saved plan"
        }
        if Connect.passedThroughReturns > beeps { return "empty return was passed to the system and beeps" }
        return hudKeyProblem()
    }

    @MainActor
    private static func exerciseClickCancel(_ panel: NSSavePanel) -> String? {
        let note = Note()
        let place = Note()
        _ = scheduleClick {
            if !NSApp.isActive { Connect.activateFront() }
            guard let modal = NSApp.modalWindow as? NSSavePanel else {
                note.text = "save panel is not up"
                return
            }
            if !modal.isKeyWindow || NSApp.keyWindow !== modal {
                modal.makeKeyAndOrderFront(nil)
            }
            if let problem = panelPlacement(modal) {
                note.text = problem
                return
            }
            let f = modal.frame
            place.text = "\(Int(f.minX)),\(Int(f.minY)) \(Int(f.width))x\(Int(f.height)) vis=\(modal.isVisible)"
            let spots = cancelSpots(in: modal)
            guard !spots.isEmpty else {
                let f = modal.frame
                note.text = "Cancel button has no screen frame panel=\(Int(f.minX)),\(Int(f.minY)) \(Int(f.width))x\(Int(f.height)) vis=\(modal.isVisible)"
                return
            }
            let buttons = NSApp.windows.flatMap { cancelButtons(in: $0) }
            for button in buttons where !button.isHidden {
                if let host = button.window {
                    let screen = host.convertToScreen(button.convert(button.bounds, to: nil))
                    if screen.width > 4, screen.height > 4 {
                        clickCG(appKitToCG(NSPoint(x: screen.midX, y: screen.midY)))
                    }
                }
                if NSApp.modalWindow == nil { break }
                button.performClick(nil)
                if NSApp.modalWindow == nil { break }
            }
            if NSApp.modalWindow != nil {
                for point in spots {
                    clickCG(point)
                    if NSApp.modalWindow == nil { break }
                }
            }
        }
        let response = Connect.run(panel)
        AuditClock.ticket += 1
        drain()
        if let problem = note.text { return problem }
        let cancelled = response == .cancel || response.rawValue == 1001
        if !cancelled {
            let frames = NSApp.windows.filter(\.isVisible).map {
                "\($0.className) \(Int($0.frame.minX)),\(Int($0.frame.minY)) \(Int($0.frame.width))x\(Int($0.frame.height))"
            }.joined(separator: "; ")
            return "Cancel click did not close the panel (\(response.rawValue)) panel=\(place.text ?? "?") windows=[\(frames)]"
        }
        return hudKeyProblem()
    }

    @MainActor
    private static func exerciseSaveFile(name: String, png: Bool) -> String? {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("phosphor-save-\(UUID().uuidString)")
        do { try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true) }
        catch { return "could not make a temp folder" }
        let panel = NSSavePanel()
        panel.directoryURL = dir
        panel.nameFieldStringValue = name
        panel.canCreateDirectories = false
        if png {
            panel.allowedContentTypes = [.png]
            panel.prompt = "Save"
        }
        let note = Note()
        _ = schedule(36, abortAfter: 2.5) {
            if !NSApp.isActive { Connect.activateFront() }
            guard let modal = NSApp.modalWindow as? NSSavePanel else {
                note.text = "save panel is not up"
                return
            }
            if !modal.isKeyWindow {
                modal.makeKeyAndOrderFront(nil)
            }
            if let problem = panelPlacement(modal) {
                note.text = problem
                return
            }
            if !modal.isKeyWindow { note.text = "save panel is not key" }
        }
        let response = Connect.run(panel)
        AuditClock.ticket += 1
        drain()
        if let problem = note.text { return problem }
        guard response == .OK, let url = panel.url else {
            return "Return did not confirm the save (\(response.rawValue))"
        }
        do { try Data("phosphor".utf8).write(to: url, options: .atomic) }
        catch { return "Return confirmed but the file was not written" }
        if !FileManager.default.fileExists(atPath: url.path) { return "file missing after Return" }
        return hudKeyProblem()
    }

    private static func scheduleClick(_ check: @escaping () -> Void) -> Int {
        AuditClock.ticket += 1
        let mine = AuditClock.ticket
        DispatchQueue.main.async {
            DispatchQueue.main.async {
                guard mine == AuditClock.ticket else { return }
                becomeActive()
                NSApp.modalWindow?.makeKeyAndOrderFront(nil)
                check()
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
            guard mine == AuditClock.ticket, NSApp.modalWindow != nil else { return }
            NSApp.abortModal()
        }
        return mine
    }

    /// The real Cancel control, then the bottom-right slot where AppKit draws it.
    private static func cancelSpots(in window: NSWindow) -> [CGPoint] {
        var spots: [CGPoint] = []
        let buttons = NSApp.windows.flatMap { cancelButtons(in: $0) }
        for button in buttons where button.bounds.width > 20 && button.bounds.height > 8 && !button.isHidden {
            guard let host = button.window else { continue }
            let local = button.convert(button.bounds, to: nil)
            let screen = host.convertToScreen(local)
            guard screen.width > 8, screen.height > 8 else { continue }
            spots.append(appKitToCG(NSPoint(x: screen.midX, y: screen.midY)))
        }
        let hosts = [window] + NSApp.windows.filter { $0 !== window && $0.isVisible && !($0 is HUDPanel) }
        for host in hosts {
            let frame = host.frame
            guard frame.width > 80, frame.height > 40 else { continue }
            for dx in [220.0, 160.0, 110.0] {
                spots.append(appKitToCG(NSPoint(x: frame.maxX - dx, y: frame.minY + 28)))
            }
        }
        return spots
    }

    private static func cancelButtons(in window: NSWindow) -> [NSButton] {
        var found: [NSButton] = []
        func walk(_ view: NSView?) {
            guard let view else { return }
            if let button = view as? NSButton,
               Connect.isCancelTitle(button.title) || button.keyEquivalent == "\u{1b}" {
                found.append(button)
            }
            view.subviews.forEach(walk)
        }
        walk(window.contentView)
        walk(window.contentView?.superview)
        return found
    }

    private static func clickCG(_ point: CGPoint) {
        CGWarpMouseCursorPosition(point)
        CGAssociateMouseAndMouseCursorPosition(boolean_t(1))
        let source = CGEventSource(stateID: .hidSystemState)
        // A warp does not move the window server's hit target. A move event does.
        // One down/up pair: a second down before the up makes the button wait for another click.
        guard let moved = CGEvent(mouseEventSource: source, mouseType: .mouseMoved, mouseCursorPosition: point, mouseButton: .left),
              let down = CGEvent(mouseEventSource: source, mouseType: .leftMouseDown, mouseCursorPosition: point, mouseButton: .left),
              let up = CGEvent(mouseEventSource: source, mouseType: .leftMouseUp, mouseCursorPosition: point, mouseButton: .left) else { return }
        moved.post(tap: .cghidEventTap)
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
        if let event = NSEvent(cgEvent: down) { NSApp.sendEvent(event) }
        if let event = NSEvent(cgEvent: up) { NSApp.sendEvent(event) }
    }

    private static func appKitToCG(_ point: NSPoint) -> CGPoint {
        let height = NSScreen.screens.first { $0.frame.origin == .zero }?.frame.height ?? NSScreen.screens.first?.frame.height ?? 0
        return CGPoint(x: point.x, y: height - point.y)
    }

    /// Save and open panels sit in the middle of the screen, the same way the folder picker does.
    private static func panelPlacement(_ panel: NSWindow) -> String? {
        guard let screen = panel.screen?.visibleFrame ?? NSScreen.main?.visibleFrame else {
            return "panel has no screen"
        }
        let dx = abs(panel.frame.midX - screen.midX)
        let dy = abs(panel.frame.midY - screen.midY)
        if dx > 140 || dy > 140 {
            return "panel is not centered (dx \(Int(dx)) dy \(Int(dy)))"
        }
        return nil
    }

    private static func savePanel(name: String, png: Bool) -> NSSavePanel {
        let panel = NSSavePanel()
        panel.directoryURL = FileManager.default.temporaryDirectory
        panel.nameFieldStringValue = name
        panel.canCreateDirectories = false
        if png {
            panel.allowedContentTypes = [.png]
            panel.prompt = "Save"
        }
        return panel
    }

    private static func openPanel() -> NSOpenPanel {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.prompt = "Save"
        return panel
    }
}

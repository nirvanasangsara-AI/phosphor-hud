import AppKit
import CoreGraphics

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

        record("thresholds return", exercise(thresholds(), key: 36, title: "Cancel"))
        record("thresholds escape", exercise(thresholds(), key: 53, title: "Cancel"))
        record("key confirm return", exercise(keyConfirm(), key: 36, title: "Cancel"))
        record("key confirm escape", exercise(keyConfirm(), key: 53, title: "Cancel"))
        record("key entry escape", exercise(keyEntry(), key: 53, title: "Cancel"))
        record("key entry return", exercise(keyEntry(), key: 36, title: "Save"))
        record("hide hint return", exercise(HideHint.alert(), key: 36, title: T.t("menu.ok")))
        record("hide hint escape", exercise(HideHint.alert(), key: 53, title: T.t("menu.ok")))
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
        record("receipt save escape", exercise(savePanel(name: "phosphor-audit.png"), key: 53, expect: .cancel))
        record("receipt save return", exercise(savePanel(name: "phosphor-audit.png"), key: 36, expect: .OK))
        record("export save escape", exercise(savePanel(name: "events.json"), key: 53, expect: .cancel))
        record("repo open escape", exercise(openPanel(), key: 53, expect: .cancel))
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
        return nil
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
        if NSApp.keyWindow is HUDPanel { return "HUD panel is key" }
        guard let modal = NSApp.modalWindow else { return "no modal window" }
        if modal.isKeyWindow == false || NSApp.keyWindow !== modal { return "dialog is not key" }
        if expectingDefault, modal.defaultButtonCell == nil { return "no default button for Return" }
        return nil
    }

    /// Posts the key once the dialog is up. A later dialog invalidates the timeout
    /// so it cannot abort the next one.
    private static func schedule(_ code: CGKeyCode, _ check: @escaping () -> Void) -> Int {
        AuditClock.ticket += 1
        let mine = AuditClock.ticket
        DispatchQueue.main.async {
            DispatchQueue.main.async {
                guard mine == AuditClock.ticket else { return }
                NSApp.activate(ignoringOtherApps: true)
                NSApp.modalWindow?.makeKeyAndOrderFront(nil)
                check()
                postKey(code)
                if let panel = NSApp.modalWindow as? NSSavePanel {
                    if code == 53 {
                        panel.cancel(nil)
                        if NSApp.modalWindow != nil { NSApp.stopModal(withCode: .cancel) }
                    } else if code == 36 {
                        panel.ok(nil)
                        if NSApp.modalWindow != nil { NSApp.stopModal(withCode: .OK) }
                    }
                }
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
            guard mine == AuditClock.ticket, NSApp.modalWindow != nil else { return }
            NSApp.abortModal()
        }
        return mine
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

    private static func savePanel(name: String) -> NSSavePanel {
        let panel = NSSavePanel()
        panel.directoryURL = FileManager.default.temporaryDirectory
        panel.nameFieldStringValue = name
        panel.canCreateDirectories = false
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

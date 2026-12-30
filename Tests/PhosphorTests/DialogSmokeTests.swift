import AppKit
import Testing
@testable import Phosphor

/// Opens the dialogs that crashed or stuck on 0.4.26 and dismisses each with Return and Escape.
@Suite @MainActor struct DialogSmokeTests {
    @Test func anAlertPanelIsNeverMadeMain() {
        let alert = NSAlert()
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Save")
        #expect(!Connect.mayMakeMain(alert.window))
        Connect.armCancelDefault(alert)
        #expect(!alert.window.isMainWindow)
        #expect(alert.buttons.first?.keyEquivalent == "\r")
    }

    @Test func aFreshAlertIsKeyWithoutAClick() {
        let hud = HUDPanel()
        hud.orderFrontRegardless()
        _ = hud.makeKey()
        let alert = NSAlert()
        alert.messageText = "Thresholds"
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Save")
        Connect.armCancelDefault(alert)
        #expect(alert.window.defaultButtonCell === alert.buttons.first?.cell)
        var hudWasKey = true
        var alertWasKey = false
        DispatchQueue.main.async {
            hudWasKey = NSApp.keyWindow is HUDPanel
            alertWasKey = NSApp.modalWindow?.isKeyWindow == true && NSApp.keyWindow === alert.window
            if let modal = NSApp.modalWindow { _ = Connect.clickEscape(in: modal) }
            if NSApp.modalWindow != nil { NSApp.abortModal() }
        }
        _ = Connect.run(alert)
        #expect(!hudWasKey)
        #expect(alertWasKey)
        #expect(!HUDPanel.yieldsKeyToDialog)
        hud.orderOut(nil)
    }

    @Test func aFreshSavePanelIsKeyWithoutAClick() {
        let hud = HUDPanel()
        hud.orderFrontRegardless()
        _ = hud.makeKey()
        let panel = NSSavePanel()
        panel.directoryURL = FileManager.default.temporaryDirectory
        panel.nameFieldStringValue = "phosphor-smoke.png"
        var hudWasKey = true
        var panelWasKey = false
        DispatchQueue.main.async {
            hudWasKey = NSApp.keyWindow is HUDPanel
            panelWasKey = NSApp.keyWindow === panel && panel.isKeyWindow
            if NSApp.modalWindow != nil { NSApp.abortModal() }
        }
        _ = Connect.run(panel)
        #expect(!hudWasKey)
        #expect(panelWasKey)
        #expect(!HUDPanel.yieldsKeyToDialog)
        hud.orderOut(nil)
    }

    @Test func firstTypingReachesAMultilineTextViewEvenWhenAppKitFocusesTheButton() {
        _ = NSApplication.shared
        let alert = NSAlert()
        alert.addButton(withTitle: "Save")
        let button = alert.addButton(withTitle: "Cancel")
        let text = NSTextView(frame: NSRect(x: 0, y: 0, width: 420, height: 140))
        text.string = ""
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 420, height: 140))
        scroll.documentView = text
        alert.accessoryView = scroll
        #expect(Connect.firstTextInput(in: scroll) === text)
        let type = Timer(timeInterval: 0.01, repeats: false) { _ in
            MainActor.assumeIsolated {
                let window = alert.window
                window.makeFirstResponder(nil)
                window.makeFirstResponder(button)
                #expect(window.firstResponder !== text)
                let keys: [(String, UInt16)] = [("a", 0), ("b", 11), ("c", 8)]
                for (letter, code) in keys {
                    if let event = NSEvent.keyEvent(
                        with: .keyDown, location: .zero, modifierFlags: [],
                        timestamp: ProcessInfo.processInfo.systemUptime,
                        windowNumber: window.windowNumber, context: nil,
                        characters: letter, charactersIgnoringModifiers: letter,
                        isARepeat: false, keyCode: code
                    ) {
                        NSApp.sendEvent(event)
                    }
                }
                _ = Connect.clickEscape(in: window)
                if NSApp.modalWindow != nil { NSApp.abortModal() }
            }
        }
        RunLoop.current.add(type, forMode: .modalPanel)
        _ = Connect.run(alert)
        #expect(text.string == "abc")
    }

    @Test func firstTypingReachesTheAlertFieldEvenWhenAppKitFocusesTheButton() {
        _ = NSApplication.shared
        let alert = NSAlert()
        let button = alert.addButton(withTitle: "Cancel")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
        alert.accessoryView = field
        let type = Timer(timeInterval: 0.01, repeats: false) { _ in
            MainActor.assumeIsolated {
                let window = alert.window
                window.makeFirstResponder(nil)
                window.makeFirstResponder(button)
                #expect(!(window.firstResponder is NSTextView))
                let keys: [(String, UInt16)] = [("a", 0), ("b", 11), ("c", 8), ("d", 2), ("e", 14), ("f", 3)]
                for (letter, code) in keys {
                    if let event = NSEvent.keyEvent(
                        with: .keyDown, location: .zero, modifierFlags: [],
                        timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                        context: nil, characters: letter, charactersIgnoringModifiers: letter,
                        isARepeat: false, keyCode: code
                    ) {
                        NSApp.sendEvent(event)
                    }
                }
                _ = Connect.clickEscape(in: window)
                if NSApp.modalWindow != nil { NSApp.abortModal() }
            }
        }
        RunLoop.current.add(type, forMode: .modalPanel)
        _ = Connect.run(alert)
        #expect(field.stringValue == "abcdef")
    }

    @Test func aSavePanelIsNeverMadeMain() {
        let panel = NSSavePanel()
        #expect(!Connect.mayMakeMain(panel))
        #expect(panel is NSPanel)
    }

    @Test func thresholdsDismissWithReturnAndEscape() {
        let returned = run(thresholds(), keyCode: 36, characters: "\r")
        #expect(returned == .alertFirstButtonReturn)
        let escaped = run(thresholds(), keyCode: KeyChord.escape, characters: "\u{1b}")
        #expect(escaped == .alertFirstButtonReturn)
    }

    @Test func keyConfirmDismissesWithReturnAndEscape() {
        let returned = run(keyConfirm(), keyCode: 36, characters: "\r")
        #expect(returned == .alertFirstButtonReturn)
        let escaped = run(keyConfirm(), keyCode: KeyChord.escape, characters: "\u{1b}")
        #expect(escaped == .alertFirstButtonReturn)
    }

    @Test func hideHintIsNotAModalAndNamesTheHotkey() {
        let name = "phosphor-hint-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        #expect(!defaults.bool(forKey: HideHint.shownKey))
        HideHint.present(defaults: defaults)
        #expect(HideHint.isShowing)
        #expect(NSApp.modalWindow == nil)
        #expect(HideHint.message.contains("Command-Shift-M"))
        #expect(HideHint.okPoint != nil)
        #expect(defaults.bool(forKey: HideHint.shownKey))
        HideHint.dismiss()
        #expect(!HideHint.isShowing)
        #expect(!HideHint.isListed)
    }

    @Test func escapeIsLeftToASavePanel() {
        let panel = NSSavePanel()
        #expect(Connect.passesEscapeThrough(eventWindow: panel, keyWindow: nil, modalWindow: nil))
        #expect(Connect.passesEscapeThrough(eventWindow: nil, keyWindow: panel, modalWindow: nil))
        #expect(Connect.passesEscapeThrough(eventWindow: nil, keyWindow: nil, modalWindow: panel))
        let alert = NSAlert()
        alert.addButton(withTitle: "OK")
        #expect(!Connect.passesEscapeThrough(eventWindow: alert.window, keyWindow: nil, modalWindow: nil))
    }

    @Test func savePanelDismissesWithEscapeAndReturn() {
        let escaped = run(savePanel(), keyCode: KeyChord.escape, characters: "\u{1b}", escapeClicks: false)
        #expect(escaped == .cancel)
        let returned = run(savePanel(), keyCode: 36, characters: "\r", escapeClicks: false)
        #expect(returned == .OK)
    }

    private func thresholds() -> NSAlert {
        let alert = NSAlert()
        alert.messageText = "Thresholds"
        alert.informativeText = "Warn, critical, and reset."
        alert.addButton(withTitle: T.t("menu.githubCancel"))
        alert.addButton(withTitle: T.t("menu.githubSave"))
        let box = NSView(frame: NSRect(x: 0, y: 0, width: 280, height: 28))
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 22))
        field.stringValue = "90"
        box.addSubview(field)
        alert.accessoryView = box
        Connect.armCancelDefault(alert)
        return alert
    }

    private func keyConfirm() -> NSAlert {
        let alert = NSAlert()
        alert.messageText = "Copilot"
        alert.informativeText = "Confirm the key page."
        alert.addButton(withTitle: T.t("menu.githubCancel"))
        alert.addButton(withTitle: T.t("connect.continue"))
        Connect.armCancelDefault(alert)
        return alert
    }

    private func savePanel() -> NSSavePanel {
        let panel = NSSavePanel()
        panel.directoryURL = FileManager.default.temporaryDirectory
        panel.nameFieldStringValue = "phosphor-smoke.png"
        panel.canCreateDirectories = false
        return panel
    }

    /// Queues the key, then runs the modal. Escape uses the same click as the app's key monitor.
    private func run(_ alert: NSAlert, keyCode: UInt16, characters: String, connect: Bool = true) -> NSApplication.ModalResponse {
        queue(keyCode: keyCode, characters: characters, escapeClicks: true)
        return connect ? Connect.run(alert) : alert.runModal()
    }

    private func run(_ panel: NSSavePanel, keyCode: UInt16, characters: String, escapeClicks: Bool) -> NSApplication.ModalResponse {
        queue(keyCode: keyCode, characters: characters, escapeClicks: escapeClicks)
        return Connect.run(panel)
    }

    private func queue(keyCode: UInt16, characters: String, escapeClicks: Bool) {
        DispatchQueue.main.async {
            let window = NSApp.modalWindow ?? NSApp.keyWindow
            if escapeClicks, keyCode == KeyChord.escape, let window, Connect.clickEscape(in: window) { return }
            let number = window?.windowNumber ?? 0
            if let event = NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: number,
                context: nil, characters: characters, charactersIgnoringModifiers: characters,
                isARepeat: false, keyCode: keyCode
            ) {
                NSApp.sendEvent(event)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                if NSApp.modalWindow != nil { NSApp.abortModal() }
            }
        }
    }
}

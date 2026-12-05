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

    @Test func hideHintIsOneOkButtonAndThePrefWaitsForDismissal() {
        let name = "phosphor-hint-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        let alert = HideHint.alert()
        #expect(alert.buttons.count == 1)
        #expect(alert.buttons[0].title == T.t("menu.ok"))
        #expect(!alert.showsSuppressionButton)
        #expect(!defaults.bool(forKey: HideHint.shownKey))
        let returned = run(alert, keyCode: 36, characters: "\r", connect: false)
        #expect(returned == .alertFirstButtonReturn)
        #expect(!defaults.bool(forKey: HideHint.shownKey))
        let escaped = run(HideHint.alert(), keyCode: KeyChord.escape, characters: "\u{1b}", connect: false)
        #expect(escaped == .alertFirstButtonReturn)
        #expect(!defaults.bool(forKey: HideHint.shownKey))
        queue(keyCode: 36, characters: "\r", escapeClicks: false)
        HideHint.present(defaults: defaults)
        #expect(defaults.bool(forKey: HideHint.shownKey))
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

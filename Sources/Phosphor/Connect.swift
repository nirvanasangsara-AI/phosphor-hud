import AppKit
import Carbon
import PhosphorCore

/// "Connect" = run the service's own official sign-in (installing its CLI first if needed) in a
/// Terminal window the user can see, then pick the result up the moment it finishes.
/// Phosphor never handles the password, the OAuth code or the token itself: the official CLI does
/// the login and stores the credential exactly where it always does, and Phosphor reads it as usual.
private final class ShowGate { var open = true }

/// Activation policy while a window or dialog is on screen. A regular policy is a Dock icon.
enum DockWatch {
    static var notes: [String] = []
    static func sample(_ when: String) {
        let policy = NSApp.activationPolicy()
        guard policy != .accessory else { return }
        let name: String
        switch policy {
        case .regular: name = "regular"
        case .prohibited: name = "prohibited"
        @unknown default: name = "other"
        }
        if notes.count < 12 { notes.append("\(when) \(name)") }
    }
    static var problem: String? {
        guard !notes.isEmpty else { return nil }
        return "Dock icon while a window was open (\(notes.joined(separator: "; ")))"
    }
}

enum Connect {
    struct Plan {
        let title: String          // first line shown in the Terminal window
        let script: String         // zsh, run as a login shell so Homebrew/npm PATHs are set up
    }

    /// Where the finished sign-in drops a marker for Phosphor to notice.
    static var dir: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Phosphor/connect")
    }

    static let supported = ["claude", "codex", "antigravity", "grok", "copilot", "muse", "gemini"]

    private static func stepBinary(_ id: String) -> String {
        ConnectCatalog.step(id: id, binaryPresent: true)?.binary ?? id
    }

    /// The command written into Terminal. Installers are not included.
    private static func script(for step: ConnectStep) -> String {
        let command = step.command ?? ""
        if step.id == "grok", let bin = Shell.which("grok") { return "\"\(bin)\" login" }
        if step.id == "antigravity" || step.id == "muse" {
            return "export PATH=\"$HOME/.local/bin:$PATH\"\n\(command)"
        }
        return command
    }

    private enum Confirm { case cancel, proceed }

    /// AppKit treats a button titled Cancel as Escape-only and highlights the other button.
    /// Call this after the buttons exist and immediately before runModal.
    static func armCancelDefault(_ alert: NSAlert) {
        _ = alert.window
        guard let cancel = alert.buttons.first else { return }
        for button in alert.buttons {
            button.keyEquivalent = ""
            button.focusRingType = .default
        }
        cancel.keyEquivalent = "\r"
        if let cell = cancel.cell as? NSButtonCell {
            alert.window.defaultButtonCell = cell
        }
        focus(alert)
    }

    /// An alert or save panel cannot become main. `makeMain()` raises
    /// NSInternalInconsistencyException in `-[NSWindow _changeJustMain]`.
    static func mayMakeMain(_ window: NSWindow) -> Bool {
        window.canBecomeMain && !(window is NSPanel)
    }

    /// Wire the default button and the first responder. Do not show the window here:
    /// ordering it front before `run` lets the HUD panel become key again.
    static func focus(_ alert: NSAlert) {
        assignDefaultButton(alert, focusField: true)
    }

    /// Activate, hand key to the alert, then `runModal`. The HUD cannot become key during this.
    /// The alert currently in runModal, so a key event can find its real buttons.
    static var front: NSAlert?
    /// Title of the button the last Return or Escape click activated.
    static var lastClickedTitle = ""
    /// Every button a key activated, in order. A second entry means a second key arrived.
    static var clickLog: [String] = []
    /// Return reached a modal whose default button did not take it. AppKit then beeps.
    static var passedThroughReturns = 0
    /// True when the alert was shown only after Phosphor was already the front app.
    static var shownWhileActive = false
    /// performClick can re-enter the key monitor. Ignore that nested call.
    private static var clicking = false
    /// Titles seen on the window when that click was chosen.
    static var buttonDump = ""

    @discardableResult
    static func run(_ alert: NSAlert) -> NSApplication.ModalResponse {
        holdHUDKey()
        front = alert
        defer { front = nil; releaseHUDKey() }
        let window = alert.window
        let field = firstTextInput(in: alert.accessoryView)
        let inputMonitor = field.map { watchInitialFocus(of: $0, in: window) } ?? nil
        defer { if let inputMonitor { NSEvent.removeMonitor(inputMonitor) } }
        assignDefaultButton(alert, focusField: true)
        repairLiveButtons(alert)
        // Above the floating HUD. The modal session shows the window; ordering it front
        // again on the first turn, after activation has settled, is what makes the first
        // click land on the button.
        window.level = .statusBar
        window.hidesOnDeactivate = false
        if let panel = window as? NSPanel { panel.becomesKeyOnlyIfNeeded = false }
        window.orderFrontRegardless()
        if window.canBecomeKey { window.makeKeyAndOrderFront(nil) }
        focusTextInput(field, in: window)
        let stillUp = ShowGate()
        DispatchQueue.main.async {
            guard stillUp.open else { return }
            activateFront()
            let shown = NSApp.modalWindow ?? window
            shown.level = .statusBar
            shown.orderFrontRegardless()
            if shown.canBecomeKey { shown.makeKeyAndOrderFront(nil) }
            let key = shown.isKeyWindow || NSApp.keyWindow === shown
            shownWhileActive = NSApp.isActive && key
            focusTextInput(field, in: shown)
        }
        let seen = Set(NSApp.windows.map(ObjectIdentifier.init))
        let response = alert.runModal()
        stillUp.open = false
        // End editing before the window goes away. A leftover field editor swallows the next menu.
        alert.window.makeFirstResponder(nil)
        retire(alert, seen: seen)
        textGates[ObjectIdentifier(alert)] = nil
        return response
    }

    /// `runModal` can leave a second window on screen after it drops from the modal level.
    /// Order out the alert and any window that appeared for it, not the HUD.
    private static func retire(_ alert: NSAlert, seen: Set<ObjectIdentifier>) {
        let title = alert.messageText
        var doomed: [NSWindow] = [alert.window]
        if let key = NSApp.keyWindow, key.isVisible, !isKeeper(key) {
            doomed.append(key)
        }
        for window in NSApp.windows where window.isVisible {
            if isKeeper(window) { continue }
            let appeared = !seen.contains(ObjectIdentifier(window))
            if window === alert.window || window.parent === alert.window || window.title == title || appeared {
                doomed.append(window)
            }
        }
        for window in doomed {
            window.level = .normal
            window.ignoresMouseEvents = true
            window.orderOut(nil)
        }
    }

    private static func isKeeper(_ window: NSWindow) -> Bool {
        if window is HUDPanel || window is HintPanel { return true }
        let id = window.identifier?.rawValue ?? ""
        if id == "PhosphorSettings" || id == "PhosphorPhone" { return true }
        let kind = String(describing: type(of: window))
        return kind.contains("StatusBar")
    }

    /// Copy Return and Escape onto the buttons AppKit actually shows.
    static func repairLiveButtons(_ alert: NSAlert) {
        // Do not move first responder. Doing that on every key selects the whole field,
        // so typing "abcdef" leaves only "f".
        assignDefaultButton(alert, focusField: false)
        let live = buttons(in: alert.window.contentView)
        for button in live {
            guard let match = alert.buttons.first(where: { $0.title == button.title && !button.title.isEmpty }) else { continue }
            button.tag = match.tag
            button.keyEquivalent = match.keyEquivalent
            button.isEnabled = match.isEnabled
        }
    }

    /// A standalone save panel. It is not a sheet on the nonactivating HUD.
    @discardableResult
    static func run(_ panel: NSSavePanel) -> NSApplication.ModalResponse {
        holdHUDKey()
        defer { releaseHUDKey() }
        panel.level = .statusBar
        panel.isRestorable = false
        panel.center()
        if panel.canBecomeKey { panel.makeKeyAndOrderFront(nil) }
        let response = panel.runModal()
        panel.orderOut(nil)
        return response
    }

    /// The app is active, and the HUD panel is not allowed to become key, before the dialog shows.
    static func holdHUDKey() {
        if NSApp.activationPolicy() != .accessory { NSApp.setActivationPolicy(.accessory) }
        HUDPanel.yieldsKeyToDialog = true
        if let key = NSApp.keyWindow as? HUDPanel { key.resignKey() }
        activateFront()
        // Activation lands on the next turn. Ask again then, so a prompt shown while
        // another app is front still takes the keys.
        if !NSApp.isActive {
            DispatchQueue.main.async { activateFront() }
        }
        DockWatch.sample("dialog")
    }

    /// Bring Phosphor in front of whichever app was active. Never a Dock icon.
    static func activateFront() {
        if NSApp.activationPolicy() != .accessory { NSApp.setActivationPolicy(.accessory) }
        if #available(macOS 14, *) { NSApp.activate() }
        // activateAllWindows orders every window of the app forward, including one that
        // was just closed. That is the extra window left on screen after Command-W.
        NSRunningApplication.current.activate(options: [.activateIgnoringOtherApps])
        NSApp.activate(ignoringOtherApps: true)
        DockWatch.sample("activate")
    }

    /// After a dialog, the HUD may take key again unless a real Phosphor window is still open.
    static func releaseHUDKey() {
        defer {
            NSApp.setActivationPolicy(.accessory)
            NSApp.activate(ignoringOtherApps: true)
        }
        let stillOpen = NSApp.windows.contains { window in
            window.isVisible && !(window is HUDPanel)
                && window.identifier?.rawValue.hasPrefix("Phosphor") == true
        }
        HUDPanel.yieldsKeyToDialog = stillOpen
        guard !HUDPanel.userHidden, !stillOpen, let hud = NSApp.windows.compactMap({ $0 as? HUDPanel }).first(where: \.isVisible) else { return }
        let deadline = Date().addingTimeInterval(0.4)
        while Date() < deadline {
            activateFront()
            hud.orderFrontRegardless()
            hud.makeKeyAndOrderFront(nil)
            if NSApp.keyWindow === hud { return }
            RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.05))
        }
    }

    /// `closing` is the window that just closed. It can still report itself visible inside windowDidClose.
    static func releaseHUDKey(closing: NSWindow?) {
        defer {
            NSApp.setActivationPolicy(.accessory)
            NSApp.activate(ignoringOtherApps: true)
        }
        if let closing {
            let stillOpen = NSApp.windows.contains { window in
                window !== closing && window.isVisible && !(window is HUDPanel)
                    && window.identifier?.rawValue.hasPrefix("Phosphor") == true
            }
            HUDPanel.yieldsKeyToDialog = stillOpen
            guard !HUDPanel.userHidden, !stillOpen, let hud = NSApp.windows.compactMap({ $0 as? HUDPanel }).first(where: \.isVisible) else { return }
            let deadline = Date().addingTimeInterval(0.4)
            while Date() < deadline {
                activateFront()
                hud.orderFrontRegardless()
                hud.makeKeyAndOrderFront(nil)
                if NSApp.keyWindow === hud { return }
                RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.05))
            }
            return
        }
        releaseHUDKey()
    }

    private static var textGates: [ObjectIdentifier: NonEmptyGate] = [:]

    /// Return confirms even when every field is blank. The caller keeps the current value.
    static func confirmOptional(_ alert: NSAlert, fields: [NSTextField]) -> [String]? {
        guard run(alert) == .alertFirstButtonReturn else { return nil }
        return fields.map { $0.stringValue.trimmingCharacters(in: .whitespacesAndNewlines) }
    }

    /// Save stays disabled until one field has text. An empty Return does not confirm.
    static func requireNonEmpty(_ alert: NSAlert, fields: [NSTextField]) {
        let gate = NonEmptyGate(button: alert.buttons.first, fields: fields)
        textGates[ObjectIdentifier(alert)] = gate
        gate.apply()
    }

    /// Runs the alert. Nil when the user cancels or every field is blank.
    static func confirmText(_ alert: NSAlert, fields: [NSTextField]) -> [String]? {
        requireNonEmpty(alert, fields: fields)
        guard run(alert) == .alertFirstButtonReturn else { return nil }
        let values = fields.map { $0.stringValue.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard values.contains(where: { !$0.isEmpty }) else { return nil }
        return values
    }

    private static func assignDefaultButton(_ alert: NSAlert, focusField: Bool = false) {
        let window = alert.window
        // The first button is Return. A following Cancel button is Escape.
        // AppKit swaps these when a button is merely titled Cancel, which sent
        // Return to Cancel and Escape to Save.
        if let first = alert.buttons.first {
            // Tags survive AppKit rewriting key equivalents when a button is titled Cancel.
            for (index, button) in alert.buttons.enumerated() {
                button.tag = 1000 + index
            }
            first.keyEquivalent = "\r"
            if alert.buttons.count > 1 {
                let second = alert.buttons[1]
                second.keyEquivalent = isCancelTitle(second.title) && !isCancelTitle(first.title) ? "\u{1b}" : ""
            }
            if let cell = first.cell as? NSButtonCell {
                window.defaultButtonCell = cell
            }
        }
        let button = alert.buttons.first
        let field = firstTextInput(in: window.contentView)
        let initial: NSView? = field ?? button
        window.initialFirstResponder = initial
        guard focusField, let initial else { return }
        let editing = window.firstResponder is NSText || window.firstResponder === initial
        if !editing { window.makeFirstResponder(initial) }
    }

    /// Put the first text field or text view in front and activate its input method
    /// before any key arrives. The key itself is left to AppKit, so Korean 2-Set
    /// composes the first character instead of a rewritten Latin letter.
    private static func focusTextInput(_ field: NSView?, in window: NSWindow, waitForLayout: Bool = true) {
        guard let field else { return }
        if window.canBecomeKey { window.makeKey() }
        if !isEditing(field, in: window) {
            window.makeFirstResponder(field)
        }
        (window.firstResponder as? NSTextView)?.inputContext?.activate()
        if waitForLayout { awaitInputMethodLayout() }
    }

    /// AppKit can give the button focus again when the alert enters its modal loop.
    /// The HUD panel can also still be key while the dialog is modal; its keys go to the dialog.
    /// The first text key is focused, then left to AppKit and the current input method.
    private static func watchInitialFocus(of field: NSView, in window: NSWindow) -> Any? {
        var awaitingInput = true
        return NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp, .leftMouseDown]) { event in
            guard NSApp.modalWindow === window else { return event }
            if event.type == .leftMouseDown {
                if event.window === window { awaitingInput = false }
                return event
            }
            let stray = !window.isKeyWindow && event.window !== window
                && event.modifierFlags.intersection([.command, .control]).isEmpty
            func pass(_ event: NSEvent) -> NSEvent? {
                guard stray, let moved = addressed(event, to: window) else { return event }
                deliver(moved, to: window)
                return nil
            }
            guard awaitingInput, event.type == .keyDown else { return pass(event) }
            if event.keyCode == 48 { // Tab / Shift-Tab
                awaitingInput = false
                return pass(event)
            }
            guard event.modifierFlags.intersection([.command, .control, .function]).isEmpty,
                  let text = event.characters, !text.isEmpty,
                  !text.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) else { return pass(event) }
            awaitingInput = false
            focusTextInput(field, in: window, waitForLayout: true)
            // A key created while the layout still reads ABC arrives as Latin. Once the
            // Korean layout is active, deliver that same key code again so 2-Set composes it.
            if let composed = composedKey(event, in: window) {
                deliver(composed, to: window)
                return nil
            }
            return pass(event)
        }
    }

    /// The same key, addressed to the dialog instead of the window that was key.
    private static func addressed(_ event: NSEvent, to window: NSWindow) -> NSEvent? {
        NSEvent.keyEvent(with: event.type, location: .zero, modifierFlags: event.modifierFlags,
                         timestamp: event.timestamp, windowNumber: window.windowNumber, context: nil,
                         characters: event.characters ?? "", charactersIgnoringModifiers: event.charactersIgnoringModifiers ?? "",
                         isARepeat: event.isARepeat, keyCode: event.keyCode)
    }

    /// The application sends keys to its key window. When the dialog cannot take key in time,
    /// hand the key to the dialog itself: Return and Escape through its buttons, text to its editor.
    private static func deliver(_ event: NSEvent, to window: NSWindow) {
        window.makeKey()
        if event.type == .keyDown, window.performKeyEquivalent(with: event) { return }
        window.sendEvent(event)
    }

    /// When the current input mode would type a different character than the event carries,
    /// rebuild the key from its key code so the input method composes it.
    private static func composedKey(_ event: NSEvent, in window: NSWindow) -> NSEvent? {
        guard let typed = event.characters, typed.unicodeScalars.allSatisfy({ $0.isASCII && CharacterSet.letters.contains($0) }),
              let expected = layoutCharacter(keyCode: event.keyCode),
              expected != typed,
              expected.unicodeScalars.contains(where: { !$0.isASCII }) else { return nil }
        return NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: event.modifierFlags,
                                timestamp: event.timestamp, windowNumber: window.windowNumber, context: nil,
                                characters: expected, charactersIgnoringModifiers: expected,
                                isARepeat: event.isARepeat, keyCode: event.keyCode)
    }

    private static func layoutCharacter(keyCode: UInt16) -> String? {
        let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue()
            ?? TISCopyCurrentKeyboardInputSource()?.takeRetainedValue()
        guard let source,
              let raw = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(raw).takeUnretainedValue() as Data
        return data.withUnsafeBytes { buffer -> String? in
            guard let layout = buffer.baseAddress?.assumingMemoryBound(to: UCKeyboardLayout.self) else { return nil }
            var dead: UInt32 = 0
            var length = 0
            var chars = [UniChar](repeating: 0, count: 4)
            let status = UCKeyTranslate(layout, keyCode, UInt16(kUCKeyActionDown), 0, UInt32(LMGetKbdType()),
                                        OptionBits(kUCKeyTranslateNoDeadKeysBit), &dead, 4, &length, &chars)
            guard status == noErr, length > 0 else { return nil }
            return String(utf16CodeUnits: chars, count: length)
        }
    }

    /// Right after activation an input method such as Korean 2-Set can be selected while the
    /// keyboard layout still reads ABC. It switches to 2SetHangul a few dozen milliseconds later.
    /// Wait for that before the first key goes again. Later keys stay queued meanwhile.
    private static func awaitInputMethodLayout() {
        guard TISCopyInputMethodKeyboardLayoutOverride() == nil,
              let mode = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue(),
              let raw = TISGetInputSourceProperty(mode, kTISPropertyInputSourceType),
              (Unmanaged<CFString>.fromOpaque(raw).takeUnretainedValue() as String) == (kTISTypeKeyboardInputMode as String)
        else { return }
        let until = Date().addingTimeInterval(0.25)
        while TISCopyInputMethodKeyboardLayoutOverride() == nil, Date() < until {
            RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.01))
        }
    }

    /// A text field edits through the window's field editor. A text view edits itself.
    /// Typing in any field already counts, so focus never moves away from a field the user chose.
    private static func isEditing(_ input: NSView, in window: NSWindow) -> Bool {
        window.firstResponder is NSTextView || window.firstResponder === input
    }

    /// The buttons that actually dismiss the alert. The window can contain extra buttons
    /// that are not part of the alert, so a count of every NSButton is the wrong list.
    private static func alertButtons(in window: NSWindow) -> [NSButton] {
        if let front, front.window === window {
            return front.buttons
        }
        return allButtons(window)
    }

    /// Return clicks the button whose key equivalent is Return, which is the first button.
    @discardableResult
    static func clickDefault(in window: NSWindow) -> Bool {
        if clicking { return true }
        clicking = true
        defer { clicking = false }
        let found = alertButtons(in: window)
        buttonDump = found.map { "\($0.tag):\($0.title)" }.joined(separator: ",")
        let tagged = found.filter { $0.tag == 1000 }
        let button = tagged.first { !isCancelTitle($0.title) }
            ?? tagged.first
            ?? found.first { $0.keyEquivalent == "\r" }
        if let button {
            guard button.isEnabled else { return false }
            activate(button)
            return true
        }
        if let button = window.defaultButtonCell?.controlView as? NSButton, button.isEnabled {
            activate(button)
            return true
        }
        return false
    }

    /// Return on an empty field. The default button is disabled, so the key must not reach NSBeep.
    static func suppressesReturn(in window: NSWindow) -> Bool {
        let found = alertButtons(in: window)
        guard let button = found.first(where: { $0.tag == 1000 }) ?? found.first else { return false }
        return !button.isEnabled
    }

    /// Escape clicks the Cancel button, or the only button on a one-button alert.
    @discardableResult
    static func clickEscape(in window: NSWindow) -> Bool {
        if clicking { return true }
        clicking = true
        defer { clicking = false }
        let found = alertButtons(in: window)
        buttonDump = found.map { "\($0.tag):\($0.title)" }.joined(separator: ",")
        if let cancel = found.first(where: { $0.tag == 1001 && isCancelTitle($0.title) })
            ?? found.first(where: { isCancelTitle($0.title) }) {
            activate(cancel)
            return true
        }
        if let cancel = found.first(where: { $0.keyEquivalent == "\u{1b}" }) {
            activate(cancel)
            return true
        }
        if found.count == 1 {
            activate(found[0])
            return true
        }
        // Cancel is the default on this alert, so Escape closes it too.
        if let cancel = found.first(where: { $0.tag == 1000 && isCancelTitle($0.title) }) {
            activate(cancel)
            return true
        }
        return false
    }

    /// A click on an alert button, including one the window server delivered. performClick
    /// does not always end the modal, so the modal is stopped with the button's response.
    @discardableResult
    static func press(_ button: NSButton) -> Bool {
        guard let front else { return false }
        let match = front.buttons.first { $0 === button || (!$0.title.isEmpty && $0.title == button.title) }
        guard let match else { return false }
        activate(match)
        return true
    }

    /// Click the alert button. performClick does not always end the modal for a button
    /// titled Cancel, so stop the modal with that button's response if it is still up.
    private static func activate(_ button: NSButton) {
        noteClick(button)
        let tag = button.tag
        button.performClick(nil)
        guard NSApp.modalWindow != nil, tag >= 1000 else { return }
        NSApp.stopModal(withCode: NSApplication.ModalResponse(rawValue: tag))
    }

    /// Record the button, then clear its key equivalent so performClick cannot post that key
    /// back into the monitor and activate the other button.
    private static func noteClick(_ button: NSButton) {
        lastClickedTitle = button.title
        clickLog.append(button.title)
        button.keyEquivalent = ""
    }

    static func isCancelTitle(_ title: String) -> Bool {
        title == "Cancel" || title == "취소" || title == T.t("menu.githubCancel") || title == T.t("menu.logoKeep")
    }

    /// Save and open panels handle their own Return and Escape.
    static func passesEscapeThrough(eventWindow: NSWindow?, keyWindow: NSWindow?, modalWindow: NSWindow?) -> Bool {
        eventWindow is NSSavePanel || keyWindow is NSSavePanel || modalWindow is NSSavePanel
    }

    private static func buttons(in view: NSView?) -> [NSButton] {
        guard let view else { return [] }
        var found: [NSButton] = []
        if let button = view as? NSButton { found.append(button) }
        for sub in view.subviews { found.append(contentsOf: buttons(in: sub)) }
        return found
    }

    /// Alert buttons can sit in the frame around the content view, not only inside it.
    private static func allButtons(_ window: NSWindow) -> [NSButton] {
        var found: [NSButton] = []
        var seen = Set<ObjectIdentifier>()
        func add(_ view: NSView?) {
            for button in buttons(in: view) where seen.insert(ObjectIdentifier(button)).inserted {
                found.append(button)
            }
        }
        add(window.contentView)
        add(window.contentView?.superview)
        return found
    }

    /// The first editable single-line field or multi-line text view, such as Extra accounts' JSON.
    static func firstTextInput(in view: NSView?) -> NSView? {
        guard let view else { return nil }
        if let field = view as? NSTextField, field.isEditable { return field }
        if let text = view as? NSTextView, text.isEditable, !text.isFieldEditor { return text }
        for sub in view.subviews {
            if let input = firstTextInput(in: sub) { return input }
        }
        return nil
    }

    /// Save or Continue is the default. The other button is Cancel and answers Escape, in either language.
    static func armConfirmDefault(_ alert: NSAlert) {
        _ = alert.window
        guard alert.buttons.count > 1 else { return }
        alert.buttons[1].keyEquivalent = "\u{1b}"
        for button in alert.buttons { button.focusRingType = .default }
        focus(alert)
    }

    /// Cancel is the default button. Opening a page or copying a command does not run a sign-in.
    @MainActor
    private static func confirm(_ step: ConnectStep, name: String) -> Confirm {
        let alert = NSAlert()
        alert.messageText = name
        alert.alertStyle = .informational
        alert.icon = ServiceIcon.mark(step.id)
        if let command = step.command {
            alert.informativeText = T.t("connect.willRun", command)
            alert.addButton(withTitle: T.t("menu.githubCancel"))
            alert.addButton(withTitle: T.t("connect.continue"))
            NSApp.activate(ignoringOtherApps: true)
            armCancelDefault(alert)
            return run(alert) == .alertSecondButtonReturn ? .proceed : .cancel
        }
        if step.id == "grok" {
            alert.informativeText = T.t("connect.grokMissing")
        } else if let install = step.installCommand, let page = step.page {
            alert.informativeText = T.t("connect.notInstalled", name, install, page)
        } else if let install = step.installCommand {
            alert.informativeText = T.t("connect.notInstalledNoPage", name) + "\n\n" + install
        } else {
            alert.informativeText = T.t("connect.notInstalledNoPage", name)
        }
        alert.addButton(withTitle: T.t("menu.githubCancel"))
        if step.page != nil { alert.addButton(withTitle: T.t("connect.openPage")) }
        if step.installCommand != nil { alert.addButton(withTitle: T.t("connect.copyCommand")) }
        NSApp.activate(ignoringOtherApps: true)
        armCancelDefault(alert)
        let response = run(alert)
        let openedPage = step.page != nil && response == .alertSecondButtonReturn
        let copyIndex: NSApplication.ModalResponse = step.page != nil ? .alertThirdButtonReturn : .alertSecondButtonReturn
        if openedPage, let page = step.page, let url = URL(string: page) {
            NSWorkspace.shared.open(url)
        } else if response == copyIndex, let install = step.installCommand {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(install, forType: .string)
        }
        return .cancel
    }

    enum Started { case opened, alreadyOpen, unsupported, cancelled }

    /// Opens Terminal running the official sign-in, after a confirmation whose default is Cancel.
    /// A missing CLI is never installed. The dialog shows the command and the page instead.
    @MainActor
    static func start(_ id: String, name: String) -> Started {
        if isRunning(id) {
            NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Terminal").first?.activate()
            return .alreadyOpen
        }
        guard let step = ConnectCatalog.step(id: id, binaryPresent: Shell.which(stepBinary(id)) != nil) else {
            return .unsupported
        }
        switch confirm(step, name: name) {
        case .cancel: return .cancelled
        case .proceed: break
        }
        guard step.command != nil else { return .cancelled }
        let plan = Plan(title: T.t("connect.signInTitle", name), script: script(for: step))
        let fm = FileManager.default
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        try? fm.removeItem(at: url(id, "failed"))
        let q = { (u: URL) in "\"" + u.path + "\"" }
        let work = dir.appendingPathComponent("workspace")
        let phosphor = Bundle.main.executablePath ?? CommandLine.arguments[0]
        // Each step is visible; nothing is hidden from the user. The CLI exiting proves nothing,
        // so the script ends by asking Phosphor itself to read the usage with the new login.
        let body = """
            #!/bin/zsh -l
            echo $$ > \(q(url(id, "pid")))
            trap 'rm -f \(q(url(id, "pid")))' EXIT
            # Run from an empty folder: agent CLIs ask whether to trust the current directory,
            # and that question shouldn't be about the user's home folder.
            mkdir -p \(q(work)) && cd \(q(work))
            clear
            print -P "%B\(plan.title)%b  ·  \(T.t("connect.startedBy"))"
            echo
            (
            \(plan.script)
            )
            echo
            echo "\(T.t("connect.checking", name))"
            for i in 1 2 3 4; do
              out="$(\(q(URL(fileURLWithPath: phosphor))) --check \(id) 2>&1)" && {
                print -P "%B$out%b"; echo; echo "\(T.t("connect.closeWindow"))"; exit 0; }
              sleep 3
            done
            print -r -- "$out" > \(q(url(id, "failed")))
            print -P "%B$out%b"
            echo
            echo "\(T.t("connect.notYet"))"
            """
        do {
            let file = url(id, "command")
            try body.write(to: file, atomically: true, encoding: .utf8)
            try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: file.path)
            try Date().description.write(to: url(id, "started"), atomically: true, encoding: .utf8)
            NSWorkspace.shared.open(file)
        } catch { return .unsupported }
        return .opened
    }

    private static func url(_ id: String, _ ext: String) -> URL { dir.appendingPathComponent("\(id).\(ext)") }

    /// The sign-in window for `id` is still running (its script wrote a pid and hasn't exited).
    static func isRunning(_ id: String) -> Bool {
        guard let text = try? String(contentsOf: url(id, "pid"), encoding: .utf8),
              let pid = pid_t(text.trimmingCharacters(in: .whitespacesAndNewlines)) else { return false }
        if kill(pid, 0) == 0 { return true }
        try? FileManager.default.removeItem(at: url(id, "pid"))   // stale
        return false
    }

    /// The reason the post-sign-in check failed, once the script has given up.
    static func failure(_ id: String) -> String? {
        (try? String(contentsOf: url(id, "failed"), encoding: .utf8))?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "✗ ", with: "")
    }

    /// Providers with a sign-in started in the last 15 minutes; Phosphor polls them quickly.
    static var pending: [String] {
        let fm = FileManager.default
        let files = (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        return files.filter { $0.pathExtension == "started" }.compactMap { url in
            let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
            if Date().timeIntervalSince(date) > 900 { try? fm.removeItem(at: url); return nil }
            return url.deletingPathExtension().lastPathComponent
        }
    }

    static func finish(_ id: String) {
        try? FileManager.default.removeItem(at: url(id, "started"))
        try? FileManager.default.removeItem(at: url(id, "failed"))
    }

    /// Opens the official key page and a secure field. The key is stored only after one
    /// documented call accepts it, and it is never drawn.
    @MainActor
    static func editKey(_ id: String, saved: @escaping () -> Void) {
        guard let spec = ProviderCatalog.spec(id) else { return }
        let pageURL: URL? = {
            if case .apiKey(let raw, _) = ServiceConnect.kind(for: id) { return URL(string: raw) }
            return nil
        }()
        let ask = NSAlert()
        ask.messageText = spec.name
        ask.icon = ServiceIcon.mark(id)
        let admin = id == "openai-api" || id == "anthropic-api"
        ask.informativeText = T.t(admin ? "connect.adminKey" : "connect.keyConfirm", pageURL?.absoluteString ?? spec.name)
        ask.addButton(withTitle: T.t("menu.githubCancel"))
        ask.addButton(withTitle: T.t("connect.continue"))
        NSApp.activate(ignoringOtherApps: true)
        armCancelDefault(ask)
        guard run(ask) == .alertSecondButtonReturn else { return }
        if let pageURL { NSWorkspace.shared.open(pageURL) }
        let alert = NSAlert()
        alert.messageText = spec.name
        alert.icon = ServiceIcon.mark(id)
        alert.informativeText = id == "higgsfield" ? T.t("menu.higgsfieldHelp") : T.t("menu.keyHelp")
        alert.addButton(withTitle: T.t("menu.githubSave"))
        alert.addButton(withTitle: T.t("menu.githubCancel"))
        armConfirmDefault(alert)
        let field = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 320, height: 24))
        alert.accessoryView = field
        guard run(alert) == .alertFirstButtonReturn else { return }
        let secret = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        field.stringValue = ""
        guard !secret.isEmpty else { return }
        Task { @MainActor in
            do {
                try await APIKeys.store(spec, secret: secret)
            } catch {
                noteFailure(T.t("connect.keySaveFailed"))
                return
            }
            if let why = await KeyCheck.validate(id: id, token: secret) {
                await APIKeys.delete(spec)
                noteFailure(why)
                return
            }
            Prefs.shared.setDisplay(id, .always)
            saved()
        }
    }

    @MainActor
    static func editSubscription(_ id: String, saved: @escaping () -> Void) {
        guard let spec = ProviderCatalog.spec(id) else { return }
        let alert = NSAlert()
        alert.messageText = spec.name
        alert.icon = ServiceIcon.mark(id)
        alert.informativeText = T.t(id == "replit" ? "menu.replitPlanHelp" : "menu.planHelp")
        alert.addButton(withTitle: T.t("menu.githubSave"))
        alert.addButton(withTitle: T.t("menu.githubCancel"))
        armConfirmDefault(alert)
        let note = Prefs.shared.subscription(for: id)
        let plan = NSTextField(frame: NSRect(x: 0, y: 28, width: 320, height: 24))
        plan.placeholderString = T.t(id == "replit" ? "menu.replitPlanHint" : "menu.planName")
        plan.stringValue = note.plan
        let renewal = NSTextField(frame: NSRect(x: 0, y: 0, width: 320, height: 24))
        renewal.placeholderString = T.t("menu.renewalDate")
        renewal.stringValue = note.renewal
        let box = NSView(frame: NSRect(x: 0, y: 0, width: 320, height: 52))
        box.addSubview(plan)
        box.addSubview(renewal)
        alert.accessoryView = box
        guard let values = confirmText(alert, fields: [plan, renewal]) else { return }
        Prefs.shared.setSubscription(id: id, plan: values[0], renewal: values.count > 1 ? values[1] : "")
        Prefs.shared.setDisplay(id, .always)
        saved()
    }

    @MainActor
    private static func noteFailure(_ message: String) {
        let alert = NSAlert()
        alert.messageText = T.surface(message)
        alert.informativeText = T.t("connect.keyRejected")
        alert.addButton(withTitle: T.t("menu.githubCancel"))
        run(alert)
    }
}

/// Disables Save while every field is blank, including after the user deletes the text.
final class NonEmptyGate: NSObject, NSTextFieldDelegate {
    weak var button: NSButton?
    let fields: [NSTextField]

    init(button: NSButton?, fields: [NSTextField]) {
        self.button = button
        self.fields = fields
        super.init()
        for field in fields { field.delegate = self }
        NotificationCenter.default.addObserver(self, selector: #selector(changed(_:)), name: NSControl.textDidChangeNotification, object: nil)
    }

    func controlTextDidChange(_ obj: Notification) { apply() }

    @objc private func changed(_ note: Notification) {
        guard let field = note.object as? NSTextField, fields.contains(where: { $0 === field }) else { return }
        apply()
    }

    func apply() {
        let filled = fields.contains { !$0.stringValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        button?.isEnabled = filled
        guard let window = button?.window, let title = button?.title else { return }
        func walk(_ view: NSView) {
            if let live = view as? NSButton, live.title == title { live.isEnabled = filled }
            view.subviews.forEach(walk)
        }
        if let content = window.contentView {
            walk(content)
            if let host = content.superview { walk(host) }
        }
    }
}

/// The first Hide explains how to show the panel again. It is not a modal: a blocking alert
/// stayed on screen after Show, and Return did nothing while Finder was front.
enum HideHint {
    static let shownKey = "hideHintShown"
    static let windowID = "HideHint"
    static let seconds: TimeInterval = 4
    private static var panel: NSPanel?
    private static var hideTimer: Timer?
    private static let owner = HintOwner()

    static var isShowing: Bool { panel?.isVisible == true }

    /// A visible window with this id. A closed panel can linger in `NSApp.windows` until it is released.
    static var isListed: Bool {
        NSApp.windows.contains { $0.identifier?.rawValue == windowID && $0.isVisible }
    }

    static var message: String {
        panel?.contentView?.subviews.compactMap { $0 as? NSTextField }.map(\.stringValue).joined(separator: "\n") ?? ""
    }

    /// Center of OK, in AppKit screen coordinates, so a posted click can hit it.
    static var screenFrame: NSRect? { panel?.frame }
    static var windowNumber: Int { panel?.windowNumber ?? 0 }

    /// Same steps the header click takes before it posts: mouse events on, window in front.
    static func prepareClick() -> String {
        guard let panel else { return "hint prepare: no window" }
        panel.ignoresMouseEvents = false
        panel.orderFrontRegardless()
        let frame = panel.frame
        let point = NSPoint(x: frame.midX, y: frame.midY)
        let owner = NSWindow.windowNumber(at: point, belowWindowWithWindowNumber: 0)
        let local = panel.convertPoint(fromScreen: point)
        let hit = panel.contentView?.hitTest(local)
        let line = String(format: "opaque=%d ignores=%d level=%d key=%d style=%lu owner=%d hint=%d hit=%@",
                          panel.isOpaque ? 1 : 0, panel.ignoresMouseEvents ? 1 : 0,
                          panel.level.rawValue, panel.isKeyWindow ? 1 : 0,
                          panel.styleMask.rawValue, owner, panel.windowNumber,
                          hit.map { String(describing: type(of: $0)) } ?? "nil")
        NSLog("Phosphor hint prepare %@", line)
        return line
    }

    /// A point the window server actually assigns to this note. The frame center can belong to the HUD.
    static var okPoint: NSPoint? {
        guard let panel else { return nil }
        let frame = panel.frame
        let candidates = [
            NSPoint(x: frame.midX, y: frame.midY),
            NSPoint(x: frame.maxX - 30, y: frame.midY),
            NSPoint(x: frame.minX + 24, y: frame.midY),
            NSPoint(x: frame.midX, y: frame.minY + 16)
        ]
        return candidates.first {
            NSWindow.windowNumber(at: $0, belowWindowWithWindowNumber: 0) == panel.windowNumber
        } ?? candidates[0]
    }

    static func present(defaults: UserDefaults = .standard) {
        dismiss()
        let text = "\(T.t("menu.hideHintTitle"))\n\(T.t("menu.hideHint"))"
        let width: CGFloat = 460
        let height: CGFloat = 96
        let hint = HintPanel(contentRect: NSRect(x: 0, y: 0, width: width, height: height),
                             styleMask: [.borderless, .nonactivatingPanel],
                             backing: .buffered, defer: false)
        hint.identifier = NSUserInterfaceItemIdentifier(windowID)
        hint.isFloatingPanel = true
        hint.level = .floating
        hint.hidesOnDeactivate = false
        hint.isOpaque = false
        hint.backgroundColor = .clear
        hint.hasShadow = true
        hint.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        hint.acceptsMouseMovedEvents = true
        hint.ignoresMouseEvents = false
        hint.isReleasedWhenClosed = false
        let chrome = HintChrome(frame: NSRect(x: 0, y: 0, width: width, height: height))
        let label = HintLabel(frame: NSRect(x: 16, y: 16, width: width - 108, height: height - 32))
        label.stringValue = text
        label.isBezeled = false
        label.isEditable = false
        label.isSelectable = false
        label.drawsBackground = false
        label.cell?.wraps = true
        label.textColor = .labelColor
        let button = HintButton(title: T.t("menu.ok"), target: owner, action: #selector(HintOwner.ok(_:)))
        button.frame = NSRect(x: width - 84, y: 32, width: 68, height: 28)
        button.bezelStyle = .rounded
        chrome.addSubview(label)
        chrome.addSubview(button)
        hint.contentView = chrome
        if let screen = NSScreen.main?.visibleFrame {
            hint.setFrame(NSRect(x: screen.midX - width / 2, y: screen.maxY - height - 28,
                                 width: width, height: height), display: true)
        }
        hint.orderFrontRegardless()
        hint.makeKey()
        panel = hint
        defaults.set(true, forKey: shownKey)
        hideTimer = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { _ in
            dismiss()
        }
    }

    static func dismiss() {
        hideTimer?.invalidate()
        hideTimer = nil
        let doomed = NSApp.windows.compactMap { $0 as? HintPanel }
        panel = nil
        for hint in doomed {
            // close() must not release the window. ARC still holds it, and a second
            // release in the timer or mouse event crashes.
            hint.isReleasedWhenClosed = false
            hint.ignoresMouseEvents = true
            hint.orderOut(nil)
        }
        DispatchQueue.main.async {
            for hint in doomed {
                hint.isReleasedWhenClosed = false
                hint.close()
            }
        }
    }
}

private final class HintOwner: NSObject {
    @objc func ok(_ sender: Any?) { HideHint.dismiss() }
}

private final class HintChrome: NSView {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor.windowBackgroundColor.withAlphaComponent(0.94).cgColor
    }

    required init?(coder: NSCoder) { nil }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? {
        for view in subviews.reversed() {
            let local = view.convert(point, from: self)
            if let hit = view.hitTest(local) { return hit }
        }
        return bounds.contains(point) ? self : nil
    }

    override func mouseDown(with event: NSEvent) {
        NSLog("Phosphor hint mouseDown chrome window=%d", window?.windowNumber ?? -1)
        HideHint.dismiss()
    }
}

private final class HintLabel: NSTextField {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

private final class HintButton: NSButton {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// Reading the button through Accessibility must not click OK.
    override func accessibilityPerformPress() -> Bool { false }

    override func mouseDown(with event: NSEvent) {
        NSLog("Phosphor hint mouseDown button window=%d", window?.windowNumber ?? -1)
        HideHint.dismiss()
    }
}

/// Return and Escape close the note when the key is delivered to it. Command-Shift-M stays the only system hotkey.
private final class HintPanel: NSPanel {
    override var canBecomeKey: Bool { true }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown {
            let hit = contentView?.hitTest(event.locationInWindow)
            NSLog("Phosphor hint sendEvent mouseDown window=%d loc=(%.0f,%.0f) hit=%@",
                  windowNumber, event.locationInWindow.x, event.locationInWindow.y,
                  hit.map { String(describing: type(of: $0)) } ?? "nil")
            // The HUD does this too: super.sendEvent drops the first press on an inactive panel.
            hit?.mouseDown(with: event)
            return
        }
        super.sendEvent(event)
    }

    override func mouseDown(with event: NSEvent) {
        NSLog("Phosphor hint mouseDown panel window=%d", windowNumber)
        HideHint.dismiss()
    }

    override func keyDown(with event: NSEvent) {
        let mods = event.modifierFlags.intersection([.command, .shift, .option, .control])
        if mods.isEmpty, event.keyCode == 53 || event.keyCode == 36 {
            HideHint.dismiss()
            return
        }
        super.keyDown(with: event)
    }
}

/// Command-Shift-M registered with the system. No NSEvent global monitor: that needs Input Monitoring.
final class ShowHotKey {
    static let shared = ShowHotKey()
    private static let signature = OSType(0x50485350)
    private static let showID: UInt32 = 1

    private(set) var isInstalled = false
    private var handlerInstalled = false
    private var hotKey: EventHotKeyRef?
    var onPress: () -> Void = {}

    func install() {
        installHandler()
        guard !isInstalled else { return }
        let id = EventHotKeyID(signature: Self.signature, id: Self.showID)
        let status = RegisterEventHotKey(UInt32(kVK_ANSI_M), UInt32(cmdKey | shiftKey), id,
                                         GetApplicationEventTarget(), 0, &hotKey)
        isInstalled = status == noErr && hotKey != nil
        NSLog("Phosphor hotkey RegisterEventHotKey status=%d installed=%d", status, isInstalled ? 1 : 0)
    }

    private func installHandler() {
        guard !handlerInstalled else { return }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let pointer = Unmanaged.passUnretained(self).toOpaque()
        // InstallApplicationEventHandler is a header inline, so it has no linkable symbol.
        _ = InstallEventHandler(GetApplicationEventTarget(), { _, _, userData in
            guard let userData else { return noErr }
            let key = Unmanaged<ShowHotKey>.fromOpaque(userData).takeUnretainedValue()
            // The hot key arrives on the main thread, including while another app is front.
            key.onPress()
            return noErr
        }, 1, &spec, pointer, nil)
        handlerInstalled = true
    }
}

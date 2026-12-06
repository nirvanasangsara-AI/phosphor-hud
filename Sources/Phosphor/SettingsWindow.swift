import AppKit
import SwiftUI
import PhosphorCore

/// The window Command-comma opens. It is a real window, not another copy of the menu.
@MainActor
enum SettingsWindow {
    private static var window: NSWindow?

    private static let closer = WindowCloser()

    static func show(store: UsageStore) {
        Connect.holdHUDKey()
        if let window {
            orderKey(window)
            return
        }
        let host = NSHostingController(rootView: SettingsForm(store: store))
        let window = NSWindow(contentViewController: host)
        window.styleMask = [.titled, .closable]
        window.identifier = NSUserInterfaceItemIdentifier("PhosphorSettings")
        window.isReleasedWhenClosed = false
        window.level = .statusBar
        window.delegate = closer
        window.setContentSize(NSSize(width: 420, height: 460))
        window.center()
        self.window = window
        retitle()
        Connect.activateFront()
        orderKey(window)
    }

    static func retitle() {
        let title = T.t("menu.settings")
            .replacingOccurrences(of: "…", with: "")
            .replacingOccurrences(of: "...", with: "")
        window?.title = title
    }

    /// Activation from accessory status lands on a later turn. Wait until this window is key.
    private static func orderKey(_ window: NSWindow) {
        let deadline = Date().addingTimeInterval(0.8)
        while Date() < deadline {
            Connect.activateFront()
            window.makeKeyAndOrderFront(nil)
            if window.isKeyWindow { return }
            RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.05))
        }
    }
}

/// Lets the HUD take key again after Settings closes.
private final class WindowCloser: NSObject, NSWindowDelegate {
    func windowWillClose(_ notification: Notification) {
        Connect.releaseHUDKey(closing: notification.object as? NSWindow)
    }

    func windowDidClose(_ notification: Notification) {
        Connect.releaseHUDKey(closing: notification.object as? NSWindow)
        DispatchQueue.main.async { Connect.releaseHUDKey() }
    }
}

private struct SettingsForm: View {
    @ObservedObject var store: UsageStore
    @ObservedObject private var prefs = Prefs.shared

    var body: some View {
        Form {
            Picker(T.t("menu.language"), selection: $prefs.language) {
                Text(T.t("lang.english")).tag(AppLanguage.english.rawValue)
                Text(T.t("lang.korean")).tag(AppLanguage.korean.rawValue)
                Text(T.t("lang.system")).tag(AppLanguage.system.rawValue)
            }
            Toggle(T.t("menu.compact"), isOn: $prefs.compact)
            Toggle(T.t("menu.simpleView"), isOn: $prefs.simpleView)
            Toggle(T.t("menu.clickThrough"), isOn: $prefs.clickThrough)
            Toggle(T.t("menu.chart"), isOn: $prefs.showChart)
            Toggle(T.t("menu.alertSound"), isOn: $soundOn)
                .onAppear { soundOn = store.alertSettings.soundEnabled }
                .onChange(of: soundOn) { _, on in
                    var settings = store.alertSettings
                    settings.soundEnabled = on
                    store.alertSettings = settings
                    SettingsWindow.retitle()
                }
            Picker(T.t("menu.collapse"), selection: collapseMode) {
                Text(T.t("menu.collapsePin")).tag(CollapseMode.pin.rawValue)
                Text(T.t("menu.collapseDouble")).tag(CollapseMode.doubleClick.rawValue)
                Text(T.t("menu.collapseAuto")).tag(CollapseMode.auto.rawValue)
            }
            LabeledContent(T.t("menu.opacity")) {
                Slider(value: $prefs.opacity, in: 0.3...1)
            }
        }
        .padding(20)
        .frame(width: 420)
        .onChange(of: prefs.language) { _, _ in SettingsWindow.retitle() }
    }

    @State private var soundOn = false

    private var collapseMode: Binding<String> {
        Binding(get: { prefs.collapse.mode.rawValue }, set: { raw in
            guard let mode = CollapseMode(rawValue: raw) else { return }
            CollapseInput.send(.choose(mode))
        })
    }
}

import AppKit
import Testing
@testable import Phosphor

@Suite @MainActor struct AlertDefaultTests {
    @Test func cancelIsTheReturnButton() {
        let alert = NSAlert()
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Continue")
        Connect.armCancelDefault(alert)
        #expect(alert.buttons.first?.keyEquivalent == "\r")
        #expect(alert.buttons.dropFirst().allSatisfy { $0.keyEquivalent != "\r" })
        #expect(alert.window.defaultButtonCell === alert.buttons.first?.cell)
    }
}

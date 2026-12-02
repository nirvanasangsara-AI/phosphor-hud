import AppKit
import Testing
@testable import Phosphor

@Suite struct SimpleViewTests {
    @Test func compactViewStartsOffAndRemembersAChoice() {
        let name = "phosphor-simple-view-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        #expect(Prefs.restoredSimpleView(defaults) == false)
        defaults.set(true, forKey: Prefs.simpleViewKey)
        #expect(Prefs.restoredSimpleView(defaults) == true)
        defaults.set(false, forKey: Prefs.simpleViewKey)
        #expect(Prefs.restoredSimpleView(defaults) == false)
    }

    @Test func shortcutIsCommandShiftJ() {
        #expect(KeyChord.isSimpleView([.command, .shift], "j"))
        #expect(KeyChord.isSimpleView([.command, .shift], "J"))
        #expect(!KeyChord.isSimpleView([.control], " "))
        #expect(!KeyChord.isSimpleView([.command, .shift], "m"))
        #expect(!KeyChord.isSimpleView([.command], "j"))
    }

    @Test func standardShortcutsDoNotUseControlSpaceOrSystemHide() {
        #expect(KeyChord.isMenu([.command, .shift], "m"))
        #expect(KeyChord.isSettings(.command, ","))
        #expect(KeyChord.isClose(.command, "w"))
        #expect(KeyChord.isQuit(.command, "q"))
        #expect(KeyChord.isEscape([], "\u{1b}"))
        #expect(!KeyChord.isClose(.command, "h"))
        #expect(!KeyChord.isSettings([.control], " "))
        #expect(!KeyChord.isMenu([.control], " "))
        #expect(!KeyChord.isQuit([.control], " "))
    }

    @Test func soonestQuotaIsTheLineAndLiveIsIgnored() {
        let soon = Date(timeIntervalSince1970: 1_700_000_000)
        let later = soon.addingTimeInterval(86_400)
        let live = UsageWindow.meter("LIVE", used: 0, unit: "date")
        let week = UsageWindow(label: "7D", usedPercent: 10, resetsAt: later, windowSeconds: 7 * 86_400)
        let session = UsageWindow(label: "5H", usedPercent: 40, resetsAt: soon, windowSeconds: 5 * 3_600)
        let reading = SimpleReading.of(windows: [live, week, session])
        #expect(reading.text == "60%")
        #expect(reading.bar == 60)
        #expect(reading.resetsAt == soon)
    }

    @Test func aBalanceReplacesThePercent() {
        let when = Date(timeIntervalSince1970: 1_700_000_000)
        let credits = UsageWindow.balance("CREDITS", left: 25, total: 100, unit: "credits", resetsAt: when)
        let reading = SimpleReading.of(windows: [credits])
        #expect(reading.bar == 25)
        #expect(reading.text.contains("25"))
        #expect(reading.resetsAt == when)
    }

    @Test func anEpochInACardIsADate() {
        let text = DetailFacts.replaceEpochs("renewed 1700000000")
        #expect(!text.contains("1700000000"))
        #expect(text.contains("renewed "))
    }

    @Test func aMissingKeyIsNotAConnection() {
        let snap = KeyedBalanceWindows.needsKey(ProviderInfo.lookup("heygen"))
        #expect(!snap.isConnected)
        if case .unavailable(let why) = snap.state { #expect(why == "API key needed") }
        else { Issue.record("a service with no key should be unavailable") }
    }

    @Test func svgBytesAreRecognizedByTypeOrMarkup() {
        let markup = Data("<svg xmlns=\"http://www.w3.org/2000/svg\"></svg>".utf8)
        #expect(Logos.isSVG(markup, contentType: nil))
        #expect(Logos.isSVG(Data("not".utf8), contentType: "image/svg+xml"))
        #expect(!Logos.isSVG(Data([0x89, 0x50, 0x4E, 0x47]), contentType: "image/png"))
    }

    @Test func aPlanOnlyRowKeepsTheRenewalCountdown() {
        let when = Date(timeIntervalSince1970: 1_700_000_000)
        let renew = UsageWindow.meter("RENEW", used: 0, unit: "date", resetsAt: when)
        let reading = SimpleReading.of(windows: [renew])
        #expect(reading.text == "—")
        #expect(reading.bar == nil)
        #expect(reading.resetsAt == when)
    }
}

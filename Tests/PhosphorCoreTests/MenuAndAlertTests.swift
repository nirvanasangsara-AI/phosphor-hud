import Foundation
import Testing
@testable import PhosphorCore

@Suite struct MenuAndAlertTests {
    @Test func notificationTogglesSurviveTheJsonFile() throws {
        var settings = AlertSettings()
        settings.warnEnabled = false
        settings.billEnabled = false
        let data = try JSONEncoder().encode(settings)
        let loaded = AlertSettings.decode(data)
        #expect(loaded.warnEnabled == false)
        #expect(loaded.billEnabled == false)
        #expect(loaded.criticalEnabled == true)
        #expect(loaded.resetEnabled == true)
    }

    @Test func savedGitHubLoginStaysListedBesideTheCurrentLogin() {
        let same = GHAuthAccounts.listed(saved: "nirvanasangsara-AI", known: ["nirvanasangsara-AI"], current: "nirvanasangsara-AI")
        #expect(same == ["nirvanasangsara-AI"])
        let onlySaved = GHAuthAccounts.listed(saved: "nirvanasangsara-AI", known: [], current: nil)
        #expect(onlySaved == ["nirvanasangsara-AI"])
    }

    @Test func koreanHudStringsAreKoreanAndEnglishOnesAreEnglish() {
        #expect(L10n.text("hud.monthly", language: .korean) == "월간")
        #expect(L10n.text("hud.live", language: .korean) == "실시간")
        #expect(L10n.text("hud.monthly", language: .english) == "Monthly")
        #expect(!L10n.text("hud.chartCost", language: .english).unicodeScalars.contains { $0.value >= 0xAC00 })
        #expect(L10n.text("time.daysHours", language: .korean, "3", "23") == "3일 23시")
        #expect(L10n.text("menu.collapse", language: .english) == "Collapse")
        #expect(L10n.text("menu.collapse", language: .korean) == "접기")
        #expect(L10n.text("menu.providers", language: .english) == "Visible services")
        #expect(L10n.text("menu.showResetTicker", language: .korean) == "리셋 소식")
        #expect(L10n.text("menu.showResetTicker", language: .english) == "Reset news")
    }
}

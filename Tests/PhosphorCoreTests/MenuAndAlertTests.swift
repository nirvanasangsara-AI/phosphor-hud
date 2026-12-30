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
        #expect(L10n.text("menu.showResetTicker", language: .korean) == "리셋 소식 표시")
        #expect(L10n.text("menu.showResetTicker", language: .english) == "Show reset news")
        #expect(L10n.chrome("5H", language: .korean) == "5시간")
        #expect(L10n.chrome("7D", language: .korean) == "7일")
        #expect(L10n.chrome("EXTRA", language: .korean) == "추가")
        #expect(L10n.chrome("tokens", language: .korean) == "토큰")
        #expect(L10n.chrome("Usage", language: .korean) == "사용량")
        #expect(L10n.chrome("VRAM", language: .korean) == "VRAM")
        #expect(L10n.chrome("Antigravity CLI not installed", language: .korean) == "Antigravity CLI 설치 안 됨")
        #expect(L10n.chrome("7D FABLE", language: .korean) == "7일 FABLE")
        #expect(L10n.chrome("CHAT", language: .korean) == "채팅")
        #expect(L10n.chrome("LIVE", language: .korean) == "실시간")
        #expect(L10n.chrome("RENEW", language: .korean) == "갱신")
        #expect(L10n.chrome("Gemini app (web)", language: .korean) == "Gemini 앱 (웹)")
        #expect(L10n.chrome("Web only · read https://kimi.ai into billing-screens.json", language: .korean).contains("웹 전용"))
        #expect(UsageChartModel.weekdayLetter("2026-12-06", tz: TimeZone(identifier: "UTC")!, korean: true) == "일")
        #expect(L10n.chrome("5H", language: .english) == "5H")
        #expect(L10n.chrome("Set $DEVIN_API_KEY or Keychain item “Phosphor: devin”", language: .korean)
                == "환경 변수 $DEVIN_API_KEY 또는 키체인 Phosphor: devin 설정")
        #expect(GHAuthAccounts.mark(saved: "", login: "nirvanasangsara-AI", isCurrentRow: true))
        #expect(!GHAuthAccounts.mark(saved: "", login: "nirvanasangsara-AI", isCurrentRow: false))
        #expect(!GHAuthAccounts.mark(saved: "nirvanasangsara-AI", login: "nirvanasangsara-AI", isCurrentRow: true))
        #expect(GHAuthAccounts.mark(saved: "nirvanasangsara-AI", login: "nirvanasangsara-AI", isCurrentRow: false))
    }
}

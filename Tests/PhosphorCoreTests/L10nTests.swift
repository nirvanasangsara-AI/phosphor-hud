import Foundation
import Testing
@testable import PhosphorCore

@Suite struct L10nTests {
    @Test func defaultEnglishPreferenceIgnoresSystemKorean() {
        let resolved = AppLanguage.english.resolve(preferredLanguages: ["ko-KR", "en-US"])
        #expect(resolved == .english)
        #expect(L10n.text("forecast.measuring", language: .english, preferredLanguages: ["ko-KR"])
                == "measuring pace")
    }

    @Test func koreanPreferenceUsesKoreanCopy() {
        #expect(L10n.text("forecast.measuring", language: .korean) == "속도 측정 중")
        #expect(L10n.text("forecast.noSession", language: .korean) == "활성 세션 없음")
        #expect(L10n.text("forecast.limitReached", language: .korean) == "▲ 한도 도달")
    }

    @Test func systemFollowsPreferredLanguages() {
        #expect(AppLanguage.system.resolve(preferredLanguages: ["ko-KR"]) == .korean)
        #expect(AppLanguage.system.resolve(preferredLanguages: ["en-US", "ko"]) == .english)
        #expect(AppLanguage.system.resolve(preferredLanguages: ["ja-JP"]) == .english)
        #expect(L10n.text("forecast.steady", language: .system, preferredLanguages: ["ko"]) == "안정")
        #expect(L10n.text("forecast.steady", language: .system, preferredLanguages: ["en"]) == "steady")
    }

    @Test func privateRankBadgeFitsANarrowHUD() {
        #expect(L10n.text("dev.rankPrivateBadge", language: .english) == "private · reference")
        #expect(L10n.text("dev.rankPrivateBadge", language: .korean) == "비공개 · 참고용")
        #expect(L10n.tablesMatch)
        #expect(!L10n.text("menu.hideHint", language: .english).contains("Dock"))
        #expect(!L10n.text("menu.hideHint", language: .korean).contains("Dock"))
        #expect(L10n.text("raid.offline", language: .korean) == "오프라인")
    }

    @Test func burnRateLinesLocalizePlaceholders() {
        let en = L10n.text("forecast.limit", language: .english, "15:20", "1h 21m")
        #expect(en == "▲ limit 15:20 · in 1h 21m")
        let ko = L10n.text("forecast.limit", language: .korean, "15:20", "1시간 21분")
        #expect(ko == "▲ 한도 15:20 · 1시간 21분 후")
        #expect(L10n.text("forecast.atReset", language: .korean, "83") == "리셋 시 ≈ 83%")
        #expect(L10n.text("forecast.steadyAtReset", language: .english, "72") == "steady · ≈ 72% at reset")
    }

    @Test func countdownAndClockFollowLanguage() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let in90m = now.addingTimeInterval(90 * 60)
        #expect(L10n.countdown(to: in90m, now: now, language: .english) == "1h 30m")
        #expect(L10n.countdown(to: in90m, now: now, language: .korean) == "1시 30분")
        #expect(L10n.countdown(to: now.addingTimeInterval(-10), now: now, language: .korean) == "지금")
        let tomorrow = now.addingTimeInterval(26 * 3600)
        let enClock = L10n.clock(tomorrow, now: now, language: .english)
        let koClock = L10n.clock(tomorrow, now: now, language: .korean)
        #expect(enClock != koClock)
        #expect(koClock.contains(":") )
    }

    @Test func koreaPendingFollowsTheLanguageMode() {
        let ko = L10n.text("dev.rankKoreaPending", language: .korean, "29", "4000", "58154", "7")
        let en = L10n.text("dev.rankKoreaPending", language: .english, "29", "4000", "58154", "7")
        let system = L10n.text("dev.rankKoreaPending", language: .system, preferredLanguages: ["ko-KR"], "29", "4000", "58154", "7")
        #expect(ko.contains("한국 순위 준비 중"))
        #expect(ko.contains("7%"))
        #expect(!ko.contains("Korea rank"))
        #expect(en.contains("Korea rank is not ready yet"))
        #expect(en.contains("7%"))
        #expect(!en.contains("한국"))
        #expect(system == ko)
        #expect(L10n.text("dev.rankKoreaPendingEmpty", language: .korean) == "한국 순위 준비 중. 이번 주 파일에 한국 표본이 없습니다.")
        #expect(L10n.text("hud.loading", language: .korean) == "불러오는 중…")
        #expect(L10n.text("hud.loading", language: .english) == "Loading…")
        #expect(L10n.text("dev.rankCollecting", language: .korean) == "주간 자료 수집 중")
        #expect(L10n.text("dev.rankCollecting", language: .english) == "Collecting this week's data")
        #expect(!L10n.text("dev.rankCollecting", language: .english).contains("주간"))
        #expect(!L10n.text("dev.rankWithheld", language: .korean).contains("withheld"))
        #expect(L10n.text("dev.rankWithheld", language: .english).contains("withheld"))
        #expect(L10n.text("dev.rankKoreaPendingEmpty", language: .english).contains("no Korea sample"))
    }

    @Test func englishAndKoreanTablesHaveTheSameKeys() {
        #expect(L10n.tablesMatch)
        #expect(L10n.text("logs.priceMissing", language: .english) == "price table not loaded · retrying")
        #expect(L10n.text("logs.priceBanner", language: .korean).contains("가격표"))
        #expect(L10n.text("dev.thisWeek", language: .english, "18") == "This week 18 PRs")
        #expect(L10n.text("logs.unpriced", language: .english, "12") == "12 tokens unpriced")
        #expect(L10n.text("lang.english", language: .korean) == "영어")
        #expect(L10n.text("theme.clean", language: .korean) == "클린")
        #expect(L10n.text("theme.raid", language: .english) == "Raid Frames")
        #expect(L10n.chrome("7D FABLE", language: .korean) == "7일 FABLE")
        #expect(L10n.chrome("Pro", language: .korean) == "프로")
        #expect(L10n.chrome("API key needed", language: .korean) == "API 키 필요")
        #expect(L10n.text("menu.collapse", language: .english) == "Collapse")
        #expect(L10n.text("menu.collapsePin", language: .english) == "Pin")
        #expect(L10n.text("hidden.title", language: .english) == "Services to show")
        #expect(L10n.text("sub.keyNeeded", language: .english) == "API key needed")
        #expect(L10n.text("sub.keyNeeded", language: .korean) == "API 키 필요")
        #expect(L10n.text("menu.collapsePin", language: .korean) == "고정")
        #expect(L10n.text("menu.collapseDouble", language: .korean) == "더블클릭")
        #expect(L10n.text("menu.collapseAuto", language: .korean) == "자동")
    }

    @Test func englishModeNormalizesCodexUsageResetTitle() {
        #expect(L10n.creditTitle("사용량 초기화", language: .english) == "Usage Reset")
        #expect(L10n.creditTitle("  사용량 초기화  ", language: .english) == "Usage Reset")
        #expect(L10n.creditTitle("Usage Reset", language: .korean) == "사용량 리셋")
        #expect(L10n.creditTitle("사용량 초기화", language: .korean) == "사용량 리셋")
        #expect(L10n.creditTitle("Guest passes", language: .english) == "Guest passes")
    }

    @Test func tokenWaitMarkerRecognizesNewAndLegacyPrefixes() {
        #expect(L10n.isTokenWaitMarker("token-refresh-waiting expired 1700000000"))
        #expect(L10n.isTokenWaitMarker("토큰 갱신 대기 · 로컬 로그 유지 · leftover"))
        #expect(!L10n.isTokenWaitMarker("cached:1700000000"))
        #expect(!L10n.isTokenWaitMarker("from local logs"))
    }
}

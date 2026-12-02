import Foundation

/// In-app language preference. English is the default; "system" follows macOS preferred languages.
public enum AppLanguage: String, CaseIterable, Sendable {
    case english
    case korean
    case system

    /// Resolve to a concrete language. "system" becomes Korean when a `ko` locale is preferred, otherwise English.
    public func resolve(preferredLanguages: [String] = Locale.preferredLanguages) -> ResolvedLanguage {
        switch self {
        case .english: return .english
        case .korean: return .korean
        case .system:
            // First preferred language wins, matching macOS's primary locale.
            if let first = preferredLanguages.first, first.lowercased().hasPrefix("ko") { return .korean }
            return .english
        }
    }
}

public enum ResolvedLanguage: String, Sendable {
    case english
    case korean

    var locale: Locale {
        switch self {
        case .english: return Locale(identifier: "en_US")
        case .korean: return Locale(identifier: "ko_KR")
        }
    }
}

/// UI copy for menus, settings, and burn-rate / depletion descriptions. Placeholders are `{0}`, `{1}`, …
public enum L10n {
    public static func text(_ key: String, language: AppLanguage, preferredLanguages: [String] = Locale.preferredLanguages,
                            _ args: String...) -> String {
        text(key, language: language, preferredLanguages: preferredLanguages, args)
    }

    public static func text(_ key: String, language: AppLanguage, preferredLanguages: [String] = Locale.preferredLanguages,
                            _ args: [String]) -> String {
        text(key, resolved: language.resolve(preferredLanguages: preferredLanguages), args)
    }

    public static func text(_ key: String, resolved: ResolvedLanguage, _ args: [String] = []) -> String {
        var s = table[resolved]?[key] ?? table[.english]?[key] ?? key
        for (i, a) in args.enumerated() {
            s = s.replacingOccurrences(of: "{\(i)}", with: a)
        }
        return s
    }

    public static func clock(_ date: Date, now: Date = Date(), language: AppLanguage,
                             preferredLanguages: [String] = Locale.preferredLanguages) -> String {
        clock(date, now: now, resolved: language.resolve(preferredLanguages: preferredLanguages))
    }

    public static func ago(_ date: Date, now: Date = Date(), language: AppLanguage,
                           preferredLanguages: [String] = Locale.preferredLanguages) -> String {
        ago(date, now: now, resolved: language.resolve(preferredLanguages: preferredLanguages))
    }

    public static func ago(_ date: Date, now: Date = Date(), resolved: ResolvedLanguage) -> String {
        let seconds = max(0, Int(now.timeIntervalSince(date)))
        if seconds < 45 { return text("ticker.now", resolved: resolved) }
        if seconds < 3600 { return text("ticker.minutes", resolved: resolved, ["\(max(1, seconds / 60))"]) }
        if seconds < 86_400 { return text("ticker.hours", resolved: resolved, ["\(max(1, seconds / 3600))"]) }
        return text("ticker.days", resolved: resolved, ["\(max(1, seconds / 86_400))"])
    }

    public static func clock(_ date: Date, now: Date = Date(), resolved: ResolvedLanguage) -> String {
        let f = DateFormatter()
        f.locale = resolved.locale
        f.dateFormat = Calendar.current.isDate(date, inSameDayAs: now) ? "HH:mm" : "EEE HH:mm"
        return f.string(from: date)
    }

    public static func countdown(to date: Date?, now: Date = Date(), language: AppLanguage,
                                 preferredLanguages: [String] = Locale.preferredLanguages) -> String {
        countdown(to: date, now: now, resolved: language.resolve(preferredLanguages: preferredLanguages))
    }

    public static func countdown(to date: Date?, now: Date = Date(), resolved: ResolvedLanguage) -> String {
        guard let date else { return "" }
        let s = Int(date.timeIntervalSince(now))
        if s <= 0 { return text("time.now", resolved: resolved) }
        let d = s / 86400, h = (s % 86400) / 3600, m = (s % 3600) / 60
        if d > 0 { return text("time.daysHours", resolved: resolved, ["\(d)", "\(h)"]) }
        if h > 0 { return text("time.hoursMinutes", resolved: resolved, ["\(h)", "\(m)"]) }
        return text("time.minutes", resolved: resolved, ["\(m)"])
    }

    public static func displayDetail(_ raw: String, language: AppLanguage,
                                     preferredLanguages: [String] = Locale.preferredLanguages) -> String {
        let resolved = language.resolve(preferredLanguages: preferredLanguages)
        if raw.hasPrefix("l10n:"), let key = raw.split(separator: ":", maxSplits: 1).last {
            return text(String(key), resolved: resolved)
        }
        if raw.hasPrefix("unpriced:") {
            return text("logs.unpriced", resolved: resolved, [String(raw.dropFirst(9))])
        }
        return raw
    }

    /// Korean mode keeps product names (Claude, Codex, VRAM) and environment-variable names,
    /// and translates the surrounding words. English mode returns the text unchanged.
    public static func chrome(_ raw: String, language: AppLanguage,
                              preferredLanguages: [String] = Locale.preferredLanguages) -> String {
        guard language.resolve(preferredLanguages: preferredLanguages) == .korean else { return raw }
        if let hit = koSurface[raw] { return hit }
        let notInstalled = " not installed"
        if raw.hasSuffix(notInstalled) {
            return String(raw.dropLast(notInstalled.count)) + " 설치 안 됨"
        }
        let notConnected = " not connected"
        if raw.hasSuffix(notConnected) {
            return String(raw.dropLast(notConnected.count)) + " 연결 안 됨"
        }
        if raw.hasPrefix("Set $"), let split = raw.range(of: " or Keychain item ") {
            let env = raw[raw.index(raw.startIndex, offsetBy: 4)..<split.lowerBound]
            let item = trimQuotes(String(raw[split.upperBound...]))
            return "환경 변수 \(env) 또는 키체인 \(item) 설정"
        }
        if raw.hasPrefix("Set Keychain item ") {
            let item = trimQuotes(String(raw.dropFirst("Set Keychain item ".count)))
            return "키체인 \(item) 설정"
        }
        if raw.hasSuffix(" not logged in") {
            return String(raw.dropLast(" not logged in".count)) + " 로그인 안 됨"
        }
        if raw.hasSuffix(" not signed in") {
            return String(raw.dropLast(" not signed in".count)) + " 로그인 안 됨"
        }
        if raw.hasPrefix("Web only · read "), raw.hasSuffix(" into billing-screens.json") {
            let mid = raw.dropFirst("Web only · read ".count).dropLast(" into billing-screens.json".count)
            return "웹 전용 · \(mid) 내용을 billing-screens.json에 넣으세요"
        }
        if raw.hasPrefix("Installed ("), let end = raw.range(of: ")") {
            let inner = raw[raw.index(after: raw.firstIndex(of: "(")!)..<end.lowerBound]
            if raw.contains("no usage API") {
                return "설치됨 (\(inner)) · 사용량 API 없음. 결제 화면은 마우스를 올리면 보입니다"
            }
        }
        if let label = windowLabel(raw) { return label }
        return raw
    }

    /// "5H" -> "5시간", "7D FABLE" -> "7일 FABLE". The model name after the window stays as written.
    private static func windowLabel(_ raw: String) -> String? {
        let words = ["CHAT": "채팅", "COMPL": "완성", "LIVE": "실시간", "RENEW": "갱신",
                     "PREMIUM": "프리미엄", "MONTH": "월", "SESS": "세션", "USAGE": "사용량",
                     "CREDITS": "크레딧", "LEFT": "잔여"]
        if let hit = words[raw] { return hit }
        let digits = raw.prefix(while: { $0.isNumber })
        guard !digits.isEmpty else { return nil }
        let n = String(digits)
        let rest = String(raw.dropFirst(digits.count))
        if rest == "H" { return n + "시간" }
        if rest == "D" { return n + "일" }
        if rest == "M" { return n + "분" }
        if rest == "D TOK" { return n + "일 토큰" }
        if rest == "D EST" { return n + "일 추정" }
        if rest.hasPrefix("H ") { return n + "시간 " + String(rest.dropFirst(2)) }
        if rest.hasPrefix("D ") { return n + "일 " + String(rest.dropFirst(2)) }
        return nil
    }

    private static func trimQuotes(_ raw: String) -> String {
        var s = raw
        while s.first == "“" || s.first == "\"" { s.removeFirst() }
        while s.last == "”" || s.last == "\"" { s.removeLast() }
        return s
    }

    /// True when the English and Korean tables define the same keys.
    public static var tablesMatch: Bool { Set(en.keys) == Set(ko.keys) }

    /// Language-agnostic token-wait marker, plus the pre-localization Korean prefix.
    public static func isTokenWaitMarker(_ message: String) -> Bool {
        message.hasPrefix("token-refresh-waiting") || message.hasPrefix("토큰 갱신 대기")
    }

    public static func staleText(_ raw: String, now: Date = Date(), language: AppLanguage,
                                 preferredLanguages: [String] = Locale.preferredLanguages) -> String {
        let resolved = language.resolve(preferredLanguages: preferredLanguages)
        if raw.hasPrefix("cached:"), let t = TimeInterval(raw.dropFirst(7)) {
            return text("stale.cached", resolved: resolved, [clock(Date(timeIntervalSince1970: t), now: now, resolved: resolved)])
        }
        if raw == "logs" { return text("stale.logs", resolved: resolved) }
        return raw
    }

    /// Known API credit titles (e.g. Codex "사용량 초기화") shown in the selected language.
    public static func creditTitle(_ raw: String, language: AppLanguage,
                                   preferredLanguages: [String] = Locale.preferredLanguages) -> String {
        let resolved = language.resolve(preferredLanguages: preferredLanguages)
        let n = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let key = creditTitleKeys[n] ?? creditTitleKeys[n.lowercased()] {
            return text(key, resolved: resolved)
        }
        return raw
    }
}

private let koSurface: [String: String] = [
    "Usage": "사용량",
    "tokens": "토큰",
    "cost": "비용",
    "credits": "크레딧",
    "EXTRA": "추가",
    "TODAY": "오늘",
    "EST": "추정",
    "LIM": "한도",
    "VRAM": "VRAM",
    "key in Keychain": "키체인에 키 있음",
    "subscription note": "구독 메모",
    "Grok Bot app not installed": "Grok Bot 앱 설치 안 됨",
    "GitHub CLI (gh) not installed": "GitHub CLI (gh) 설치 안 됨",
    "Gemini app (web)": "Gemini 앱 (웹)",
    "Google AI credits (Flow/Whisk/Veo)": "Google AI 크레딧 (Flow/Whisk/Veo)",
    "Installed · no token usage in its logs (30 days)": "설치됨 · 로그에 30일 토큰 사용이 없습니다",
    "Scanning local logs…": "로컬 로그를 살펴보는 중…",
    "No usage API · plan/price from its billing screen (hover)": "사용량 API 없음 · 요금제와 가격은 결제 화면에서 읽습니다",
    "Turned on · not found on this Mac": "켬 · 이 Mac에서 찾지 못함",
    "local logs": "로컬 로그",
    "API · this month": "API · 이번 달",
    "Free tier": "무료 구간",
    "API key needed": "API 키 필요",
    "not installed": "설치되지 않음",
    "Pro": "프로",
    "Plus": "플러스",
    "Team": "팀",
    "Free": "무료",
    "Premium": "프리미엄",
    "Business": "비즈니스",
    "Pay as you go": "쓴 만큼 결제",
    "This key cannot read cost. Paste an admin key.": "이 키로는 비용을 읽을 수 없습니다. 관리자 키를 붙여 넣으세요.",
]

private let table: [ResolvedLanguage: [String: String]] = [
    .english: en,
    .korean: ko,
]

/// Aliases used by provider APIs, keyed as stored (or lowercased for Latin titles).
private let creditTitleKeys: [String: String] = [
    "사용량 초기화": "credit.usageReset",
    "usage reset": "credit.usageReset",
]

private let en: [String: String] = [
    // Forecast / depletion
    "forecast.limit": "▲ limit {0} · in {1}",
    "forecast.atReset": "≈ {0}% at reset",
    "forecast.rateOnly": "+{0}%/h",
    "forecast.steadyAtReset": "steady · ≈ {0}% at reset",
    "forecast.steady": "steady",
    "forecast.measuring": "measuring pace",
    "forecast.limitReachedIn": "▲ limit reached · in {0}",
    "forecast.limitReached": "▲ limit reached",
    "forecast.noSession": "no active session",
    "forecast.rate": "+{0}%/h",
    "forecast.rateIdle": "0%/h",
    "pace.ahead": "{0} points ahead of pace — you're burning fast.",
    "pace.under": "{0} points under pace — you have room.",
    "pace.on": "Right on pace.",
    "pace.help": "Pace marker: spreading usage evenly over this window, you'd be at {0}% by now. You're at {1}%. {2}",
    "fact.today": "Today {0}",
    "fact.todayUnknown": "Today unavailable",
    "fact.balance": "Balance {0}",
    "fact.balanceUnknown": "Balance unavailable",
    "row.limitWarm": "On track to finish under the limit",
    "row.limitHot": "On track to hit the limit early",
    "sparkline.help": "Last 7 days",
    "sparkline.access": "Weekly trend",
    "raid.outBy": "Out by {0}",
    "log.runsDry": "{0} {1} runs dry at {2}",
    "time.now": "now",
    "time.daysHours": "{0}d {1}h",
    "time.hoursMinutes": "{0}h {1}m",
    "time.minutes": "{0}m",
    "amount.ofLeft": "{0} of {1} left",
    "amount.left": "{0} left",
    "hud.live": "live",
    "hud.minutesAgo": "{0}m ago",
    "hud.monthly": "Monthly",
    "hud.priceRead": "price read for {0} of {1}",
    "hud.monthlyHelp": "Sum of the monthly prices each service reported. A missing price is left out.",
    "hud.noServices": "No services yet. Sign in to Claude, Codex, or Gemini, or add a service file.",
    "unused.fold": "{0} unused services",
    "hud.off": "off",
    "hud.billingScreen": "billing screen {0}",
    "hud.until": "until {0}",
    "hud.chartTokens": "Tokens · 14 days",
    "hud.chartCost": "API-equivalent cost · 14 days",
    "hud.chartHelp": "Show or hide the 14-day usage chart",
    "hud.chartToggle": "Switch between tokens and estimated API-equivalent cost",
    "hud.readingLogs": "Reading local logs… (the first scan can take a few minutes)",
    "hud.noUsage": "No usage",
    "hud.today": "Today",
    "hud.seven": "7D",
    "hud.thirty": "30D",
    "hud.connectHelp": "Opens {0}'s official sign-in. Phosphor connects when it finishes.",
    "row.installed": "Installed",
    "row.loaded": "Running",
    "row.models": "{0} models",
    "row.inRam": "{0} in memory",
    "row.localFree": "Local · free",
    "dev.commits": "commits",
    "dev.commitsHelp": "GitHub commits in the last 7 days / last 30 days",
    "dev.roi": "ROI {0}x",
    "dev.perPR": "{0}/PR",
    "dev.tokPerPR": "{0} tok/PR",
    "dev.reading": "Reading GitHub activity…",
    "dev.waiting": "GitHub activity: waiting for gh",
    "dev.elite": "{0} · {1} PR/wk (benchmark >2.0)",
    "dev.band": "{0} · {1} PR/wk (benchmark {2})",
    "dev.tier.Elite": "Elite",
    "dev.tier.Good": "Good",
    "dev.tier.Fair": "Fair",
    "dev.tier.Needs focus": "Needs focus",
    "dev.apiValue": "API-equivalent value",
    "dev.efficiency": "Efficiency ({0}D local logs)",

    // Stale / token wait (display only; internal markers stay English)
    "stale.cached": "cached {0} · waiting for token refresh · local logs kept",
    "stale.logs": "from local logs · waiting for token refresh · local logs kept",
    "stale.help": "Waiting for token refresh · local logs active. Claude Code renews its own token the next time it runs; Phosphor does not write that Keychain item. These bars are the last live reading or local log usage.",
    "status.signedIn": "signed in",
    "raid.signedIn": "Signed in",

    // Hide / settings (HUD)
    "hide.action": "Hide — {0}",
    "hide.actionNamed": "Hide — {0}",
    "hide.button": "Hide",
    "hide.help": "Hide this service (restore from Show hidden services)",
    "hidden.count": "Hidden services {0}",
    "hidden.help": "Show hidden services and turn any of them back on",
    "hidden.title": "Services to show",
    "hidden.body": "Auto shows a service only after recent non-zero use: a quota above 0%, tokens in the last 30 days, API spend, or a model loaded in Ollama. A login file, an install, or a billing-screen reading is not enough.",
    "service.auto": "Auto",
    "service.always": "Always show",
    "service.hidden": "Hidden",
    "hidden.badge": "Hidden",
    "ollama.installed": "installed · models on disk",
    "ollama.loaded": "running · currently loaded in memory",
    "logs.apiEquivalent": "API-equivalent from local logs",
    "logs.unpriced": "{0} tokens unpriced",
    "logs.priceMissing": "price table not loaded · retrying",
    "chart.thisMac": "this Mac",
    "chart.allMacs": "all Macs",
    "logs.priceBanner": "Price table not loaded · retrying",
    "logs.bundledPrices": "bundled prices ({0})",
    "dev.thisWeek": "This week {0} PRs",
    "dev.today": "today {0}",
    "dev.todayPace": "today {0} · {1}× avg",
    "dev.weekPace": "{0}× avg",
    "dev.summary": "30d {0} · {1}/day · ~{2}/wk",
    "dev.teamMark": "Team baseline",
    "dev.rank": "Personal top {0}%",
    "dev.rankAround": "Around the top 1%",
    "dev.rankWithin": "Within the top 1%",
    "dev.rankNext": "Next {0}% · {1}/wk · +{2}",
    "dev.rankAsOf": "Rank as of {0}",
    "dev.rankHelp": "Public pull requests you opened in 7 days, compared with human GitHub accounts that opened at least one public pull request that week ({0}). The date is when this table was measured, not the usage chart.",
    "dev.rankPrivate": "{0} · includes private · reference only",
    "dev.rankPrivateUnknown": "{0} · private count unavailable",
    "dev.rankPrivateHelp": "Your private pull requests are counted by gh on this Mac. The comparison sample, 55,265 human accounts, counts public pull requests only, so this percent is not on the same basis.",
    "menu.privatePRs": "Include private PRs in rank",
    "menu.rankBasis": "Rank basis",
    "menu.rankWorld": "Worldwide",
    "menu.rankKorea": "Korea",
    "dev.rankKoreaBasis": "People whose profile lists Korea · {0}",
    "dev.rankKoreaPending": "Korea rank is not ready yet. {0} profiles list Korea, {1} profiles looked up, {3}% of {2} authors this week. No percent until cached profiles cover 80% of this week's authors.",
    "dev.rankKoreaPendingEmpty": "Korea rank is not ready yet. This week's file has no Korea sample.",
    "dev.rankChecking": "Checking",
    "dev.rankCollecting": "Collecting this week's data",
    "hud.loading": "Loading…",
    "dev.rankWithheld": "This week's file is not a full public-PR count, so the percent is withheld.",
    "menu.update": "Update",
    "menu.devinKey": "Devin API key…",
    "menu.devinKeySaved": "Devin API key saved",
    "menu.devinKeyTitle": "Devin API key",
    "menu.devinKeyHelp": "Paste a Devin personal access token or API key. Phosphor stores it in the Keychain and never shows the key.",
    "menu.keyHelp": "Paste the API key. Phosphor stores it in the Keychain and never shows it. Without a key this row stays at API key needed.",
    "connect.keyRejected": "The key was not saved. Check it on the page that just opened and try again.",
    "devin.acuUnavailable": "ACU total unavailable",
    "devin.limitUnavailable": "Plan limit unavailable",
    "devin.remainingUnavailable": "Plan remaining unavailable",
    "devin.resetUnavailable": "Billing reset unavailable",
    "devin.acuDetail": "ACU on sessions started in this window",
    "devin.legend": "on the row",
    "chart.onTheRow": "on the row",
    "menu.apiKeys": "API keys",
    "menu.keySaved": "saved",
    "sub.liveUnavailable": "Live numbers unavailable",
    "sub.renewalUnset": "Renewal date not set",
    "sub.resetUnavailable": "Reset unavailable",
    "sub.creditUnavailable": "Credit balance unavailable",
    "sub.balanceUnavailable": "Balance unavailable",
    "sub.limitUnavailable": "Limit unavailable",
    "sub.quotaUnavailable": "Quota unavailable",
    "sub.usageUnavailable": "Usage unavailable",
    "sub.keyNeeded": "API key needed",
    "menu.planTitle": "Plan",
    "menu.planHelp": "Type the plan name and the renewal date. Phosphor cannot read this service's balance, so those numbers stay unavailable.",
    "menu.planName": "Plan name",
    "menu.renewalDate": "Renewal date",
    "menu.higgsfieldHelp": "Paste the Higgsfield key id and secret as id:secret. Phosphor stores it in the Keychain and never shows it. Usage cost can be read. The credit balance cannot.",
    "update.checking": "Checking for updates…",
    "update.current": "Up to date",
    "update.available": "{0} available",
    "update.installing": "Installing {0}…",
    "update.failed": "Update failed",
    "update.offline": "Phosphor couldn't reach GitHub. Open the release page and download Phosphor.dmg.",
    "update.notWritable": "Phosphor can't replace itself in this folder. Open the release page and drag Phosphor to Applications.",
    "update.noAsset": "The latest release has no Phosphor.zip. Open the release page.",
    "update.replaceFailed": "The new app couldn't be installed. Open the release page and drag Phosphor to Applications.",
    "update.openPage": "Open release page",
    "chart.sessionsUnknown": "Sessions unavailable",
    "chart.timeUnknown": "Time range unavailable",
    "chart.costUnknown": "cost unavailable",
    "chart.tokens": "in {0} · out {1} · cache {2}",
    "dev.thirty": "30d {0} PRs · avg {1}/wk",
    "dev.updated": "updated {0}",
    "dev.clickRefresh": "Click to refresh GitHub counts",
    "dev.unknownAccount": "GitHub account @{0} was not found",
    "dev.localRoots": "Local git commits (your email, {0} repos, not deduped with GitHub). Roots: {1}. 7D {2} · 30D {3}",
    "menu.githubAccount": "GitHub account: @{0}",
    "menu.githubAccountUnset": "GitHub account…",
    "menu.githubAccountTitle": "GitHub account",
    "menu.githubAccountHelp": "Leave blank to use the account gh is signed in as. Phosphor never reads token files.",
    "menu.githubSave": "Save",
    "menu.githubCancel": "Cancel",
    "menu.githubCurrent": "Use current gh login",
    "menu.githubOther": "Other account…",
    "menu.repoRoots": "Local repo folders…",
    "menu.repoRootsReset": "Reset repo folders to defaults",
    "credit.usageReset": "Usage Reset",

    // Menu / settings
    "menu.services": "Services",
    "menu.display": "Display",
    "menu.activity": "Activity",
    "menu.about": "About",
    "menu.logs": "Logs",
    "menu.hideHUD": "Hide HUD",
    "menu.showHUD": "Show HUD",
    "menu.refreshNow": "Refresh now",
    "menu.theme": "Theme",
    "menu.openThemes": "Open themes folder…",
    "menu.compact": "Show compact rows",
    "menu.simpleView": "Compact view",
    "menu.collapse": "Collapse",
    "menu.collapsePin": "Pin",
    "menu.collapseDouble": "Double-click",
    "menu.collapseAuto": "Automatic",
    "collapse.pinHelp": "Keep the panel open. Click again to restore the previous collapse mode.",
    "collapse.unpinHelp": "Unpin",
    "menu.opacity": "Opacity",
    "menu.clickThrough": "Use click-through (hold ⌥ to move)",
    "menu.language": "Language",
    "lang.english": "English",
    "lang.korean": "한국어",
    "lang.system": "System (macOS)",
    "theme.clean": "Clean",
    "theme.retro": "Retro CRT · Amber",
    "theme.matrix": "Matrix",
    "theme.glasses": "Glasses HUD · Green Mono",
    "theme.raid": "Raid Frames",
    "menu.visibleServices": "Visible services",
    "menu.resetWindowSize": "Reset window size (auto-fit)",
    "menu.connect": "Connect {0}…",
    "menu.installedOnMac": "Installed on this Mac",
    "menu.notFound": "Not found",
    "menu.notInstalled": "not installed",
    "menu.rescan": "Rescan installed tools",
    "menu.moreProviders": "More services ({0} of {1})",
    "menu.extraAccounts": "Extra accounts ({0})",
    "menu.editAccounts": "Edit extra accounts…",
    "menu.showUnavailable": "Show services without a connection",
    "menu.addCustom": "Add custom service…",
    "menu.customProvidersHelp": "Saving writes a sample ~/.config/phosphor/providers.json and shows it in Finder. Cancel leaves the folder unchanged.",
    "menu.resetOrder": "Reset order (drag ≡ on a row)",
    "menu.claudeResets": "Read Claude reset credits…",
    "menu.downloadLogos": "Download logos",
    "menu.removeLogos": "Remove logos",
    "menu.providers": "Visible services",
    "menu.chart": "Show usage chart (local logs)",
    "menu.devStats": "Show GitHub PRs & efficiency (gh, read-only)",
    "menu.showResetTicker": "Show reset news",
    "menu.includeRumors": "Include rumors",
    "menu.resetFeedURL": "Reset feed URL…",
    "menu.resetFeedTitle": "Reset feed URL",
    "menu.resetFeedHelp": "Leave blank to use the public status feeds. Paste a Cloudflare Worker /feed.json URL for posts and rumors.",
    "menu.iconColor": "Icon color",
    "menu.iconPace": "Pace (fill the quota by reset)",
    "menu.iconUsage": "Usage percent",
    "ticker.empty": "No usage-limit news",
    "ticker.rumor": "Rumor",
    "ticker.help": "Usage-limit reset news. Click to open the source.",
    "ticker.now": "now",
    "ticker.minutes": "{0}m",
    "ticker.hours": "{0}h",
    "ticker.days": "{0}d",
    "ticker.until": "until {0}",
    "menu.phoneSync": "Show phone sync (same Wi-Fi)…",
    "phone.title": "Phone sync",
    "phone.enable": "Share on this Wi-Fi",
    "phone.help": "Same Wi-Fi only. The phone stores a pairing token, not your logins. Off until you turn this on.",
    "phone.newCode": "New code",
    "phone.forget": "Forget phones",
    "phone.off": "Off",
    "menu.saveReceipt": "Save monthly receipt",
    "menu.warnAt": "Warning at {0}%",
    "menu.criticalAt": "Critical at {0}%",
    "menu.windowReset": "Quota window reset (once past {0}%)",
    "menu.billDue": "Bill due ({0} days before)",
    "menu.billDueOne": "Bill due ({0} day before)",
    "menu.creditExpiry": "Reset credit expiring ({0} days before)",
    "menu.editAlerts": "Edit alert thresholds…",
    "menu.notifications": "Notifications",
    "menu.billingStale": "Billing screens need a refresh: {0}",
    "menu.calendarExport": "Export calendar ({0} events)…",
    "menu.refreshEvery": "Refresh interval",
    "menu.every1": "1 min",
    "menu.every3": "3 min",
    "menu.every5": "5 min",
    "menu.every10": "10 min",
    "menu.launchAtLogin": "Launch at login",
    "menu.quit": "Quit Phosphor",
    "menu.hideProvider": "Hide service — {0}",
    "menu.setKeyEnv": "Set environment variable {0} or Keychain item “{1}”",
    "menu.setKeychain": "Set Keychain item “{0}”",
    "menu.bin": "bin {0}",
    "menu.app": "app {0}",
    "connect.willRun": "Phosphor will open Terminal and run this command:\n\n{0}\n\nA browser may open so you can sign in. Phosphor does not see the password.",
    "connect.notInstalled": "{0} is not installed. Phosphor will not install it.\n\nCommand:\n{1}\n\nPage:\n{2}",
    "connect.notInstalledNoPage": "{0} is not installed. Phosphor will not install it.\n\nInstall it from the vendor, then choose Connect again.",
    "connect.grokMissing": "The Grok CLI is not installed. Install it from xAI, then choose Connect again. Phosphor will not install it.",
    "connect.openPage": "Open page",
    "connect.copyCommand": "Copy command",
    "connect.continue": "Continue",
    "connect.keyConfirm": "Open this key page, then paste the key. Phosphor stores it in the Keychain and never shows it.\n\n{0}",
    "connect.copied": "Copied",
    "menu.kindSubscription": "subscription",
    "menu.kindAPI": "API billing",
    "menu.kindAdmin": "admin key",
    "menu.accountsHelp": "Extra Claude and Codex logins. Nothing is written until you press Save.",
    "menu.accountsProvider": "Provider (claude or codex)",
    "menu.accountsName": "Name",
    "menu.accountsPath": "Home or config folder",
    "menu.thresholdsHelp": "Alert thresholds. Nothing is written until you press Save.",
    "menu.warnPercent": "Warning at percent",
    "menu.criticalPercent": "Critical at percent",
    "menu.resetPercent": "Quota reset after percent",
    "menu.themesConfirm": "Open the themes folder? Phosphor will not create theme files.",
    "menu.exportEmpty": "There are no upcoming bills or credit dates to export.",
    "menu.exportPrompt": "Export calendar",
    "menu.claudeFound": "Claude reset credits: {0}",
    "menu.claudeNone": "Claude did not report any reset credits.",
    "menu.claudeError": "Could not read Claude reset credits.\n\n{0}",
    "connect.adminKey": "This is an admin key for cost, not a normal API key.\n\nOpen this page, then paste the key. Phosphor stores it in the Keychain and never shows it.\n\n{0}",
    "hud.show": "Show",
    "hud.connect": "Connect",
    "hud.perMonth": "/mo",
    "row.drag": "Drag to reorder",
    "group.expand": "Expand {0}",
    "group.collapse": "Collapse {0}",
    "group.googleHelp": "One {0} subscription for every surface below; counted once in the monthly total. Each surface still has its own separate meter.",
    "group.sharedHelp": "{0}. The subscription price is counted once. API billing stays on its own row.",
    "hud.chartWhereAll": "Combined from each Mac that has published a ledger. ",
    "hud.chartWhereOne": "This Mac only. ",
    "hud.chartTip": "Tokens counted from Claude Code / Codex / Gemini CLI / Cline / Roo Code logs, priced at API list rates (LiteLLM's public price table). Subscriptions don't bill this way: it shows what the same use would cost on the API. Models without a list price are counted but not priced. A tiny today bar is drawn taller so it stays visible; the Today number is the real amount.",
    "dev.pinClose": "Click again to close this card, or click outside it.",
    "dev.pinOpen": "Click the card to keep it open.",
    "dev.colToday": "today",
    "dev.col7": "7D",
    "dev.col30": "30D",
    "dev.prsMerged": "PRs merged",
    "dev.prsOpened": "PRs opened",
    "dev.commitsGH": "Commits (GitHub)",
    "dev.mergedWeek": "Merged PRs / week",
    "dev.commitsWeek": "Commits / week",
    "dev.weekOrder": "{0} (oldest → newest)",
    "dev.subsMonth": "Subscriptions / month",
    "dev.subROI": "Subscription ROI",
    "dev.costPR": "Cost per merged PR",
    "dev.apiPerPR": "API value per PR",
    "dev.tokensPR": "Tokens per PR",
    "dev.roiNote": "{0} (value ÷ {1}/30 of monthly spend)",
    "dev.costNote": "{0} (monthly spend ÷ 30D PRs)",
    "dev.tokensNote": "{0} tokens",
    "dev.notBoard": "Not a live leaderboard. GitHub counts via gh api search (your gh login). FX: open.er-api.com{0}. Updated {1}.",
    "dev.detailApi": "{0}. Tokens from local logs on this Mac, priced with the public list-price table. A subscription does not bill this amount.",
    "dev.detailSubs": "{0}. Sum of the monthly prices each connected service reported. A missing price is left out.",
    "dev.detailROI": "{0}. API-equivalent value divided by the part of the monthly subscription prices that falls in this window.",
    "dev.detailCost": "{0}. Monthly subscription total divided by merged pull requests in 30 days.",
    "dev.detailValue": "{0}. API-equivalent value divided by merged pull requests in this window.",
    "dev.detailTokens": "{0}. Local-log tokens divided by merged pull requests in this window.",
    "dev.gridMerged": "Pull requests GitHub search says this login merged. Columns are today, 7 days, and 30 days. Private repositories your gh login can see are included.",
    "dev.gridOpened": "Pull requests this login opened. The personal rank uses the public 7-day count unless Include private PRs is on.",
    "dev.gridCommits": "Commits GitHub search attributes to this login. Local git commits are counted separately and are not in these numbers.",
    "dev.weekHelp": "{0}. Four weeks, oldest on the left. Each number is that week's GitHub search count.",
    "card.pinClose": "Click again to close. Click outside the card to close it too.",
    "card.pinOpen": "Click the card to keep it open.",
    "card.stale": "{0}. Re-read the billing screen to update billing-screens.json.",
    "card.plan": "Plan",
    "card.monthlyPrice": "Monthly price",
    "card.free": "Free",
    "card.perMonth": "{0} / month",
    "card.nextBill": "Next bill",
    "card.credits": "Reset & refill credits",
    "card.expires": "expires {0}",
    "card.none": "None",
    "card.localLogs": "Counted from local session logs on this Mac. This is not a balance the provider reported.",
    "card.readFrom": "Read from: {0}",
    "card.screen": "* from {0} · last checked {1}",
    "card.screenDefault": "the service's settings screen",
    "card.couldnt": "Couldn't read: {0}",
    "card.notReported": "not reported",
    "card.missing": "{0} was not in the reading from {1}.",
    "card.from": "{0} from {1}.",
    "card.creditFrom": "{0}: {1}. From {2}.",
    "card.creditExpires": " Expires {0}.",
    "health.operational": "Operational",
    "health.maintenance": "Maintenance",
    "health.degraded": "Degraded",
    "health.partialOutage": "Partial outage",
    "health.majorOutage": "Major outage",
    "logs.weekLine": "Logs 7D: {0} tokens{1}{2}",
    "logs.weekMissing": "Logs 7D: {0} tokens · {1}",
    "logs.apiBit": " · ≈{0} API-equivalent",
    "logs.unpricedBit": " ({0} unpriced)",
    "menu.logoTitle": "Use official logos?",
    "menu.logoBody": "Phosphor doesn't ship other companies' logos. It can download each service's icon from its own website (claude.com, chatgpt.com, gemini.google.com, …) into ~/.config/phosphor/icons.\n\nYou can remove them any time from Services → Remove logos.",
    "menu.logoKeep": "Keep monograms",
    "alert.resetsIn": "Resets in {0}.",
    "alert.critical": "Critical (≥{0}%).",
    "alert.passed": "Passed {0}%.",
    "alert.at": "{0} {1} at {2}%",
    "alert.resetTitle": "{0} {1} reset",
    "alert.resetBody": "Back to {0}% used (was {1}%).",
    "alert.billTitle": "{0} bills {1}",
    "alert.renewsAt": "Renews at {0}.",
    "alert.renews": "Subscription renews.",
    "alert.creditTitle": "{0}: {1}{2} expires {3}",
    "alert.creditBody": "Use it before {0} runs out.",
    "alert.today": "today",
    "alert.tomorrow": "tomorrow",
    "alert.inDays": "in {0} days",
    "cal.renews": "{0} renews",
    "cal.expires": "{0}: {1}{2} expires",
    "stale.needs": "Needs refresh: {0}",
    "stale.billPassed": "next bill ({0}) has passed",
    "stale.old": "read {0} days ago",
    "stale.unknown": "no check date",
    "receipt.header": "PHOSPHOR · {0} · last 30 days",
    "receipt.counts": "PRs merged {0} · opened {1} · commits {2}",
    "receipt.velocity": "Velocity {0} PRs/wk · {1} commits/wk",
    "receipt.api": "API-equivalent value ({0}D logs) {1} · {2} tokens",
    "receipt.subs": "Subscriptions {0}/mo",
    "receipt.roi": "ROI {0}x",
    "receipt.per": " · {0}/PR",
    "receipt.bench": "{0} vs LinearB 2026 merge-frequency benchmark",
]

private let ko: [String: String] = [
    "forecast.limit": "▲ 한도 {0} · {1} 후",
    "forecast.atReset": "리셋 시 ≈ {0}%",
    "forecast.rateOnly": "+{0}%/h",
    "forecast.steadyAtReset": "안정 · 리셋 시 ≈ {0}%",
    "forecast.steady": "안정",
    "forecast.measuring": "속도 측정 중",
    "forecast.limitReachedIn": "▲ 한도 도달 · {0} 후",
    "forecast.limitReached": "▲ 한도 도달",
    "forecast.noSession": "활성 세션 없음",
    "forecast.rate": "+{0}%/h",
    "forecast.rateIdle": "0%/h",
    "pace.ahead": "고른 속도보다 {0}%p 빨라 소진이 빠릅니다.",
    "pace.under": "고른 속도보다 {0}%p 여유가 있습니다.",
    "pace.on": "고른 속도와 비슷합니다.",
    "pace.help": "속도(페이스) 표시: 이 창 동안 고르게 쓰면 지금은 {0}%여야 합니다. 현재 {1}%. {2}",
    "fact.today": "오늘 {0}",
    "fact.todayUnknown": "오늘 확인 불가",
    "fact.balance": "잔액 {0}",
    "fact.balanceUnknown": "잔액 확인 불가",
    "row.limitWarm": "한도를 남기고 끝날 흐름",
    "row.limitHot": "리셋 전에 한도에 닿을 흐름",
    "sparkline.help": "최근 7일",
    "sparkline.access": "주간 추이",
    "raid.outBy": "{0}까지 소진",
    "log.runsDry": "{0} {1} 한도 도달 시각 {2}",
    "time.now": "지금",
    "time.daysHours": "{0}일 {1}시",
    "time.hoursMinutes": "{0}시 {1}분",
    "time.minutes": "{0}분",
    "amount.ofLeft": "{1} 중 {0} 남음",
    "amount.left": "{0} 남음",
    "hud.live": "실시간",
    "hud.minutesAgo": "{0}분 전",
    "hud.monthly": "월간",
    "hud.priceRead": "가격 확인 {0}/{1}",
    "hud.monthlyHelp": "각 서비스가 알려 준 월 요금을 더한 값입니다. 가격을 못 읽은 서비스는 빼며, 추정하지 않습니다.",
    "hud.noServices": "아직 서비스가 없습니다. Claude, Codex, Gemini에 로그인하거나 서비스 파일을 추가하세요.",
    "unused.fold": "{0}개 미사용 서비스",
    "hud.off": "꺼짐",
    "hud.billingScreen": "결제 화면 {0}",
    "hud.until": "{0}까지",
    "hud.chartTokens": "토큰 · 14일",
    "hud.chartCost": "API 환산 비용 · 14일",
    "hud.chartHelp": "14일 사용량 차트를 보이거나 숨깁니다",
    "hud.chartToggle": "토큰과 API 환산 비용 사이를 바꿉니다",
    "hud.readingLogs": "로컬 로그를 읽는 중… (처음에는 몇 분 걸릴 수 있습니다)",
    "hud.noUsage": "사용량 없음",
    "hud.today": "오늘",
    "hud.seven": "7일",
    "hud.thirty": "30일",
    "hud.connectHelp": "{0} 공식 로그인을 엽니다. 끝나면 Phosphor가 연결을 확인합니다.",
    "row.installed": "설치",
    "row.loaded": "실행",
    "row.models": "모델 {0}개",
    "row.inRam": "메모리 {0}개",
    "row.localFree": "로컬 · 무료",
    "dev.commits": "커밋",
    "dev.commitsHelp": "GitHub 커밋, 최근 7일 / 최근 30일",
    "dev.roi": "ROI {0}배",
    "dev.perPR": "PR당 {0}",
    "dev.tokPerPR": "PR당 {0} 토큰",
    "dev.reading": "GitHub 활동을 읽는 중…",
    "dev.waiting": "GitHub 활동: gh를 기다리는 중",
    "dev.elite": "{0} · 주 {1} PR (기준 2.0 초과)",
    "dev.band": "{0} · 주 {1} PR (기준 {2})",
    "dev.tier.Elite": "최상위",
    "dev.tier.Good": "양호",
    "dev.tier.Fair": "보통",
    "dev.tier.Needs focus": "더 필요",
    "dev.apiValue": "API 환산 금액",
    "dev.efficiency": "효율 ({0}일 로컬 로그)",

    "stale.cached": "캐시 {0} · 토큰 갱신 대기 · 로컬 로그 유지",
    "stale.logs": "로컬 로그 · 토큰 갱신 대기 · 로컬 로그 유지",
    "stale.help": "토큰 갱신 대기 · 로컬 로그 유지. Claude Code가 다음에 실행될 때 토큰을 갱신합니다. Phosphor는 해당 키체인 항목을 쓰지 않습니다. 이 막대는 마지막 실시간 값 또는 로컬 로그 사용량입니다.",
    "status.signedIn": "로그인됨",
    "raid.signedIn": "로그인됨",

    "hide.action": "숨기기 — {0}",
    "hide.actionNamed": "숨기기 — {0}",
    "hide.button": "숨기기",
    "hide.help": "이 서비스를 숨깁니다 (숨긴 서비스 보기에서 다시 켤 수 있습니다)",
    "hidden.count": "숨긴 서비스 {0}",
    "hidden.help": "숨긴 서비스를 보고 다시 켭니다",
    "hidden.title": "표시할 서비스",
    "hidden.body": "자동은 최근에 실제로 쓴 서비스만 보여 줍니다. 한도가 0%보다 크거나, 최근 30일 로그에 토큰이 있거나, API 사용액이 있거나, Ollama에 모델이 올라와 있을 때입니다. 로그인 파일, 설치, 결제 화면 기록만으로는 나오지 않습니다.",
    "service.auto": "자동",
    "service.always": "항상 표시",
    "service.hidden": "숨김",
    "hidden.badge": "숨김",
    "ollama.installed": "설치됨 · 디스크의 모델",
    "ollama.loaded": "실행 중 · 메모리에 로드됨",
    "logs.apiEquivalent": "로컬 로그 기준 API 환산",
    "logs.unpriced": "가격 없는 토큰 {0}",
    "logs.priceMissing": "가격표를 불러오지 못함 · 다시 시도 중",
    "chart.thisMac": "이 Mac",
    "chart.allMacs": "모든 Mac",
    "logs.priceBanner": "가격표를 불러오지 못함 · 다시 시도 중",
    "logs.bundledPrices": "포함된 가격표 ({0})",
    "dev.thisWeek": "이번 주 PR {0}개",
    "dev.today": "오늘 {0}",
    "dev.todayPace": "오늘 {0} · 평균 {1}배",
    "dev.weekPace": "평균 {0}배",
    "dev.summary": "30일 {0} · 하루 {1} · 주 ~{2}",
    "dev.teamMark": "팀 기준",
    "dev.rank": "개인 상위 {0}%",
    "dev.rankAround": "상위 1% 안팎",
    "dev.rankWithin": "상위 1% 이내",
    "dev.rankNext": "다음 {0}% · {1}/주 · +{2}",
    "dev.rankAsOf": "순위 기준일 {0}",
    "dev.rankHelp": "최근 7일에 연 공개 풀 리퀘스트를, 그 주에 공개 풀 리퀘스트를 1개 이상 연 GitHub 계정과 비교한 순위입니다 ({0}). 날짜는 이 표의 측정일이며 사용량 차트가 아닙니다.",
    "dev.rankPrivate": "{0} · 비공개 포함 · 참고용",
    "dev.rankPrivateUnknown": "{0} · 비공개 확인 불가",
    "dev.rankPrivateHelp": "비공개 풀 리퀘스트는 이 Mac의 gh 로그인으로 셉니다. 비교 표본 55,265명은 공개 풀 리퀘스트만 세므로, 이 퍼센트는 같은 기준이 아닙니다.",
    "menu.privatePRs": "순위에 비공개 PR 포함",
    "menu.rankBasis": "순위 기준",
    "menu.rankWorld": "전 세계",
    "menu.rankKorea": "한국",
    "dev.rankKoreaBasis": "프로필에 한국 표기한 사람 기준 · {0}명",
    "dev.rankKoreaPending": "한국 순위 준비 중. 한국 표기 {0}명 · 조회 {1}명 · 이번 주 작성자 {2}명 중 {3}%. 작성자의 80%가 캐시에 쌓이기 전에는 퍼센트를 내지 않습니다.",
    "dev.rankKoreaPendingEmpty": "한국 순위 준비 중. 이번 주 파일에 한국 표본이 없습니다.",
    "dev.rankChecking": "확인 중",
    "dev.rankCollecting": "주간 자료 수집 중",
    "hud.loading": "불러오는 중…",
    "dev.rankWithheld": "이번 주 파일이 전체 공개 PR 집계가 아니라서 퍼센트를 표시하지 않습니다.",
    "menu.update": "업데이트",
    "menu.devinKey": "Devin API 키…",
    "menu.devinKeySaved": "Devin API 키 저장됨",
    "menu.devinKeyTitle": "Devin API 키",
    "menu.devinKeyHelp": "Devin 개인 액세스 토큰이나 API 키를 붙여 넣으세요. 키는 키체인에만 저장하고 화면에 표시하지 않습니다.",
    "menu.keyHelp": "API 키를 붙여 넣으세요. 키체인에만 저장하고 화면에 표시하지 않습니다. 키가 없으면 이 행은 API 키 필요로 남습니다.",
    "connect.keyRejected": "키를 저장하지 않았습니다. 방금 연 페이지에서 키를 확인한 뒤 다시 시도하세요.",
    "devin.acuUnavailable": "ACU 확인 불가",
    "devin.limitUnavailable": "요금제 한도 확인 불가",
    "devin.remainingUnavailable": "남은 한도 확인 불가",
    "devin.resetUnavailable": "리셋 시각 확인 불가",
    "devin.acuDetail": "이 기간에 시작한 세션의 ACU",
    "devin.legend": "행에 표시",
    "chart.onTheRow": "행에 표시",
    "menu.apiKeys": "API 키",
    "menu.keySaved": "저장됨",
    "sub.liveUnavailable": "실시간 수치 확인 불가",
    "sub.renewalUnset": "갱신일을 입력하지 않음",
    "sub.resetUnavailable": "리셋 시각 확인 불가",
    "sub.creditUnavailable": "크레딧 잔액 확인 불가",
    "sub.balanceUnavailable": "잔액 확인 불가",
    "sub.limitUnavailable": "한도 확인 불가",
    "sub.quotaUnavailable": "할당량 확인 불가",
    "sub.usageUnavailable": "사용량 확인 불가",
    "sub.keyNeeded": "API 키 필요",
    "menu.planTitle": "요금제",
    "menu.planHelp": "요금제 이름과 갱신일을 입력하세요. 이 서비스의 잔액은 읽을 수 없어서 수치는 확인 불가로 남습니다.",
    "menu.planName": "요금제 이름",
    "menu.renewalDate": "갱신일",
    "menu.higgsfieldHelp": "Higgsfield 키 id와 secret을 id:secret 형식으로 붙여 넣으세요. 키체인에만 저장하고 화면에 표시하지 않습니다. 사용 비용은 읽고, 크레딧 잔액은 읽지 않습니다.",
    "update.checking": "업데이트 확인 중…",
    "update.current": "최신 버전입니다",
    "update.available": "{0} 사용 가능",
    "update.installing": "{0} 설치 중…",
    "update.failed": "업데이트 실패",
    "update.offline": "GitHub에 연결하지 못했습니다. 릴리스 페이지에서 Phosphor.dmg를 받으세요.",
    "update.notWritable": "이 폴더의 앱을 바꿀 권한이 없습니다. 릴리스 페이지에서 받아 응용 프로그램 폴더로 옮기세요.",
    "update.noAsset": "최신 릴리스에 Phosphor.zip이 없습니다. 릴리스 페이지를 여세요.",
    "update.replaceFailed": "새 앱을 설치하지 못했습니다. 릴리스 페이지에서 받아 응용 프로그램 폴더로 옮기세요.",
    "update.openPage": "릴리스 페이지 열기",
    "chart.sessionsUnknown": "세션 확인 불가",
    "chart.timeUnknown": "시간 확인 불가",
    "chart.costUnknown": "가격 확인 불가",
    "chart.tokens": "입력 {0} · 출력 {1} · 캐시 {2}",
    "dev.thirty": "30일 PR {0}개 · 주평균 {1}",
    "dev.updated": "갱신 {0}",
    "dev.clickRefresh": "클릭하면 GitHub 수치를 다시 읽습니다",
    "dev.unknownAccount": "GitHub 계정 @{0}을 찾지 못했습니다",
    "dev.localRoots": "로컬 git 커밋 (내 이메일, 저장소 {0}개, GitHub와 중복 제거 안 함). 폴더: {1}. 7일 {2} · 30일 {3}",
    "menu.githubAccount": "GitHub 계정: @{0}",
    "menu.githubAccountUnset": "GitHub 계정…",
    "menu.githubAccountTitle": "GitHub 계정",
    "menu.githubAccountHelp": "비워 두면 gh에 로그인된 계정을 씁니다. 토큰 파일은 읽지 않습니다.",
    "menu.githubSave": "저장",
    "menu.githubCancel": "취소",
    "menu.githubCurrent": "현재 gh 로그인 사용",
    "menu.githubOther": "다른 계정…",
    "menu.repoRoots": "로컬 저장소 폴더…",
    "menu.repoRootsReset": "저장소 폴더 재설정",
    "credit.usageReset": "사용량 리셋",

    "menu.services": "서비스",
    "menu.display": "화면",
    "menu.activity": "활동",
    "menu.about": "정보",
    "menu.logs": "로그",
    "menu.hideHUD": "HUD 숨기기",
    "menu.showHUD": "HUD 보기",
    "menu.refreshNow": "지금 새로고침",
    "menu.theme": "테마",
    "menu.openThemes": "테마 폴더 열기…",
    "menu.compact": "컴팩트 행 표시",
    "menu.simpleView": "간단히 보기",
    "menu.collapse": "접기",
    "menu.collapsePin": "고정",
    "menu.collapseDouble": "더블클릭",
    "menu.collapseAuto": "자동",
    "collapse.pinHelp": "항상 펼칩니다. 다시 누르면 이전 접기 방식으로 돌아갑니다.",
    "collapse.unpinHelp": "고정을 해제합니다",
    "menu.opacity": "불투명도",
    "menu.clickThrough": "클릭 통과 사용 (옮기려면 ⌥)",
    "menu.language": "언어",
    "lang.english": "영어",
    "lang.korean": "한국어",
    "lang.system": "시스템 (macOS)",
    "theme.clean": "클린",
    "theme.retro": "레트로 CRT · 호박색",
    "theme.matrix": "매트릭스",
    "theme.glasses": "글래스 HUD · 녹색",
    "theme.raid": "레이드 프레임",
    "menu.visibleServices": "표시할 서비스",
    "menu.resetWindowSize": "창 크기 재설정 (자동 맞춤)",
    "menu.connect": "{0}에 연결…",
    "menu.installedOnMac": "이 Mac에 설치됨",
    "menu.notFound": "찾을 수 없음",
    "menu.notInstalled": "설치되지 않음",
    "menu.rescan": "설치된 도구 다시 검색",
    "menu.moreProviders": "다른 서비스 ({0} / {1})",
    "menu.extraAccounts": "추가 계정 ({0})",
    "menu.editAccounts": "추가 계정 편집…",
    "menu.showUnavailable": "연결 없는 서비스 표시",
    "menu.addCustom": "사용자 지정 서비스 추가…",
    "menu.customProvidersHelp": "저장하면 예시 ~/.config/phosphor/providers.json을 만들고 Finder에서 보여 줍니다. 취소하면 파일을 만들지 않습니다.",
    "menu.resetOrder": "순서 재설정 (행의 ≡를 드래그)",
    "menu.claudeResets": "Claude 리셋 크레딧 읽기…",
    "menu.downloadLogos": "로고 내려받기",
    "menu.removeLogos": "내려받은 로고 삭제",
    "menu.providers": "표시할 서비스",
    "menu.chart": "사용량 차트 표시 (로컬 로그)",
    "menu.devStats": "GitHub PR·효율 표시 (gh, 읽기 전용)",
    "menu.showResetTicker": "리셋 소식 표시",
    "menu.includeRumors": "루머 포함",
    "menu.resetFeedURL": "피드 주소 재설정…",
    "menu.resetFeedTitle": "피드 주소 재설정",
    "menu.resetFeedHelp": "비워 두면 공개 상태 피드를 씁니다. 글과 루머는 Cloudflare Worker의 /feed.json 주소를 붙입니다.",
    "menu.iconColor": "아이콘 색",
    "menu.iconPace": "속도(페이스) (리셋 직전에 한도를 채움)",
    "menu.iconUsage": "사용량 %",
    "ticker.empty": "사용량 한도 소식 없음",
    "ticker.rumor": "루머",
    "ticker.help": "사용량 한도 리셋 소식. 클릭하면 출처가 열립니다.",
    "ticker.now": "방금",
    "ticker.minutes": "{0}분",
    "ticker.hours": "{0}시간",
    "ticker.days": "{0}일",
    "ticker.until": "{0} 후",
    "menu.phoneSync": "폰 동기화 표시 (같은 Wi-Fi)…",
    "phone.title": "폰 동기화",
    "phone.enable": "이 Wi-Fi에서 공유",
    "phone.help": "같은 Wi-Fi에서만 연결됩니다. 폰에는 페어링 토큰만 저장되고, 로그인 정보는 가지 않습니다. 켜기 전에는 동작하지 않습니다.",
    "phone.newCode": "새 코드",
    "phone.forget": "폰 연결 해제",
    "phone.off": "꺼짐",
    "menu.saveReceipt": "월간 영수증 저장",
    "menu.warnAt": "경고 {0}%",
    "menu.criticalAt": "위험 {0}%",
    "menu.windowReset": "사용량 창 리셋 ({0}%를 넘긴 뒤)",
    "menu.billDue": "결제 예정 ({0}일 전)",
    "menu.billDueOne": "결제 예정 ({0}일 전)",
    "menu.creditExpiry": "리셋 크레딧 만료 ({0}일 전)",
    "menu.editAlerts": "알림 기준 편집…",
    "menu.notifications": "알림",
    "menu.billingStale": "결제 화면을 다시 읽어야 합니다: {0}",
    "menu.calendarExport": "캘린더 보내기 ({0}개)…",
    "menu.refreshEvery": "새로고침 간격",
    "menu.every1": "1분",
    "menu.every3": "3분",
    "menu.every5": "5분",
    "menu.every10": "10분",
    "menu.launchAtLogin": "로그인 시 실행",
    "menu.quit": "Phosphor 종료",
    "menu.hideProvider": "서비스 숨기기 — {0}",
    "menu.setKeyEnv": "환경 변수 {0} 또는 키체인 “{1}” 설정",
    "menu.setKeychain": "키체인 “{0}” 설정",
    "menu.bin": "실행 파일 {0}",
    "menu.app": "앱 {0}",
    "connect.willRun": "터미널을 열고 이 명령을 실행합니다:\n\n{0}\n\n로그인 페이지가 열릴 수 있습니다. 비밀번호는 Phosphor가 보지 않습니다.",
    "connect.notInstalled": "{0}이 설치되어 있지 않습니다. Phosphor는 설치하지 않습니다.\n\n명령:\n{1}\n\n페이지:\n{2}",
    "connect.notInstalledNoPage": "{0}이 설치되어 있지 않습니다. Phosphor는 설치하지 않습니다.\n\n제공처에서 설치한 다음 다시 연결을 선택하세요.",
    "connect.grokMissing": "Grok CLI가 설치되어 있지 않습니다. xAI에서 설치한 다음 다시 연결을 선택하세요. Phosphor는 설치하지 않습니다.",
    "connect.openPage": "페이지 열기",
    "connect.copyCommand": "명령 복사",
    "connect.continue": "계속",
    "connect.keyConfirm": "이 키 페이지를 연 다음 키를 붙여 넣으세요. 키체인에만 저장하고 화면에 표시하지 않습니다.\n\n{0}",
    "connect.copied": "복사함",
    "menu.kindSubscription": "구독",
    "menu.kindAPI": "API 결제",
    "menu.kindAdmin": "관리자 키",
    "menu.accountsHelp": "추가 Claude·Codex 로그인입니다. 저장을 누르기 전에는 파일을 만들지 않습니다.",
    "menu.accountsProvider": "서비스 (claude 또는 codex)",
    "menu.accountsName": "이름",
    "menu.accountsPath": "홈 또는 설정 폴더",
    "menu.thresholdsHelp": "알림 기준입니다. 저장을 누르기 전에는 파일을 만들지 않습니다.",
    "menu.warnPercent": "경고 퍼센트",
    "menu.criticalPercent": "위험 퍼센트",
    "menu.resetPercent": "사용량 창 리셋 기준 퍼센트",
    "menu.themesConfirm": "테마 폴더를 열까요? 테마 파일은 만들지 않습니다.",
    "menu.exportEmpty": "보낼 결제나 크레딧 만료가 없습니다.",
    "menu.exportPrompt": "캘린더 보내기",
    "menu.claudeFound": "Claude 리셋 크레딧: {0}",
    "menu.claudeNone": "Claude가 리셋 크레딧을 알려 주지 않았습니다.",
    "menu.claudeError": "Claude 리셋 크레딧을 읽지 못했습니다.\n\n{0}",
    "connect.adminKey": "비용용 관리자 키입니다. 일반 API 키가 아닙니다.\n\n이 페이지를 연 다음 키를 붙여 넣으세요. 키체인에만 저장하고 화면에 표시하지 않습니다.\n\n{0}",
    "hud.show": "보기",
    "hud.connect": "연결",
    "hud.perMonth": "/월",
    "row.drag": "드래그해서 순서 변경",
    "group.expand": "{0} 펼치기",
    "group.collapse": "{0} 접기",
    "group.googleHelp": "아래 화면은 {0} 구독 하나입니다. 월 합계에는 한 번만 더합니다. 각 화면의 사용량 창은 따로 셉니다.",
    "group.sharedHelp": "{0}. 구독 요금은 한 번만 더합니다. API 결제는 그 행에 남습니다.",
    "hud.chartWhereAll": "장부를 올린 각 Mac의 기록을 합쳤습니다. ",
    "hud.chartWhereOne": "이 Mac만. ",
    "hud.chartTip": "Claude Code, Codex, Gemini CLI, Cline, Roo Code 로그의 토큰을 공개 정가(LiteLLM 가격표)로 계산합니다. 구독 청구액이 아닙니다. 같은 사용을 API로 했을 때의 금액입니다. 정가가 없는 모델은 토큰만 세고 금액은 비웁니다. 오늘 막대는 보이도록 조금 키우며, 오늘 숫자는 실제 값입니다.",
    "dev.pinClose": "다시 클릭하거나 바깥을 클릭하면 닫힙니다.",
    "dev.pinOpen": "카드를 클릭하면 열린 채로 둡니다.",
    "dev.colToday": "오늘",
    "dev.col7": "7일",
    "dev.col30": "30일",
    "dev.prsMerged": "머지한 PR",
    "dev.prsOpened": "연 PR",
    "dev.commitsGH": "커밋 (GitHub)",
    "dev.mergedWeek": "주간 머지 PR",
    "dev.commitsWeek": "주간 커밋",
    "dev.weekOrder": "{0} (오래된 순)",
    "dev.subsMonth": "월 구독",
    "dev.subROI": "구독 대비",
    "dev.costPR": "머지 PR당 비용",
    "dev.apiPerPR": "PR당 API 금액",
    "dev.tokensPR": "PR당 토큰",
    "dev.roiNote": "{0} (금액 ÷ 월 요금의 {1}/30)",
    "dev.costNote": "{0} (월 요금 ÷ 30일 PR)",
    "dev.tokensNote": "토큰 {0}",
    "dev.notBoard": "실시간 순위가 아닙니다. GitHub 수치는 gh api search(현재 gh 로그인)입니다. 환율: open.er-api.com{0}. 갱신 {1}.",
    "dev.detailApi": "{0}. 이 Mac 로컬 로그의 토큰을 공개 정가로 계산한 값이며, 구독 청구액이 아닙니다.",
    "dev.detailSubs": "{0}. 연결된 서비스가 알려 준 월 요금의 합입니다. 가격을 못 읽은 항목은 빼며, 추정하지 않습니다.",
    "dev.detailROI": "{0}. API 환산 금액을, 이 기간에 해당하는 월 구독료로 나눈 값입니다.",
    "dev.detailCost": "{0}. 월 구독 합계를 30일 머지 PR 수로 나눈 값입니다.",
    "dev.detailValue": "{0}. API 환산 금액을 이 기간의 머지 PR 수로 나눈 값입니다.",
    "dev.detailTokens": "{0}. 로컬 로그 토큰을 이 기간의 머지 PR 수로 나눈 값입니다.",
    "dev.gridMerged": "이 로그인이 머지한 PR입니다. 열은 오늘, 7일, 30일입니다. gh가 볼 수 있는 비공개 저장소도 포함합니다.",
    "dev.gridOpened": "이 로그인이 연 PR입니다. 개인 순위는 비공개 PR 포함을 켜지 않으면 공개 7일 수를 씁니다.",
    "dev.gridCommits": "GitHub가 이 로그인에 붙인 커밋입니다. 로컬 git 커밋은 따로 세며 이 숫자에 없습니다.",
    "dev.weekHelp": "{0}. 4주이며 왼쪽이 가장 오래되었습니다. 각 숫자는 그 주의 GitHub 검색 결과입니다.",
    "card.pinClose": "다시 클릭하거나 바깥을 클릭하면 닫힙니다.",
    "card.pinOpen": "카드를 클릭하면 열린 채로 둡니다.",
    "card.stale": "{0}. 결제 화면을 다시 읽어 billing-screens.json을 갱신하세요.",
    "card.plan": "요금제",
    "card.monthlyPrice": "월 요금",
    "card.free": "무료",
    "card.perMonth": "월 {0}",
    "card.nextBill": "다음 결제",
    "card.credits": "리셋·충전 크레딧",
    "card.expires": "{0} 만료",
    "card.none": "없음",
    "card.localLogs": "이 Mac의 로컬 세션 로그로 센 값입니다. 서비스가 알려 준 잔액이 아닙니다.",
    "card.readFrom": "읽은 곳: {0}",
    "card.screen": "* {0} · 마지막 확인 {1}",
    "card.screenDefault": "서비스 설정 화면",
    "card.couldnt": "읽지 못함: {0}",
    "card.notReported": "보고 없음",
    "card.missing": "{1}에서 {0}을 읽지 못했습니다.",
    "card.from": "{1}의 {0}.",
    "card.creditFrom": "{0}: {1}. 출처 {2}.",
    "card.creditExpires": " 만료 {0}.",
    "health.operational": "정상",
    "health.maintenance": "점검",
    "health.degraded": "저하",
    "health.partialOutage": "일부 장애",
    "health.majorOutage": "주요 장애",
    "logs.weekLine": "7일 로그: 토큰 {0}{1}{2}",
    "logs.weekMissing": "7일 로그: 토큰 {0} · {1}",
    "logs.apiBit": " · ≈{0} API 환산",
    "logs.unpricedBit": " (가격 없음 {0})",
    "menu.logoTitle": "공식 로고를 쓸까요?",
    "menu.logoBody": "Phosphor는 다른 회사의 로고를 넣지 않습니다. 각 서비스 사이트(claude.com, chatgpt.com, gemini.google.com 등)에서 아이콘을 받아 ~/.config/phosphor/icons에 저장할 수 있습니다.\n\n서비스 → 내려받은 로고 삭제에서 언제든 지울 수 있습니다.",
    "menu.logoKeep": "모노그램 유지",
    "alert.resetsIn": "리셋까지 {0}.",
    "alert.critical": "위험 ({0}% 이상).",
    "alert.passed": "{0}%를 넘었습니다.",
    "alert.at": "{0} {1} {2}%",
    "alert.resetTitle": "{0} {1} 리셋",
    "alert.resetBody": "사용량 {0}%로 돌아왔습니다 (이전 {1}%).",
    "alert.billTitle": "{0} 결제 {1}",
    "alert.renewsAt": "{0}에 갱신.",
    "alert.renews": "구독이 갱신됩니다.",
    "alert.creditTitle": "{0}: {1}{2} 만료 {3}",
    "alert.creditBody": "{0} 전에 쓰세요.",
    "alert.today": "오늘",
    "alert.tomorrow": "내일",
    "alert.inDays": "{0}일 후",
    "cal.renews": "{0} 갱신",
    "cal.expires": "{0}: {1}{2} 만료",
    "stale.needs": "다시 읽기 필요: {0}",
    "stale.billPassed": "다음 결제({0})가 지남",
    "stale.old": "{0}일 전에 읽음",
    "stale.unknown": "확인일 없음",
    "receipt.header": "PHOSPHOR · {0} · 최근 30일",
    "receipt.counts": "머지 PR {0} · 연 PR {1} · 커밋 {2}",
    "receipt.velocity": "속도 주 {0} PR · 주 {1} 커밋",
    "receipt.api": "API 환산 금액 ({0}일 로그) {1} · 토큰 {2}",
    "receipt.subs": "구독 월 {0}",
    "receipt.roi": "ROI {0}배",
    "receipt.per": " · PR당 {0}",
    "receipt.bench": "{0} · LinearB 2026 머지 빈도 기준",
]

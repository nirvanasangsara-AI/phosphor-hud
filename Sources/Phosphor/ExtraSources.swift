import Foundation
import PhosphorCore

/// Readers for catalog providers beyond the native ones. Each is honest about what it can see:
/// a provider with no usage API shows as "installed" with whatever its billing screen said.
enum ExtraSources {
    static func source(for spec: ProviderSpec, evidence: String?, logs: UsageLogs.Snapshot) -> UsageSource {
        switch spec.id {
        case "ollama": return OllamaSource(spec: spec)
        case "lmstudio": return LMStudioSource(spec: spec)
        case "openrouter": return OpenRouterSource(spec: spec)
        case "openai-api": return OpenAICostSource(spec: spec)
        case "anthropic-api": return AnthropicCostSource(spec: spec)
        case "gemini-api": return GeminiAPISource(spec: spec)
        case "devin": return DevinSource(spec: spec)
        case "elevenlabs", "manus", "deepseek", "heygen", "liveavatar", "higgsfield":
            return KeyedBalanceSource(spec: spec)
        case "perplexity", "suno", "replit": return SubscriptionNoteSource(spec: spec)
        case "vertex": return VertexSource(spec: spec)
        default:
            if spec.sources.contains(.localLogs) { return LogUsageSource(spec: spec, evidence: evidence, logs: logs) }
            return InstalledSource(spec: spec, evidence: evidence)
        }
    }

    static func info(_ spec: ProviderSpec) -> ProviderInfo { ProviderInfo.lookup(spec.id) }
}

/// No public usage API: show that it's installed; plan/price/next bill come from billing-screens.json.
struct InstalledSource: UsageSource {
    let spec: ProviderSpec
    let evidence: String?
    func fetch() async -> [ProviderSnapshot] {
        let msg: String
        switch evidence {
        case "billing-screens.json"?: msg = "No usage API · plan/price from its billing screen (hover)"
        case let e?: msg = "Installed (\(e)) · no usage API — hover for billing screen"
        case nil: msg = spec.screenOnly ? "Web only · read \(spec.billingURL ?? "its settings page") into billing-screens.json"
                                        : "Turned on · not found on this Mac"
        }
        let state: ProviderState = evidence == nil && !spec.screenOnly ? .unavailable(msg) : .idle(msg, plan: nil)
        return [ProviderSnapshot(info: ExtraSources.info(spec), state: state, updatedAt: Date())]
    }
}

/// Token counts from the tool's own session logs (Gemini CLI, Cline, Roo Code).
struct LogUsageSource: UsageSource {
    let spec: ProviderSpec
    let evidence: String?
    let logs: UsageLogs.Snapshot
    func fetch() async -> [ProviderSnapshot] {
        let info = ExtraSources.info(spec)
        guard let month = logs.month[spec.id], month.tokens > 0 else {
            let why: String
            if logs.scannedAt == nil { why = "Scanning local logs…" }
            else if evidence == nil { why = "not installed" }
            else { why = "Installed · no token usage in its logs (30 days)" }
            return [ProviderSnapshot(info: info, state: evidence == nil ? .unavailable(why) : .idle(why, plan: nil), updatedAt: Date())]
        }
        let week = logs.week[spec.id]
        var w = [UsageWindow.meter("TODAY", used: Double(logs.today[spec.id]?.tokens ?? 0), unit: "tokens"),
                 UsageWindow.meter("7D", used: Double(week?.tokens ?? 0), unit: "tokens"),
                 UsageWindow.meter("30D", used: Double(month.tokens), unit: "tokens")]
        if month.cost > 0 { w.append(.meter("30D EST", used: month.cost, unit: "usd")) }
        return [ProviderSnapshot(info: info, state: .ok(windows: w, plan: "local logs"), updatedAt: Date())]
    }
}

// MARK: - Google

/// Gemini API (AI Studio key). Google offers no usage or billing endpoint for API keys, so this only
/// confirms the key works; spend and free/paid tier are on aistudio.google.com/usage.
struct GeminiAPISource: UsageSource {
    let spec: ProviderSpec
    func fetch() async -> [ProviderSnapshot] {
        await single(ExtraSources.info(spec)) {
            guard let key = await APIKeys.key(spec) else { throw ProviderError.notConfigured(APIKeys.howTo(spec)) }
            var r = URLRequest(url: URL(string: "https://generativelanguage.googleapis.com/v1beta/models?pageSize=200")!)
            r.setValue(key, forHTTPHeaderField: "x-goog-api-key")
            let obj = try await HTTP.json(r)
            let n = (obj["models"] as? [Any])?.count ?? 0
            throw ProviderError.idle("Key works (\(n) models) · Google reports usage only in AI Studio (aistudio.google.com/usage)")
        }
    }
}

/// Vertex AI through gcloud's own configuration. Spend needs a Cloud Billing BigQuery export,
/// so this reports whether gcloud is set up, never a guessed number.
struct VertexSource: UsageSource {
    let spec: ProviderSpec
    func fetch() async -> [ProviderSnapshot] {
        await single(ExtraSources.info(spec)) {
            guard let bin = Shell.which("gcloud", extra: ["/opt/homebrew/share/google-cloud-sdk/bin/gcloud",
                                                         "\(Paths.home.path)/google-cloud-sdk/bin/gcloud"]) else {
                throw ProviderError.notConfigured("gcloud not installed")
            }
            guard let project = try? await Shell.run(bin, ["config", "get-value", "project"], timeout: 15) else {
                throw ProviderError.idle("gcloud found but not working (reinstall the Cloud SDK)")
            }
            if project.isEmpty || project == "(unset)" { throw ProviderError.idle("gcloud works · no project set") }
            throw ProviderError.idle("gcloud project set · Vertex spend is only in Cloud Billing (BigQuery export)")
        }
    }
}

// MARK: - Local model servers (free; shows what's installed and loaded)

struct OllamaSource: UsageSource {
    let spec: ProviderSpec
    func fetch() async -> [ProviderSnapshot] {
        await single(ExtraSources.info(spec)) {
            let base = ProcessInfo.processInfo.environment["OLLAMA_HOST"].map { $0.hasPrefix("http") ? $0 : "http://\($0)" }
                ?? "http://127.0.0.1:11434"
            let tags: [String: Any]
            do { tags = try await HTTP.json(URLRequest(url: URL(string: base + "/api/tags")!)) }
            catch { throw ProviderError.idle("Installed · server not running") }
            let ps = (try? await HTTP.json(URLRequest(url: URL(string: base + "/api/ps")!))) ?? [:]
            let installed = uniqueNames((tags["models"] as? [[String: Any]] ?? []).compactMap { modelName($0) })
            let loaded = uniqueNames((ps["models"] as? [[String: Any]] ?? []).compactMap { modelName($0) })
            let loadedRows = (ps["models"] as? [[String: Any]]) ?? []
            let vram = loadedRows.compactMap { num($0["size_vram"]) }.reduce(0, +)
            var inst = UsageWindow.meter("INSTALLED", used: Double(installed.count), unit: "models")
            inst.detail = "l10n:ollama.installed"
            inst.tags = installed
            var run = UsageWindow.meter("LOADED", used: Double(loaded.count), unit: "in RAM")
            run.detail = "l10n:ollama.loaded"
            run.tags = loaded
            var w: [UsageWindow] = [inst, run]
            if vram > 0 { w.append(.meter("VRAM", used: vram / 1_073_741_824, unit: "GB")) }
            return (w, "Local · free")
        }
    }
}

struct LMStudioSource: UsageSource {
    let spec: ProviderSpec
    func fetch() async -> [ProviderSnapshot] {
        await single(ExtraSources.info(spec)) {
            let obj: [String: Any]
            do { obj = try await HTTP.json(URLRequest(url: URL(string: "http://127.0.0.1:1234/v1/models")!)) }
            catch { throw ProviderError.idle("Installed · server not running") }
            let n = (obj["data"] as? [Any])?.count ?? 0
            return ([.meter("MODELS", used: Double(n), unit: "available")], "Local · free")
        }
    }
}

// MARK: - API keys you give Phosphor

/// OpenRouter: `GET /api/v1/key` (limit, usage) and `/api/v1/credits` (balance).
struct OpenRouterSource: UsageSource {
    let spec: ProviderSpec
    func fetch() async -> [ProviderSnapshot] {
        await single(ExtraSources.info(spec)) {
            guard let key = await APIKeys.key(spec) else { throw ProviderError.notConfigured(APIKeys.howTo(spec)) }
            func get(_ path: String) async throws -> [String: Any] {
                var r = URLRequest(url: URL(string: "https://openrouter.ai/api/v1/" + path)!)
                r.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
                return (try await HTTP.json(r))["data"] as? [String: Any] ?? [:]
            }
            var w: [UsageWindow] = []
            if let c = try? await get("credits"), let total = num(c["total_credits"]), let used = num(c["total_usage"]) {
                w.append(.balance("CREDIT", left: total - used, total: total, unit: "usd"))
            }
            let k = try await get("key")
            if let limit = num(k["limit"]), limit > 0, let left = num(k["limit_remaining"]) {
                w.append(.balance("KEY", left: left, total: limit, unit: "usd"))
            }
            if let daily = num(k["usage_daily"]) { w.append(.meter("1D", used: daily, unit: "usd")) }
            if let monthly = num(k["usage_monthly"]) { w.append(.meter("30D", used: monthly, unit: "usd")) }
            else if let usage = num(k["usage"]) { w.append(.meter("ALL", used: usage, unit: "usd")) }
            if w.isEmpty { throw ProviderError.idle("Key works · nothing to report") }
            return (w, (k["is_free_tier"] as? Bool) == true ? "Free tier" : "Pay as you go")
        }
    }
}

enum MonthRange {
    static var start: Date {
        Calendar.current.date(from: Calendar.current.dateComponents([.year, .month], from: Date())) ?? Date()
    }
}

/// OpenAI organisation costs (`/v1/organization/costs`), with an Admin key only.
struct OpenAICostSource: UsageSource {
    let spec: ProviderSpec
    func fetch() async -> [ProviderSnapshot] {
        await single(ExtraSources.info(spec)) {
            guard let key = await APIKeys.key(spec) else { throw ProviderError.notConfigured(APIKeys.howTo(spec)) }
            var total = 0.0, page: String?, pages = 0
            repeat {
                var c = URLComponents(string: "https://api.openai.com/v1/organization/costs")!
                c.queryItems = [.init(name: "start_time", value: String(Int(MonthRange.start.timeIntervalSince1970))),
                                .init(name: "bucket_width", value: "1d"), .init(name: "limit", value: "31")]
                if let page { c.queryItems?.append(.init(name: "page", value: page)) }
                var r = URLRequest(url: c.url!)
                r.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
                let obj = try await HTTP.json(r)
                for b in obj["data"] as? [[String: Any]] ?? [] {
                    for res in b["results"] as? [[String: Any]] ?? [] {
                        total += num((res["amount"] as? [String: Any])?["value"]) ?? 0
                    }
                }
                page = (obj["has_more"] as? Bool) == true ? obj["next_page"] as? String : nil
                pages += 1
            } while page != nil && pages < 5
            return ([.meter("MONTH", used: total, unit: "usd")], "API · this month")
        }
    }
}

/// Anthropic organisation cost report (`/v1/organizations/cost_report`), with an Admin key only.
/// Amounts arrive as decimal strings in cents.
struct AnthropicCostSource: UsageSource {
    let spec: ProviderSpec
    func fetch() async -> [ProviderSnapshot] {
        await single(ExtraSources.info(spec)) {
            guard let key = await APIKeys.key(spec) else { throw ProviderError.notConfigured(APIKeys.howTo(spec)) }
            let iso = ISO8601DateFormatter()
            var cents = 0.0, page: String?, pages = 0
            repeat {
                var c = URLComponents(string: "https://api.anthropic.com/v1/organizations/cost_report")!
                c.queryItems = [.init(name: "starting_at", value: iso.string(from: MonthRange.start)),
                                .init(name: "limit", value: "31")]
                if let page { c.queryItems?.append(.init(name: "page", value: page)) }
                var r = URLRequest(url: c.url!)
                r.setValue(key, forHTTPHeaderField: "x-api-key")
                r.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
                let obj = try await HTTP.json(r)
                for b in obj["data"] as? [[String: Any]] ?? [] {
                    for res in b["results"] as? [[String: Any]] ?? [] { cents += num(res["amount"]) ?? 0 }
                }
                page = (obj["has_more"] as? Bool) == true ? obj["next_page"] as? String : nil
                pages += 1
            } while page != nil && pages < 5
            return ([.meter("MONTH", used: cents / 100, unit: "usd")], "API · this month")
        }
    }
}

/// Devin (Cognition). A pasted API key lists sessions. ACU totals are included only when the
/// session payload has `acus_consumed`. Plan limit, remaining, and the billing reset are not
/// in the session list, so those stay unavailable unless a limits payload actually returns a number.
struct DevinSource: UsageSource {
    let spec: ProviderSpec
    func fetch() async -> [ProviderSnapshot] {
        guard let key = await APIKeys.key(spec) else {
            return [KeyedBalanceWindows.needsKey(ExtraSources.info(spec))]
        }
        return await single(ExtraSources.info(spec)) {
            let reading = try await DevinClient.load(token: key)
            return (DevinWindows.make(reading), "Devin")
        }
    }
}

enum DevinWindows {
    static func make(_ reading: DevinUsage.Reading) -> [UsageWindow] {
        var windows: [UsageWindow] = []
        windows.append(acu("TODAY", reading.acuToday))
        windows.append(acu("14D", reading.acu14Days))
        windows.append(.meter("SESS", used: Double(reading.sessionsToday), unit: "sessions"))
        windows.append(.meter("14S", used: Double(reading.sessions14Days), unit: "sessions"))
        if let limit = reading.planLimit {
            windows.append(.meter("PLAN", used: limit, unit: "acu"))
        } else {
            windows.append(notice("PLAN", "l10n:devin.limitUnavailable"))
        }
        if let left = reading.planRemaining {
            windows.append(.meter("LEFT", used: left, unit: "acu"))
        } else {
            windows.append(notice("LEFT", "l10n:devin.remainingUnavailable"))
        }
        windows.append(notice("RESET", "l10n:devin.resetUnavailable"))
        return windows
    }

    private static func acu(_ label: String, _ value: Double?) -> UsageWindow {
        guard let value else { return notice(label, "l10n:devin.acuUnavailable") }
        var window = UsageWindow.meter(label, used: value, unit: "acu")
        window.detail = T.t("devin.acuDetail")
        return window
    }

    private static func notice(_ label: String, _ key: String) -> UsageWindow {
        var window = UsageWindow.meter(label, used: 0, unit: "acu")
        window.notice = key
        return window
    }
}

struct KeyedBalanceSource: UsageSource {
    let spec: ProviderSpec
    func fetch() async -> [ProviderSnapshot] {
        guard let key = await APIKeys.key(spec) else {
            return [KeyedBalanceWindows.needsKey(ExtraSources.info(spec))]
        }
        return await single(ExtraSources.info(spec)) {
            let reading = try await KeyedBalanceClient.load(id: spec.id, token: key)
            return (KeyedBalanceWindows.make(reading), reading.plan)
        }
    }
}

enum KeyedBalanceWindows {
    static func needsKey(_ info: ProviderInfo) -> ProviderSnapshot {
        ProviderSnapshot(info: info, state: .unavailable("API key needed"), updatedAt: Date())
    }

    static func make(_ reading: ServiceReading) -> [UsageWindow] {
        reading.windows.map { item in
            switch item.kind {
            case "balance":
                var window = UsageWindow.balance(item.label, left: item.left ?? 0, total: item.total, unit: item.unit, resetsAt: item.resetsAt)
                window.detail = item.note
                return window
            case "meter":
                var window = UsageWindow.meter(item.label, used: item.used ?? 0, unit: item.unit, resetsAt: item.resetsAt)
                if item.unit == "date" { window.notice = item.note }
                else { window.detail = item.note }
                return window
            default:
                var window = UsageWindow.meter(item.label, used: 0, unit: "note")
                window.notice = "l10n:\(noticeKey(item.note))"
                return window
            }
        }
    }

    private static func noticeKey(_ note: String) -> String {
        switch note {
        case "reset unavailable": return "sub.resetUnavailable"
        case "credit balance unavailable", "credits unavailable": return "sub.creditUnavailable"
        case "balance unavailable": return "sub.balanceUnavailable"
        case "character limit unavailable", "plan limit unavailable": return "sub.limitUnavailable"
        case "live numbers unavailable": return "sub.liveUnavailable"
        case "replit allowance core": return "sub.replitAllowanceCore"
        case "replit allowance pro": return "sub.replitAllowancePro"
        case "replit allowance": return "sub.replitAllowance"
        case "renewal date not set": return "sub.renewalUnset"
        case "quota unavailable": return "sub.quotaUnavailable"
        default: return "sub.usageUnavailable"
        }
    }
}

enum KeyedBalanceClient {
    static func load(id: String, token: String) async throws -> ServiceReading {
        switch id {
        case "elevenlabs":
            return ServiceBalances.elevenLabs(try await get("https://api.elevenlabs.io/v1/user/subscription", token: token, header: "xi-api-key", scheme: .raw))
        case "manus":
            return ServiceBalances.manus(try await get("https://api.manus.ai/v2/usage.availableCredits", token: token, header: "x-manus-api-key", scheme: .raw))
        case "deepseek":
            return ServiceBalances.deepSeek(try await get("https://api.deepseek.com/user/balance", token: token, header: "Authorization", scheme: .bearer))
        case "heygen":
            return ServiceBalances.heyGen(try await get("https://api.heygen.com/v3/users/me", token: token, header: "X-Api-Key", scheme: .raw))
        case "liveavatar":
            return ServiceBalances.liveAvatar(try await get("https://api.liveavatar.com/v1/users/credits", token: token, header: "X-API-KEY", scheme: .raw))
        case "higgsfield":
            let end = ISO8601DateFormatter().string(from: Date())
            let start = ISO8601DateFormatter().string(from: Date().addingTimeInterval(-14 * 86_400))
            let url = "https://api.higgsfield.ai/models/usage?timeframe=day&start=\(start)&end=\(end)"
            return ServiceBalances.higgsfield(try await get(url, token: token, header: "Authorization", scheme: .higgsfield))
        default:
            throw ProviderError.parse("unknown balance service")
        }
    }

    private enum Scheme { case raw, bearer, higgsfield }

    private static func get(_ raw: String, token: String, header: String, scheme: Scheme) async throws -> [String: Any] {
        guard let url = URL(string: raw) else { throw ProviderError.parse("bad url") }
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        let value: String
        switch scheme {
        case .raw: value = token
        case .bearer: value = "Bearer \(token)"
        case .higgsfield: value = token.hasPrefix("Key ") ? token : "Key \(token)"
        }
        request.setValue(value, forHTTPHeaderField: header)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: request)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        if code == 401 || code == 403 { throw ProviderError.expired("the key was rejected") }
        if !(200..<300).contains(code) { throw ProviderError.http(code) }
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ProviderError.parse("not an object")
        }
        return object
    }
}

struct SubscriptionNoteSource: UsageSource {
    let spec: ProviderSpec
    func fetch() async -> [ProviderSnapshot] {
        let note = Prefs.shared.subscription(for: spec.id)
        return [ExtraSources.subscriptionSnapshot(spec, plan: note.plan, renewal: note.renewal)]
    }
}

enum SubscriptionRows {
    static let ids: Set<String> = ServiceConnect.subscriptionIDs

    /// The saved plan and renewal replace any older row for that id, including one that still says the date is unset.
    static func apply(_ snaps: [ProviderSnapshot], note: (String) -> (plan: String, renewal: String)) -> [ProviderSnapshot] {
        var seen = Set<String>()
        return snaps.compactMap { snap in
            guard seen.insert(snap.id).inserted else { return nil }
            let base = String(snap.id.split(separator: "@").first ?? Substring(snap.id))
            guard Self.ids.contains(base), let spec = ProviderCatalog.spec(base) else { return snap }
            let saved = note(base)
            guard !saved.plan.isEmpty || !saved.renewal.isEmpty else { return snap }
            return ExtraSources.subscriptionSnapshot(spec, plan: saved.plan, renewal: saved.renewal)
        }
    }
}

extension ExtraSources {
    static func subscriptionSnapshot(_ spec: ProviderSpec, plan: String, renewal: String) -> ProviderSnapshot {
        var reading = ServiceBalances.subscription(plan: plan, renewal: renewal)
        if let note = ServiceBalances.allowanceNote(id: spec.id, plan: plan) {
            reading.windows.append(ServiceWindow(label: "ALLOW", kind: "unavailable", unit: "", note: note))
        }
        return ProviderSnapshot(info: info(spec),
                                 state: .ok(windows: KeyedBalanceWindows.make(reading), plan: reading.plan),
                                 updatedAt: Date())
    }
}

enum DevinClient {
    static func load(token: String, now: Date = Date()) async throws -> DevinUsage.Reading {
        let (selfCode, selfObj) = try await get(URL(string: "https://api.devin.ai/v3/self")!, token: token)
        if selfCode == 200, let org = DevinUsage.sessionsOrgID(selfObj) {
            if let sessions = try await v3Sessions(org: org, token: token) {
                var limit: Double?
                let limits = URL(string: "https://api.devin.ai/v3/enterprise/consumption/acu-limits/devin")!
                let (limitCode, limitObj) = try await get(limits, token: token)
                if limitCode == 200 { limit = DevinUsage.planLimit(from: limitObj) }
                return DevinUsage.reading(sessions: sessions, now: now, reportsACU: true, planLimit: limit)
            }
        }
        if let sessions = try await v1Sessions(token: token) {
            return DevinUsage.reading(sessions: sessions, now: now, reportsACU: false)
        }
        throw ProviderError.expired("Devin rejected the key")
    }

    private static func v3Sessions(org: String, token: String) async throws -> [[String: Any]]? {
        var all: [[String: Any]] = []
        var after: String?
        for _ in 0..<5 {
            var parts = URLComponents()
            parts.scheme = "https"
            parts.host = "api.devin.ai"
            parts.path = "/v3/organizations/\(org)/sessions"
            var query = [URLQueryItem(name: "first", value: "100")]
            if let after { query.append(URLQueryItem(name: "after", value: after)) }
            parts.queryItems = query
            guard let url = parts.url else { return nil }
            let (code, obj) = try await get(url, token: token)
            if code == 401 || code == 403 { return nil }
            if code != 200 { throw ProviderError.http(code) }
            all += DevinUsage.sessionItems(obj)
            guard DevinUsage.hasNextPage(obj), let cursor = DevinUsage.endCursor(obj), !cursor.isEmpty else { break }
            after = cursor
        }
        return all
    }

    private static func v1Sessions(token: String) async throws -> [[String: Any]]? {
        var all: [[String: Any]] = []
        var offset = 0
        for _ in 0..<5 {
            var parts = URLComponents(string: "https://api.devin.ai/v1/sessions")!
            parts.queryItems = [URLQueryItem(name: "limit", value: "100"),
                                URLQueryItem(name: "offset", value: String(offset))]
            guard let url = parts.url else { return nil }
            let (code, obj) = try await get(url, token: token)
            if code == 401 || code == 403 { return nil }
            if code != 200 { throw ProviderError.http(code) }
            let page = DevinUsage.sessionItems(obj)
            all += page
            if page.count < 100 { break }
            offset += page.count
        }
        return all
    }

    private static func get(_ url: URL, token: String) async throws -> (Int, [String: Any]) {
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: request)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        let object = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        return (code, object)
    }
}


private func modelName(_ row: [String: Any]) -> String? {
    let raw = (row["name"] as? String) ?? (row["model"] as? String)
    guard let raw, !raw.isEmpty else { return nil }
    return raw
}


private func uniqueNames(_ names: [String]) -> [String] {
    var seen = Set<String>()
    return names.filter { seen.insert($0).inserted }
}

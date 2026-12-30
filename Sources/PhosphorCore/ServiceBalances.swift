import Foundation

/// Numbers taken from a provider's documented usage response. Fields that identify
/// an account are never copied into the result.
public struct ServiceReading: Equatable, Sendable {
    public var plan: String?
    public var windows: [ServiceWindow]
    public init(plan: String?, windows: [ServiceWindow]) {
        self.plan = plan
        self.windows = windows
    }
}

public struct ServiceWindow: Equatable, Sendable {
    public var label: String
    public var kind: String
    public var left: Double?
    public var total: Double?
    public var used: Double?
    public var unit: String
    public var resetsAt: Date?
    public var note: String

    public init(label: String, kind: String, left: Double? = nil, total: Double? = nil, used: Double? = nil,
                unit: String, resetsAt: Date? = nil, note: String) {
        self.label = label
        self.kind = kind
        self.left = left
        self.total = total
        self.used = used
        self.unit = unit
        self.resetsAt = resetsAt
        self.note = note
    }
}

public enum ServiceBalances {
    public static func containsAccountIdentifier(_ text: String) -> Bool {
        DevinUsage.containsAccountIdentifier(text)
    }

    public static func elevenLabs(_ object: [String: Any]) -> ServiceReading {
        let used = number(object["character_count"])
        let limit = number(object["character_limit"])
        let reset = unix(object["next_character_count_reset_unix"])
        var windows: [ServiceWindow] = []
        if let used, let limit {
            windows.append(ServiceWindow(label: "CHARS", kind: "balance", left: max(0, limit - used), total: limit,
                                         unit: "characters", resetsAt: reset, note: "character_count / character_limit"))
        } else if let used {
            windows.append(ServiceWindow(label: "CHARS", kind: "meter", used: used, unit: "characters",
                                         resetsAt: reset, note: "character_count"))
            windows.append(unavailable("LIMIT", "character limit unavailable"))
        } else {
            windows.append(unavailable("CHARS", "character usage unavailable"))
        }
        if reset == nil { windows.append(unavailable("RESET", "reset unavailable")) }
        return ServiceReading(plan: safeText(object["tier"]), windows: windows)
    }

    /// `total_credits` is the spendable balance. Refresh and period end are decimal unix strings.
    public static func manus(_ object: [String: Any]) -> ServiceReading {
        var windows: [ServiceWindow] = []
        if let credits = number(object["total_credits"]) {
            windows.append(ServiceWindow(label: "CREDITS", kind: "balance", left: credits, unit: "credits",
                                         note: "total_credits"))
        } else {
            windows.append(unavailable("CREDITS", "credit balance unavailable"))
        }
        let refresh = nonzeroUnix(object["next_refresh_time"])
        let period = nonzeroUnix(object["current_period_end"])
        if let refresh {
            windows.append(ServiceWindow(label: "REFRESH", kind: "meter", used: 0, unit: "time", resetsAt: refresh,
                                         note: "next refresh"))
        } else if period == nil {
            windows.append(unavailable("RESET", "reset unavailable"))
        }
        if let period {
            windows.append(ServiceWindow(label: "PERIOD", kind: "meter", used: 0, unit: "time", resetsAt: period,
                                         note: "current period end"))
        }
        return ServiceReading(plan: nil, windows: windows)
    }

    public static func deepSeek(_ object: [String: Any]) -> ServiceReading {
        let infos = object["balance_infos"] as? [[String: Any]] ?? []
        var windows: [ServiceWindow] = []
        for info in infos {
            guard let total = number(info["total_balance"]) else { continue }
            let currency = safeText(info["currency"]) ?? "balance"
            windows.append(ServiceWindow(label: currency, kind: "balance", left: total, unit: currency.lowercased(),
                                         note: "total_balance"))
        }
        if windows.isEmpty { windows.append(unavailable("BALANCE", "balance unavailable")) }
        windows.append(unavailable("RESET", "reset unavailable"))
        return ServiceReading(plan: nil, windows: windows)
    }

    /// `GET /v3/users/me`. Email, username, and names are ignored.
    public static func heyGen(_ object: [String: Any]) -> ServiceReading {
        let data = object["data"] as? [String: Any] ?? object
        let billing = data["billing_type"] as? String
        var windows: [ServiceWindow] = []
        var plan: String?
        switch billing {
        case "wallet":
            let wallet = data["wallet"] as? [String: Any] ?? [:]
            if let left = number(wallet["remaining_balance"]) {
                let unit = (wallet["currency"] as? String) == "credits" ? "credits" : "usd"
                windows.append(ServiceWindow(label: "LEFT", kind: "balance", left: left, unit: unit, note: "wallet.remaining_balance"))
            } else {
                windows.append(unavailable("LEFT", "balance unavailable"))
            }
        case "subscription":
            let sub = data["subscription"] as? [String: Any] ?? [:]
            plan = safeText(sub["plan"])
            let credits = sub["credits"] as? [String: Any] ?? [:]
            let premium = credits["premium_credits"] as? [String: Any] ?? [:]
            if let left = number(premium["remaining"]) {
                windows.append(ServiceWindow(label: "PREMIUM", kind: "balance", left: left, unit: "credits",
                                             resetsAt: unix(premium["resets_at"]), note: "premium_credits.remaining"))
            } else {
                windows.append(unavailable("PREMIUM", "premium credits unavailable"))
            }
            let addOn = credits["add_on_credits"] as? [String: Any] ?? [:]
            if let left = number(addOn["remaining"]) {
                windows.append(ServiceWindow(label: "ADDON", kind: "balance", left: left, unit: "credits", note: "add_on_credits.remaining"))
            }
        case "usage_based":
            let usage = data["usage_based"] as? [String: Any] ?? [:]
            if let spent = number(usage["spending_current_usd"]) {
                windows.append(ServiceWindow(label: "SPENT", kind: "meter", used: spent, unit: "usd", note: "spending_current_usd"))
            }
            if let cap = number(usage["spending_cap_usd"]) {
                windows.append(ServiceWindow(label: "CAP", kind: "meter", used: cap, unit: "usd", note: "spending_cap_usd"))
            }
            if windows.isEmpty { windows.append(unavailable("USAGE", "usage unavailable")) }
        default:
            windows.append(unavailable("QUOTA", "quota unavailable"))
        }
        return ServiceReading(plan: plan, windows: windows)
    }

    public static func liveAvatar(_ object: [String: Any]) -> ServiceReading {
        let data = object["data"] as? [String: Any] ?? [:]
        if let left = number(data["credits_left"]) {
            return ServiceReading(plan: nil, windows: [
                ServiceWindow(label: "LEFT", kind: "balance", left: left, unit: "credits", note: "credits_left"),
            ])
        }
        return ServiceReading(plan: nil, windows: [unavailable("LEFT", "credits unavailable")])
    }

    /// Sums estimated USD cost. `auth_method` is an API-key id and is ignored. Credit balance is not in this payload.
    public static func higgsfield(_ object: [String: Any]) -> ServiceReading {
        var cost = 0.0
        var saw = false
        let series = object["time_series"] as? [[String: Any]] ?? []
        for bucket in series {
            for result in bucket["results"] as? [[String: Any]] ?? [] {
                if let value = number(result["cost"]) {
                    cost += value
                    saw = true
                }
            }
        }
        var windows: [ServiceWindow] = []
        if saw {
            windows.append(ServiceWindow(label: "USAGE", kind: "meter", used: cost, unit: "usd", note: "estimated generation cost"))
        } else {
            windows.append(unavailable("USAGE", "usage unavailable"))
        }
        windows.append(unavailable("CREDITS", "credit balance unavailable"))
        return ServiceReading(plan: nil, windows: windows)
    }

    public static func subscription(plan rawPlan: String, renewal rawRenewal: String) -> ServiceReading {
        let plan = rawPlan.trimmingCharacters(in: .whitespacesAndNewlines)
        let renewal = rawRenewal.trimmingCharacters(in: .whitespacesAndNewlines)
        var windows = [unavailable("LIVE", "live numbers unavailable")]
        if renewal.isEmpty || containsAccountIdentifier(renewal) {
            windows.append(unavailable("RENEW", "renewal date not set"))
        } else {
            windows.append(ServiceWindow(label: "RENEW", kind: "meter", used: 0, unit: "date",
                                         resetsAt: renewalDate(renewal), note: renewal))
        }
        let shown = plan.isEmpty || containsAccountIdentifier(plan) ? nil : plan
        return ServiceReading(plan: shown, windows: windows)
    }

    /// A published monthly allowance. Nil for every service except Replit. This is not a live balance.
    public static func allowanceNote(id: String, plan: String) -> String? {
        guard id == "replit" else { return nil }
        let name = plan.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if name.contains("pro") { return "replit allowance pro" }
        if name.contains("core") { return "replit allowance core" }
        return "replit allowance"
    }

    private static func unavailable(_ label: String, _ note: String) -> ServiceWindow {
        ServiceWindow(label: label, kind: "unavailable", unit: "", note: note)
    }

    private static func safeText(_ value: Any?) -> String? {
        guard let text = value as? String else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || containsAccountIdentifier(trimmed) { return nil }
        return trimmed
    }

    /// Dates the settings field accepts. Unrecognized text stays as a label, with no countdown.
    public static func renewalDate(_ text: String) -> Date? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let formats = ["yyyy-MM-dd", "yyyy/MM/dd", "yyyy.MM.dd", "M/d/yyyy", "MM/dd/yyyy"]
        let parser = DateFormatter()
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.timeZone = .current
        for format in formats {
            parser.dateFormat = format
            if let date = parser.date(from: trimmed) { return date }
        }
        return nil
    }

    public static func number(_ value: Any?) -> Double? {
        if let value = value as? Double { return value }
        if let value = value as? Int { return Double(value) }
        if let value = value as? NSNumber { return value.doubleValue }
        if let text = value as? String {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            return Double(trimmed)
        }
        return nil
    }

    private static func unix(_ value: Any?) -> Date? {
        guard let number = number(value), number > 1_000_000_000 else { return nil }
        let seconds = number > 1_000_000_000_000 ? number / 1000 : number
        return Date(timeIntervalSince1970: seconds)
    }

    private static func nonzeroUnix(_ value: Any?) -> Date? {
        guard let number = number(value), number > 0 else { return nil }
        return unix(value)
    }
}

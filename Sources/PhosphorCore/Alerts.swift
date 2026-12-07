import Foundation

public struct AlertSettings: Codable, Sendable, Hashable {
    public var warnEnabled = true
    public var warnAt = 70.0            // percent used
    public var criticalEnabled = true
    public var criticalAt = 90.0
    public var resetEnabled = true
    /// Only say a window reset if it had reached this much (a reset from 3 % is not news).
    public var resetFrom = 50.0
    public var billEnabled = true
    public var billDaysBefore = 1
    public var creditEnabled = true
    public var creditDaysBefore = 3
    /// Off until the user asks. Launch and refresh stay silent.
    public var soundEnabled = false
    public init() {}

    public static let file = "alerts.json"

    /// Missing keys keep their defaults, so an old or hand-written file still loads.
    public static func decode(_ data: Data) -> AlertSettings {
        var s = AlertSettings()
        guard let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return s }
        func b(_ k: String, _ v: inout Bool) {
            if let x = o[k] as? Bool { v = x }
            else if let n = o[k] as? NSNumber { v = n.boolValue }
        }
        func d(_ k: String, _ v: inout Double) { if let x = (o[k] as? NSNumber)?.doubleValue { v = x } }
        func i(_ k: String, _ v: inout Int) { if let x = (o[k] as? NSNumber)?.intValue { v = x } }
        b("warnEnabled", &s.warnEnabled); d("warnAt", &s.warnAt)
        b("criticalEnabled", &s.criticalEnabled); d("criticalAt", &s.criticalAt)
        b("resetEnabled", &s.resetEnabled); d("resetFrom", &s.resetFrom)
        b("billEnabled", &s.billEnabled); i("billDaysBefore", &s.billDaysBefore)
        b("creditEnabled", &s.creditEnabled); i("creditDaysBefore", &s.creditDaysBefore)
        b("soundEnabled", &s.soundEnabled)
        return s
    }
}

/// Whether a delivered notification may play the system alert (sound 4096).
/// Off by default. The system alert is attached only after the user turns sound on, once per alert.
public enum AlertDelivery {
    /// Bundled silence. Assigning this stops macOS from substituting the default alert when sound is unset.
    public static let silentSoundName = "silence.wav"

    public static func requestsSound(userEnabled: Bool) -> Bool { userEnabled }

    /// True only for the opted-in sound. The silent path must not use the default alert.
    public static func playsSystemAlert(userEnabled: Bool) -> Bool { userEnabled }
}

public struct QuotaReading: Sendable, Hashable, Codable {
    public var provider: String
    public var providerName: String
    public var window: String
    public var used: Double             // percent
    public var resetsAt: Date?
    public init(provider: String, providerName: String, window: String, used: Double, resetsAt: Date?) {
        self.provider = provider; self.providerName = providerName; self.window = window
        self.used = used; self.resetsAt = resetsAt
    }
    var key: String { "\(provider).\(window)" }
}

public struct BillingReading: Sendable, Hashable {
    public struct Credit: Sendable, Hashable {
        public var title: String; public var amount: String?; public var expires: Date
        public init(title: String, amount: String?, expires: Date) { self.title = title; self.amount = amount; self.expires = expires }
    }
    public var provider: String
    public var providerName: String
    public var nextBill: Date?
    public var price: String?
    public var credits: [Credit]
    public init(provider: String, providerName: String, nextBill: Date?, price: String? = nil, credits: [Credit] = []) {
        self.provider = provider; self.providerName = providerName; self.nextBill = nextBill
        self.price = price; self.credits = credits
    }
}

public struct UsageAlert: Sendable, Hashable {
    public enum Kind: String, Sendable { case warning, critical, reset, bill, creditExpiry }
    public var kind: Kind
    public var key: String
    public var title: String
    public var body: String
}

/// What has already been said, so each alert fires once. Persisted between launches.
public struct AlertMemory: Codable, Sendable {
    public var sent: [String: Date] = [:]
    public var last: [String: QuotaReading] = [:]
    public init() {}
}

public enum AlertEngine {
    static func bucket(_ d: Date?) -> String { d.map { String(Int($0.timeIntervalSince1970 / 3600)) } ?? "x" }

    public static func evaluate(quotas: [QuotaReading], bills: [BillingReading], settings s: AlertSettings,
                                memory: inout AlertMemory, now: Date = Date(), tz: TimeZone = .current,
                                language: AppLanguage = .english) -> [UsageAlert] {
        var out: [UsageAlert] = []
        func fire(_ a: UsageAlert) {
            guard memory.sent[a.key] == nil else { return }
            memory.sent[a.key] = now
            out.append(a)
        }
        for q in quotas {
            let prev = memory.last[q.key]
            let cycle = bucket(q.resetsAt)
            let resetIn = q.resetsAt.map { " " + L10n.text("alert.resetsIn", language: language, countdown($0, now, language)) } ?? ""
            let at = L10n.text("alert.at", language: language, q.providerName, q.window, "\(Int(q.used))")
            if s.criticalEnabled, q.used >= s.criticalAt {
                fire(UsageAlert(kind: .critical, key: "crit.\(q.key).\(cycle)",
                           title: at,
                           body: L10n.text("alert.critical", language: language, "\(Int(s.criticalAt))") + resetIn))
                memory.sent["warn.\(q.key).\(cycle)"] = memory.sent["warn.\(q.key).\(cycle)"] ?? now  // don't also warn
            } else if s.warnEnabled, q.used >= s.warnAt {
                fire(UsageAlert(kind: .warning, key: "warn.\(q.key).\(cycle)",
                           title: at,
                           body: L10n.text("alert.passed", language: language, "\(Int(s.warnAt))") + resetIn))
            }
            if s.resetEnabled, let p = prev, p.used >= s.resetFrom, q.used < p.used {
                let passedReset = p.resetsAt.map { now >= $0 } ?? false
                let bigDrop = p.used - q.used >= 40 && q.used <= 10
                if passedReset || bigDrop {
                    fire(UsageAlert(kind: .reset, key: "reset.\(q.key).\(bucket(p.resetsAt)).\(Int(p.used))",
                               title: L10n.text("alert.resetTitle", language: language, q.providerName, q.window),
                               body: L10n.text("alert.resetBody", language: language, "\(Int(q.used))", "\(Int(p.used))")))
                }
            }
            memory.last[q.key] = q
        }
        for b in bills {
            if s.billEnabled, let bill = b.nextBill {
                let left = bill.timeIntervalSince(now)
                if left > 0, left <= Double(s.billDaysBefore) * 86_400 {
                    fire(UsageAlert(kind: .bill, key: "bill.\(b.provider).\(DayKey.of(bill, in: tz))",
                               title: L10n.text("alert.billTitle", language: language, b.providerName, relativeDay(bill, now, tz, language)),
                               body: b.price.map { L10n.text("alert.renewsAt", language: language, $0) } ?? L10n.text("alert.renews", language: language)))
                }
            }
            guard s.creditEnabled else { continue }
            for c in b.credits {
                let left = c.expires.timeIntervalSince(now)
                if left > 0, left <= Double(s.creditDaysBefore) * 86_400 {
                    fire(UsageAlert(kind: .creditExpiry, key: "credit.\(b.provider).\(c.title).\(DayKey.of(c.expires, in: tz))",
                               title: L10n.text("alert.creditTitle", language: language, b.providerName, c.title, c.amount.map { " \($0)" } ?? "", relativeDay(c.expires, now, tz, language)),
                               body: L10n.text("alert.creditBody", language: language, countdown(c.expires, now, language))))
                }
            }
        }
        let horizon = now.addingTimeInterval(-40 * 86_400)
        memory.sent = memory.sent.filter { $0.value >= horizon }
        return out
    }

    static func countdown(_ d: Date, _ now: Date, _ language: AppLanguage) -> String {
        L10n.countdown(to: d, now: now, language: language)
    }

    static func relativeDay(_ d: Date, _ now: Date, _ tz: TimeZone, _ language: AppLanguage) -> String {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = tz
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: now), to: cal.startOfDay(for: d)).day ?? 0
        switch days {
        case 0: return L10n.text("alert.today", language: language)
        case 1: return L10n.text("alert.tomorrow", language: language)
        default: return L10n.text("alert.inDays", language: language, "\(days)")
        }
    }
}

import Foundation

/// What Phosphor can say about Devin from the documented API, and nothing else.
/// Organization ids, emails, session ids, and key text are parsed only so they can be dropped.
public enum DevinUsage {
    public struct Reading: Equatable, Sendable {
        public var sessionsToday: Int
        public var sessions14Days: Int
        /// Sum of `acus_consumed` for sessions started in the window. Nil when the payload
        /// does not report ACU, or when a counted session omits the field.
        public var acuToday: Double?
        public var acu14Days: Double?
        /// Present only when a limits payload includes `cycle_acu_limit`. Remaining is not in that payload.
        public var planLimit: Double?
        public var planRemaining: Double?
        public var resetsAt: Date?

        public init(sessionsToday: Int, sessions14Days: Int, acuToday: Double?, acu14Days: Double?,
                    planLimit: Double? = nil, planRemaining: Double? = nil, resetsAt: Date? = nil) {
            self.sessionsToday = sessionsToday
            self.sessions14Days = sessions14Days
            self.acuToday = acuToday
            self.acu14Days = acu14Days
            self.planLimit = planLimit
            self.planRemaining = planRemaining
            self.resetsAt = resetsAt
        }
    }

    /// The org used to list sessions. Never display this string.
    public static func sessionsOrgID(_ object: [String: Any]) -> String? {
        for key in ["devin_sessions_org_id", "primary_billing_org_id", "org_id"] {
            if let value = object[key] as? String, !value.isEmpty { return value }
            if let value = (object[key] as? NSNumber)?.stringValue, !value.isEmpty { return value }
        }
        return nil
    }

    public static func planLimit(from object: [String: Any]) -> Double? {
        if let direct = number(object["cycle_acu_limit"]) { return direct }
        let items = object["items"] as? [[String: Any]] ?? []
        let limits = items.compactMap { number($0["cycle_acu_limit"]) }
        return limits.max()
    }

    /// `reportsACU` is true only for a session list whose schema includes `acus_consumed`.
    public static func reading(sessions: [[String: Any]], now: Date = Date(), calendar: Calendar = .current,
                               reportsACU: Bool, planLimit: Double? = nil) -> Reading {
        let startToday = calendar.startOfDay(for: now)
        let start14 = calendar.date(byAdding: .day, value: -13, to: startToday) ?? startToday
        var today = 0
        var fortnight = 0
        var acuToday = 0.0
        var acu14 = 0.0
        var todayComplete = reportsACU
        var fortnightComplete = reportsACU
        for session in sessions {
            guard let created = instant(session["created_at"]) else { continue }
            let acu = number(session["acus_consumed"])
            if created >= start14 {
                fortnight += 1
                if let acu { acu14 += acu } else { fortnightComplete = false }
            }
            if created >= startToday {
                today += 1
                if let acu { acuToday += acu } else { todayComplete = false }
            }
        }
        return Reading(sessionsToday: today,
                       sessions14Days: fortnight,
                       acuToday: todayComplete ? acuToday : nil,
                       acu14Days: fortnightComplete ? acu14 : nil,
                       planLimit: planLimit)
    }

    /// Session objects from either a v1 `{sessions:[]}` body or a v3 `{items:[]}` body.
    public static func sessionItems(_ object: [String: Any]) -> [[String: Any]] {
        if let items = object["items"] as? [[String: Any]] { return items }
        if let sessions = object["sessions"] as? [[String: Any]] { return sessions }
        return []
    }

    public static func hasNextPage(_ object: [String: Any]) -> Bool {
        object["has_next_page"] as? Bool == true
    }

    public static func endCursor(_ object: [String: Any]) -> String? {
        object["end_cursor"] as? String
    }

    /// Lines safe to draw. They contain counts and the words ACU, sessions, and unavailable. No ids.
    public static func publicLines(_ reading: Reading) -> [String] {
        var lines = [
            "sessions today \(reading.sessionsToday)",
            "sessions 14d \(reading.sessions14Days)",
        ]
        if let acu = reading.acuToday { lines.append("acu today \(format(acu))") }
        else { lines.append("acu today unavailable") }
        if let acu = reading.acu14Days { lines.append("acu 14d \(format(acu))") }
        else { lines.append("acu 14d unavailable") }
        if let limit = reading.planLimit { lines.append("plan limit \(format(limit))") }
        else { lines.append("plan limit unavailable") }
        if let left = reading.planRemaining { lines.append("plan remaining \(format(left))") }
        else { lines.append("plan remaining unavailable") }
        if reading.resetsAt == nil { lines.append("billing reset unavailable") }
        return lines
    }

    public static func containsAccountIdentifier(_ text: String) -> Bool {
        let lower = text.lowercased()
        if lower.contains("@") { return true }
        if lower.contains("org-") { return true }
        if lower.contains("devin-") { return true }
        if lower.contains("cog_") { return true }
        if lower.contains("apk_") { return true }
        if lower.contains("service-user") { return true }
        return false
    }

    private static func format(_ value: Double) -> String {
        if value == value.rounded() { return String(Int(value)) }
        return String(format: "%.2f", value)
    }

    private static func number(_ value: Any?) -> Double? {
        if let value = value as? Double { return value }
        if let value = value as? Int { return Double(value) }
        if let value = value as? NSNumber { return value.doubleValue }
        if let value = value as? String, let parsed = Double(value) { return parsed }
        return nil
    }

    private static func instant(_ value: Any?) -> Date? {
        if let number = number(value) {
            let seconds = number > 1_000_000_000_000 ? number / 1000 : number
            return Date(timeIntervalSince1970: seconds)
        }
        guard let text = value as? String else { return nil }
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = fractional.date(from: text) { return date }
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        return plain.date(from: text)
    }
}

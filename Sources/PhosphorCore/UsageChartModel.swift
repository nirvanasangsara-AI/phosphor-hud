import Foundation

/// One bar in the 14-day usage chart. `plotted` may be taller than `actual` so a
/// tiny today bar stays visible; the number shown to the user is always `actual`.
public struct ChartBar: Equatable, Sendable, Identifiable {
    public var id: String { "\(day)|\(source)" }
    public var day: String
    public var source: String
    public var actual: Double
    public var plotted: Double
    public var isToday: Bool

    public init(day: String, source: String, actual: Double, plotted: Double, isToday: Bool) {
        self.day = day
        self.source = source
        self.actual = actual
        self.plotted = plotted
        self.isToday = isToday
    }
}

/// Local-day chart data. Bars are keyed by "yyyy-MM-dd" in `tz`, not by Date,
/// so Swift Charts cannot bucket a KST midnight into the previous UTC day.
public enum UsageChartModel {
    /// Share of the tallest bar. A today value above zero but under this is drawn at this height.
    public static let todayMinShare = 0.08

    /// Bar index for an x inside the plot, 0 at the oldest day. Nil when x is outside the plot.
    /// Bands are equal widths. The right edge belongs to the last day.
    public static func slotIndex(x: Double, plotWidth: Double, count: Int) -> Int? {
        guard count > 0, plotWidth > 0, x >= 0, x <= plotWidth else { return nil }
        if x >= plotWidth { return count - 1 }
        let i = Int((x / plotWidth) * Double(count))
        return min(count - 1, max(0, i))
    }

    /// `count` local midnights ending today, oldest first. Calendar days, not 86400-second steps.
    public static func slots(now: Date, tz: TimeZone, count: Int = 14) -> [String] {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = tz
        let start = cal.startOfDay(for: now)
        return (0..<count).reversed().compactMap { ago in
            guard let day = cal.date(byAdding: .day, value: -ago, to: start) else { return nil }
            return DayKey.of(day, in: tz)
        }
    }

    /// One letter, Sunday through Saturday: S M T W T F S. From the local calendar, not UTC.
    public static func weekdayLetter(_ key: String, tz: TimeZone) -> String {
        let names = ["S", "M", "T", "W", "T", "F", "S"]
        return names[weekdayIndex(key, tz: tz)]
    }

    /// "Mon", from the same local calendar as the bar.
    public static func weekdayName(_ key: String, tz: TimeZone) -> String {
        let names = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
        return names[weekdayIndex(key, tz: tz)]
    }

    private static func weekdayIndex(_ key: String, tz: TimeZone) -> Int {
        guard let date = DayKey.date(key, in: tz) else { return 0 }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = tz
        let weekday = cal.component(.weekday, from: date)
        return min(6, max(0, weekday - 1))
    }

    public struct DayLine: Equatable, Sendable {
        public var source: String
        public var tokens: Int
        public var cost: Double
        public init(source: String, tokens: Int, cost: Double) {
            self.source = source
            self.tokens = tokens
            self.cost = cost
        }
    }

    public struct DayDetail: Equatable, Sendable {
        public var key: String
        public var weekday: String
        public var dateText: String
        public var lines: [DayLine]
        public var totalTokens: Int
        public var totalCost: Double
        public init(key: String, weekday: String, dateText: String, lines: [DayLine], totalTokens: Int, totalCost: Double) {
            self.key = key
            self.weekday = weekday
            self.dateText = dateText
            self.lines = lines
            self.totalTokens = totalTokens
            self.totalCost = totalCost
        }
    }

    public static func detail(day: String, totals: [UsageLedger.DayTotal], tz: TimeZone) -> DayDetail {
        let rows = totals.filter { $0.day == day }.sorted { $0.source < $1.source }
        let lines = rows.map { DayLine(source: $0.source, tokens: $0.tokens, cost: $0.cost) }
        return DayDetail(key: day, weekday: weekdayName(day, tz: tz), dateText: shortLabel(day),
                         lines: lines,
                         totalTokens: lines.reduce(0) { $0 + $1.tokens },
                         totalCost: lines.reduce(0) { $0 + $1.cost })
    }

    /// "11/29", or "29" when `showMonth` is false. Built from the key, not from a Date.
    public static func shortLabel(_ key: String, showMonth: Bool = true) -> String {
        let p = key.split(separator: "-")
        guard p.count == 3, let month = Int(p[1]), let day = Int(p[2]) else { return key }
        return showMonth ? "\(month)/\(day)" : "\(day)"
    }

    public static func month(of key: String) -> Int? {
        let p = key.split(separator: "-")
        guard p.count == 3 else { return nil }
        return Int(p[1])
    }

    public struct AxisLabel: Equatable, Sendable, Identifiable {
        public var id: String { key }
        public var key: String
        public var text: String
        public var isToday: Bool
    }

    /// First day, today, and at most one day between them.
    /// Neighbors are omitted: "11/28" centered on the bar beside "11/30" draws as "11/2811…".
    /// The ends are drawn by the view at the leading and trailing edges, not centered on the first and last bars.
    public static func axisLabels(_ slots: [String], minGap: Int = 4) -> [AxisLabel] {
        guard let first = slots.first, let last = slots.last else { return [] }
        var indexes = [0]
        if slots.count > 1 {
            let mid = slots.count / 2
            let lastIndex = slots.count - 1
            if mid >= minGap && lastIndex - mid >= minGap {
                indexes.append(mid)
            }
            indexes.append(lastIndex)
        }
        var previousMonth: Int?
        return indexes.map { i in
            let key = slots[i]
            let month = Self.month(of: key)
            let showMonth = previousMonth == nil || previousMonth != month
            previousMonth = month
            return AxisLabel(key: key, text: shortLabel(key, showMonth: showMonth), isToday: key == last)
        }
    }

    /// Day keys the axis names. First and last are always included, and no two are closer than `minGap` slots.
    public static func axisKeys(_ slots: [String]) -> [String] {
        axisLabels(slots).map(\.key)
    }

    /// One bar per source per day, plus a zero bar for a day with nothing.
    /// Today's positive total is lifted to `todayMinShare` of the tallest actual bar when it is smaller.
    public static func bars(slots: [String], totals: [UsageLedger.DayTotal], cost: Bool,
                            minShare: Double = todayMinShare) -> [ChartBar] {
        let today = slots.last
        let allowed = Set(slots)
        var byDay: [String: [UsageLedger.DayTotal]] = [:]
        for row in totals where allowed.contains(row.day) {
            byDay[row.day, default: []].append(row)
        }
        var bars: [ChartBar] = []
        for day in slots {
            let rows = (byDay[day] ?? []).sorted { $0.source < $1.source }
            if rows.isEmpty {
                bars.append(ChartBar(day: day, source: "", actual: 0, plotted: 0, isToday: day == today))
                continue
            }
            for row in rows {
                let value = cost ? row.cost : Double(row.tokens)
                bars.append(ChartBar(day: day, source: row.source, actual: value, plotted: value, isToday: day == today))
            }
        }
        let tallest = bars.map(\.actual).max() ?? 0
        let floor = tallest * minShare
        guard floor > 0, let today else { return bars }
        let todaySum = bars.filter { $0.day == today }.reduce(0) { $0 + $1.actual }
        guard todaySum > 0, todaySum < floor else { return bars }
        let lift = floor - todaySum
        if let idx = bars.indices.filter({ bars[$0].day == today && bars[$0].actual > 0 })
            .max(by: { bars[$0].actual < bars[$1].actual }) {
            bars[idx].plotted += lift
        }
        return bars
    }

    /// Model lines for a pinned day-card note. A missing cost is left out. Session count and
    /// time of day are not in the ledger, so they are not listed.
    public static func serviceLines(name: String, summary: String, models: [(name: String, detail: String, cost: String?)]) -> [String] {
        var lines = ["\(name)  \(summary)"]
        for model in models {
            if let cost = model.cost, !cost.isEmpty {
                lines.append("\(model.name) · \(model.detail) · \(cost)")
            } else {
                lines.append("\(model.name) · \(model.detail)")
            }
        }
        return lines
    }
}

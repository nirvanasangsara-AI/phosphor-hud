import Foundation
import Testing
@testable import PhosphorCore

@Suite struct UsageChartTests {
    private var seoul: TimeZone { TimeZone(identifier: "Asia/Seoul")! }

    /// 2026-11-29 00:30 in Seoul is still 2026-11-28 in UTC. The chart key must stay the 29th.
    @Test func seoulMidnightStaysOnTheLocalDay() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = seoul
        let early = cal.date(from: DateComponents(timeZone: seoul, year: 2026, month: 11, day: 29, hour: 0, minute: 30))!
        #expect(DayKey.of(early, in: seoul) == "2026-11-29")
        #expect(DayKey.of(early, in: TimeZone(secondsFromGMT: 0)!) == "2026-11-28")

        let slots = UsageChartModel.slots(now: early, tz: seoul)
        #expect(slots.count == 14)
        #expect(slots.last == "2026-11-29")
        #expect(slots.first == "2026-11-16")
        #expect(UsageChartModel.axisKeys(slots).contains("2026-11-29"))
        #expect(UsageChartModel.shortLabel("2026-11-29") == "11/29")

        let totals = [UsageLedger.DayTotal(day: "2026-11-29", source: "claude", tokens: 10, cost: 1, unpricedTokens: 0)]
        let bars = UsageChartModel.bars(slots: slots, totals: totals, cost: false)
        let today = bars.filter { $0.day == "2026-11-29" && $0.source == "claude" }
        #expect(today.count == 1)
        #expect(today[0].isToday)
        #expect(bars.map(\.day).filter { $0 == "2026-11-28" }.count >= 1)
        #expect(!bars.contains { $0.day == "2026-11-28" && $0.source == "claude" && $0.actual == 10 })
    }

    @Test func fourteenSlotsFillMissingDaysWithZeroAndLiftATinyToday() {
        let tz = TimeZone(secondsFromGMT: 9 * 3600)!
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = tz
        let now = cal.date(from: DateComponents(timeZone: tz, year: 2026, month: 11, day: 29, hour: 15))!
        let slots = UsageChartModel.slots(now: now, tz: tz)
        let today = slots.last!
        let yesterday = slots[slots.count - 2]
        let totals = [
            UsageLedger.DayTotal(day: yesterday, source: "claude", tokens: 0, cost: 99, unpricedTokens: 0),
            UsageLedger.DayTotal(day: today, source: "claude", tokens: 0, cost: 0.16, unpricedTokens: 0),
        ]
        let bars = UsageChartModel.bars(slots: slots, totals: totals, cost: true)
        #expect(bars.count == 14)
        let zeros = bars.filter { $0.actual == 0 && $0.plotted == 0 }
        #expect(zeros.count == 12)
        let todayBar = bars.first { $0.day == today }!
        #expect(todayBar.actual == 0.16)
        #expect(todayBar.plotted >= 99 * UsageChartModel.todayMinShare - 0.001)
        #expect(todayBar.plotted > todayBar.actual)
        let yesterdayBar = bars.first { $0.day == yesterday }!
        #expect(yesterdayBar.plotted == 99)
        #expect(UsageChartModel.axisKeys(slots).last == today)
    }
}

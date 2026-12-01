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
        let labels = UsageChartModel.axisLabels(slots)
        #expect(labels.first?.key == slots.first)
        #expect(labels.last?.key == "2026-11-29")
        #expect(labels.last?.isToday == true)
        #expect(labels.last?.text == "29")
        #expect(labelGaps(slots, labels).allSatisfy { $0 >= 4 })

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

    /// 08:56 KST on 30 Nov. The last two calendar days must not both be labeled.
    @Test func november30LabelsKeepTheEndsApart() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = seoul
        let morning = cal.date(from: DateComponents(timeZone: seoul, year: 2026, month: 11, day: 30, hour: 8, minute: 56))!
        let slots = UsageChartModel.slots(now: morning, tz: seoul)
        #expect(slots.count == 14)
        #expect(slots.first == "2026-11-17")
        #expect(slots.last == "2026-11-30")
        let labels = UsageChartModel.axisLabels(slots)
        #expect(labels.map(\.text) == ["11/17", "24", "30"])
        #expect(labelGaps(slots, labels) == [7, 6])
        #expect(!labels.contains { $0.text == "11/28" || $0.text == "11/29" })
        let letters = slots.map { UsageChartModel.weekdayLetter($0, tz: seoul) }
        #expect(letters.count == 14)
        #expect(letters.allSatisfy { $0.count == 1 })
        #expect(UsageChartModel.weekdayName("2026-11-30", tz: seoul) == "Mon")
        #expect(letters.last == "M")
        let detail = UsageChartModel.detail(day: "2026-11-30", totals: [
            UsageLedger.DayTotal(day: "2026-11-30", source: "claude", tokens: 100, cost: 1.5, unpricedTokens: 0),
            UsageLedger.DayTotal(day: "2026-11-30", source: "codex", tokens: 40, cost: 0.4, unpricedTokens: 0),
            UsageLedger.DayTotal(day: "2026-11-29", source: "claude", tokens: 9, cost: 0.1, unpricedTokens: 0),
        ], tz: seoul)
        #expect(detail.weekday == "Mon")
        #expect(detail.dateText == "11/30")
        let dec1 = cal.date(from: DateComponents(timeZone: seoul, year: 2026, month: 12, day: 1, hour: 9))!
        let crossed = UsageChartModel.axisLabels(UsageChartModel.slots(now: dec1, tz: seoul))
        #expect(crossed.map(\.text) == ["11/18", "25", "12/1"])
        #expect(crossed.last?.isToday == true)
        let decSlots = UsageChartModel.slots(now: dec1, tz: seoul)
        #expect(decSlots.last == "2026-12-01")
        #expect(decSlots.last != "2026-11-28")
        #expect(UsageChartModel.slotIndex(x: 0, plotWidth: 140, count: 14) == 0)
        #expect(UsageChartModel.slotIndex(x: 10, plotWidth: 140, count: 14) == 1)
        #expect(UsageChartModel.slotIndex(x: 140, plotWidth: 140, count: 14) == 13)
        #expect(UsageChartModel.slotIndex(x: -1, plotWidth: 140, count: 14) == nil)
        let band = 140.0 / 14.0
        let monday = UsageChartModel.slotIndex(x: band * 12 + 0.5, plotWidth: 140, count: 14)
        let tuesday = UsageChartModel.slotIndex(x: band * 13 + 0.5, plotWidth: 140, count: 14)
        #expect(monday == 12)
        #expect(tuesday == 13)
        #expect(monday != tuesday)
        #expect(detail.lines.map(\.source) == ["claude", "codex"])
        #expect(detail.totalTokens == 140)
        #expect(abs(detail.totalCost - 1.9) < 0.001)
    }

    @Test func aDayListsModelsAndDoesNotInventAPrice() {
        var ledger = UsageLedger()
        ledger.days = ["2026-12-01": [
            "claude|opus": TokenUsage(input: 10, output: 4, cacheRead: 2, cacheWrite: 1),
            "codex|gpt": TokenUsage(input: 3, loggedCost: 0.5),
        ]]
        let rows = ledger.services(on: "2026-12-01", prices: PriceTable())
        #expect(rows.map(\.source) == ["claude", "codex"])
        #expect(rows[0].models[0].usage.output == 4)
        #expect(rows[0].models[0].cost == nil)
        #expect(rows[1].models[0].cost == 0.5)
    }

    @Test func everyPinnedRowHasATipThatIsNotJustTheLabel() {
        let rows = DayCardNotes.make(
            titleLabel: "Tue 12/1",
            weekday: "Tuesday",
            date: "12/1",
            macs: ["Studio", "Mini"],
            ledger: "ledger 09:14",
            services: [DayCardNotes.Service(
                id: "claude",
                label: "Claude  12k · $1.20",
                name: "Claude",
                summary: "12k · $1.20",
                models: [("opus", "in 10 · out 4 · cache 3", nil)]
            )],
            totalLabel: "Total 12k · $1.20",
            totals: [DayCardNotes.TotalLine(name: "Claude", tokens: "12k", parts: "in 8k · out 3k · cache 1k")],
            share: "140% of the 14-day average")
        #expect(rows.map(\.id) == ["title", "claude", "total"])
        for row in rows {
            let tip = row.tip.trimmingCharacters(in: .whitespacesAndNewlines)
            let label = row.label.trimmingCharacters(in: .whitespacesAndNewlines)
            #expect(!tip.isEmpty)
            #expect(tip != label)
        }
        #expect(rows[0].tip.contains("Tuesday"))
        #expect(rows[0].tip.contains("Studio"))
        #expect(rows[0].tip.contains("ledger 09:14"))
        #expect(rows[1].tip.contains("opus"))
        #expect(!rows[1].tip.contains("Sessions"))
        #expect(!rows[1].tip.contains("Time range"))
        #expect(rows[2].tip.contains("in 8k"))
        #expect(rows[2].tip.contains("140% of the 14-day average"))
        #expect(DayCardNotes.sharePercent(dayTokens: 140, fourteenDayAverage: 100) == 140)
        #expect(DayCardNotes.sharePercent(dayTokens: 10, fourteenDayAverage: 0) == nil)
        #expect(DayCardNotes.tokenParts(input: 0, output: 4, cache: 0, text: { "\($0)" }) == "out 4")
        let regions = HoverRegion.card(rows)
        for id in ["title", "claude", "total"] {
            let region = regions.first { $0.id == id }
            #expect(region != nil)
            #expect(!(region?.text.isEmpty ?? true))
        }
    }

    @Test func aPinnedServiceNoteOmitsUnknownSessionAndTime() {
        let lines = UsageChartModel.serviceLines(
            name: "Claude",
            summary: "12k · $1.20",
            models: [("opus", "in 10 · out 4 · cache 3", nil)]
        )
        let text = lines.joined(separator: "\n")
        #expect(text.contains("Claude"))
        #expect(text.contains("opus"))
        #expect(!text.contains("unavailable"))
        #expect(!text.contains("Sessions"))
        #expect(!text.contains("Time range"))
    }

    private func labelGaps(_ slots: [String], _ labels: [UsageChartModel.AxisLabel]) -> [Int] {
        let indexes = labels.compactMap { slots.firstIndex(of: $0.key) }
        return zip(indexes, indexes.dropFirst()).map { $1 - $0 }
    }
}

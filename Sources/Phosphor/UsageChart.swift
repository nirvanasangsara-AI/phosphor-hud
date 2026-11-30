import SwiftUI
import Charts
import PhosphorCore

/// Last 14 local days of tokens (or API-equivalent cost), stacked by tool.
/// Days are category strings, not dates, so Swift Charts cannot shift a KST midnight into the previous UTC day.
struct UsageChartView: View {
    @ObservedObject var logs: UsageLogs
    @ObservedObject var prefs = Prefs.shared
    let theme: Theme

    private var slots: [String] { UsageChartModel.slots(now: Date(), tz: .current) }
    private var bars: [ChartBar] { UsageChartModel.bars(slots: slots, totals: logs.daily, cost: showCost) }
    private var showCost: Bool { prefs.chartCost && logs.pricesReady }
    private var sourcesShown: [String] {
        UsageLogs.sources.filter { id in bars.contains { $0.source == id && $0.actual > 0 } }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Rectangle().fill(theme.dim.opacity(0.18)).frame(height: 1).padding(.bottom, 2)
            header
            plotOrStatus
            totals
        }
    }

    private var header: some View {
        HStack(spacing: 6) {
            Text(theme.name(showCost ? "API-equivalent cost · 14 days" : "Tokens · 14 days"))
                .font(theme.font(10, .semibold)).foregroundStyle(theme.dim)
            Spacer(minLength: 4)
            scopeButton(title: showCost ? "tokens" : "cost",
                        help: "Switch between tokens and estimated API-equivalent cost") {
                prefs.chartCost.toggle()
            }
            scopeButton(title: T.t(logs.allMacs ? "chart.allMacs" : "chart.thisMac"),
                        help: logs.allMacs
                        ? "Combined usage from each Mac's ledger in iCloud Drive. Click for this Mac only."
                        : "This Mac only. Click to add the other Macs once their ledger files are in iCloud Drive.") {
                logs.toggleMacScope()
            }
        }
    }

    private func scopeButton(title: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(theme.name(title)).font(theme.font(9, .semibold))
                .padding(.horizontal, 6).padding(.vertical, 1)
                .background(Capsule().fill(theme.fg.opacity(0.12)))
                .foregroundStyle(theme.fg)
        }
        .buttonStyle(.plain)
        .help(help)
    }

    @ViewBuilder private var plotOrStatus: some View {
        if logs.scanning && bars.allSatisfy({ $0.actual == 0 }) {
            Text(theme.name("Reading local logs… (first scan can take a few minutes)"))
                .font(theme.font(9)).foregroundStyle(theme.dim)
        } else {
            plot
        }
    }

    private var plot: some View {
        VStack(spacing: 2) {
            Chart(bars) { bar in
                BarMark(x: .value("Day", bar.day), y: .value(showCost ? "USD" : "Tokens", bar.plotted))
                    .foregroundStyle(color(for: bar))
            }
            .chartXAxis(.hidden)
            .chartYAxis { valueAxis }
            .chartLegend(position: .bottom, spacing: 4) { legend }
            .frame(height: logs.hostShares.count > 1 ? 124 : 110)
            dayLabels
        }
    }

    /// Leading first day, trailing today. Swift Charts centers a label on each bar, which clips the ends and overlaps the last two.
    private var dayLabels: some View {
        let labels = UsageChartModel.axisLabels(slots)
        return HStack(spacing: 0) {
            ForEach(Array(labels.enumerated()), id: \.element.id) { index, label in
                if index > 0 { Spacer(minLength: 12) }
                Text(label.text)
                    .font(theme.font(8, label.isToday ? .bold : .regular))
                    .foregroundStyle(label.isToday ? theme.fg : theme.dim)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
        }
    }

    private var valueAxis: some AxisContent {
        AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { value in
            AxisGridLine().foregroundStyle(theme.dim.opacity(0.25))
            AxisValueLabel {
                if let amount = value.as(Double.self) {
                    Text(yLabel(amount)).font(theme.font(8)).foregroundStyle(theme.dim)
                }
            }
        }
    }

    private var legend: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                ForEach(sourcesShown, id: \.self) { id in
                    HStack(spacing: 3) {
                        Circle().fill(theme.tint(ProviderInfo.lookup(id))).frame(width: 6, height: 6)
                        Text(theme.name(ProviderInfo.lookup(id).name)).font(theme.font(8)).foregroundStyle(theme.dim)
                    }
                }
            }
            if logs.hostShares.count > 1 {
                Text(logs.hostShares.map { "\($0.name) \(Fmt.amount($0.cost, "usd"))" }.joined(separator: " · "))
                    .font(theme.font(8)).foregroundStyle(theme.dim).lineLimit(1)
            }
        }
    }

    private var totals: some View {
        Group {
            if !logs.pricesReady && logs.total(days: 30).cost == 0 {
                Text(theme.name(T.t("logs.priceMissing")))
                    .font(theme.font(9, .semibold)).foregroundStyle(theme.warn).lineLimit(1)
            } else {
                HStack(spacing: 8) {
                    summary("Today", logs.total(days: 1))
                    summary("7D", logs.total(days: 7))
                    summary("30D", logs.total(days: 30))
                }
            }
        }
        .help(helpText)
    }

    private var helpText: String {
        let whereFrom = logs.allMacs
            ? "Combined from each Mac that has published a ledger. "
            : "This Mac only. "
        return whereFrom
            + "Tokens counted from Claude Code / Codex / Gemini CLI / Cline / Roo Code logs, priced at "
            + "API list rates (LiteLLM's public price table). Subscriptions don't bill this way: it shows what the same "
            + "use would cost on the API. Models without a list price are counted but not priced. "
            + "A tiny today bar is drawn taller so it stays visible; the Today number is the real amount."
    }

    private func color(for bar: ChartBar) -> Color {
        bar.source.isEmpty ? theme.dim.opacity(0.25) : theme.tint(ProviderInfo.lookup(bar.source))
    }

    private func yLabel(_ amount: Double) -> String {
        if !showCost { return Fmt.compact(amount) }
        return amount == amount.rounded() ? "$" + Fmt.compact(amount) : Fmt.amount(amount, "usd")
    }

    private func summary(_ label: String, _ s: UsageLedger.Summary) -> some View {
        HStack(spacing: 3) {
            Text(theme.name(label)).font(theme.font(9)).foregroundStyle(theme.dim)
                .lineLimit(1).fixedSize()
            Text(Fmt.amount(s.cost, "usd")).font(theme.font(10, .bold)).monospacedDigit().foregroundStyle(theme.fg)
                .lineLimit(1).fixedSize()
            Text(Fmt.compact(Double(s.tokens))).font(theme.font(9)).monospacedDigit().foregroundStyle(theme.dim)
                .lineLimit(1).fixedSize()
        }
    }
}

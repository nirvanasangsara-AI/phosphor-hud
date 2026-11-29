import SwiftUI
import Charts
import PhosphorCore

/// Last 14 days of tokens (or API-equivalent cost) from local session logs, stacked by tool.
struct UsageChartView: View {
    @ObservedObject var logs: UsageLogs
    @ObservedObject var prefs = Prefs.shared
    let theme: Theme

    private var slots: [String] { UsageChartModel.slots(now: Date(), tz: .current) }

    private var bars: [ChartBar] {
        UsageChartModel.bars(slots: slots, totals: logs.daily, cost: showCost)
    }

    private var axisKeys: [String] { UsageChartModel.axisKeys(slots) }

    /// Dollars only when a price table is actually loaded. An empty table must not draw a $0 chart.
    private var showCost: Bool { prefs.chartCost && logs.pricesReady }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Rectangle().fill(theme.dim.opacity(0.18)).frame(height: 1).padding(.bottom, 2)
            HStack(spacing: 6) {
                Text(theme.name(showCost ? "API-equivalent cost · 14 days" : "Tokens · 14 days"))
                    .font(theme.font(10, .semibold)).foregroundStyle(theme.dim)
                Spacer(minLength: 4)
                Button { prefs.chartCost.toggle() } label: {
                    Text(theme.name(showCost ? "tokens" : "cost")).font(theme.font(9, .semibold))
                        .padding(.horizontal, 6).padding(.vertical, 1)
                        .background(Capsule().fill(theme.fg.opacity(0.12)))
                        .foregroundStyle(theme.fg)
                }
                .buttonStyle(.plain)
                .help("Switch between tokens and estimated API-equivalent cost")
                Button { logs.toggleMacScope() } label: {
                    Text(theme.name(T.t(logs.allMacs ? "chart.allMacs" : "chart.thisMac")))
                        .font(theme.font(9, .semibold))
                        .padding(.horizontal, 6).padding(.vertical, 1)
                        .background(Capsule().fill(theme.fg.opacity(0.12)))
                        .foregroundStyle(theme.fg)
                }
                .buttonStyle(.plain)
                .help(logs.allMacs
                      ? "Combined usage from each Mac's ledger in iCloud Drive. Click for this Mac only."
                      : "This Mac only. Click to add the other Macs once their ledger files are in iCloud Drive.")
            }
            if logs.scanning && bars.allSatisfy({ $0.actual == 0 }) {
                Text(theme.name("Reading local logs… (first scan can take a few minutes)"))
                    .font(theme.font(9)).foregroundStyle(theme.dim)
            } else {
                chartBody
                .chartXAxis {
                    AxisMarks { v in
                        if let key = v.as(String.self), axisKeys.contains(key) {
                            AxisValueLabel(centered: true) {
                                Text(UsageChartModel.shortLabel(key))
                                    .font(theme.font(8, key == slots.last ? .bold : .regular))
                                    .foregroundStyle(key == slots.last ? theme.fg : theme.dim)
                            }
                        }
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { v in
                        AxisGridLine().foregroundStyle(theme.dim.opacity(0.25))
                        AxisValueLabel {
                            if let d = v.as(Double.self) {
                                Text(showCost ? (d == d.rounded() ? "$" + Fmt.compact(d) : Fmt.amount(d, "usd")) : Fmt.compact(d)).font(theme.font(8)).foregroundStyle(theme.dim)
                            }
                        }
                    }
                }
                .chartLegend(position: .bottom, spacing: 4) {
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
                .frame(height: logs.hostShares.count > 1 ? 124 : 110)
            }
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
            .help((logs.allMacs
                   ? "Combined from each Mac that has published a ledger. "
                   : "This Mac only. ")
                  + "Tokens counted from Claude Code / Codex / Gemini CLI / Cline / Roo Code logs, priced at "
                  + "API list rates (LiteLLM's public price table). Subscriptions don't bill this way: it shows what the same "
                  + "use would cost on the API. Models without a list price are counted but not priced. "
                  + "A tiny today bar is drawn taller so it stays visible; the Today number is the real amount.")
        }
    }

    private var chartBody: some View {
        let chart = Chart(bars) { bar in
            if bar.source.isEmpty {
                BarMark(x: .value("Day", bar.day), y: .value(showCost ? "USD" : "Tokens", bar.plotted))
                    .foregroundStyle(theme.dim.opacity(0.25))
            } else {
                BarMark(x: .value("Day", bar.day), y: .value(showCost ? "USD" : "Tokens", bar.plotted))
                    .foregroundStyle(by: .value("Tool", ProviderInfo.lookup(bar.source).name))
            }
        }
        if sourcesShown.isEmpty {
            return AnyView(chart)
        }
        return AnyView(chart.chartForegroundStyleScale(domain: legendNames, range: legendTints))
    }

    private var sourcesShown: [String] {
        UsageLogs.sources.filter { s in bars.contains { $0.source == s && $0.actual > 0 } }
    }

    private var legendNames: [String] {
        let names = sourcesShown.map { ProviderInfo.lookup($0).name }
        return names.isEmpty ? [""] : names
    }

    private var legendTints: [Color] {
        let tints = sourcesShown.map { theme.tint(ProviderInfo.lookup($0)) }
        return tints.isEmpty ? [theme.dim.opacity(0.35)] : tints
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

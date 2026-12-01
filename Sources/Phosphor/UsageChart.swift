import SwiftUI
import Charts
import PhosphorCore

/// Last 14 local days of tokens (or API-equivalent cost), stacked by tool.
/// Days are category strings, not dates, so Swift Charts cannot shift a KST midnight into the previous UTC day.
struct UsageChartView: View {
    @ObservedObject var logs: UsageLogs
    @ObservedObject var prefs = Prefs.shared
    let theme: Theme
    @State private var hoverDay: String?
    @State private var pinnedDay: String?
    @State private var hoverSource: String?
    @State private var chartInside = false
    @State private var cardInside = false

    private let chartHeight: CGFloat = 96
    private var slots: [String] { UsageChartModel.slots(now: Date(), tz: .current) }
    private var bars: [ChartBar] { UsageChartModel.bars(slots: slots, totals: logs.daily, cost: showCost) }
    private var showCost: Bool { prefs.chartCost && logs.pricesReady }
    /// Hover wins so the bar under the pointer is the one on screen. A click keeps that day after the pointer leaves.
    private var shownDay: String? { hoverDay ?? pinnedDay }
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
        VStack(alignment: .leading, spacing: 2) {
            chartAndDetail
            weekdayRow
            dayLabels
            legend
        }
    }

    /// The chart stays 96pt. The pointer reads that chart's plot frame on every move, so a later bar replaces the first day.
    private var chartAndDetail: some View {
        VStack(alignment: .leading, spacing: 8) {
            chart.frame(height: chartHeight)
            if let day = shownDay {
                dayCard(day)
                    .background(RowTracker(onChange: { inside in
                        cardInside = inside
                        if !inside {
                            hoverSource = nil
                            scheduleClear()
                        }
                    }))
                    .onTapGesture {
                        if pinnedDay == day { pinnedDay = nil }
                    }
            }
        }
    }

    private var chart: some View {
        Chart(bars) { bar in
            BarMark(x: .value("Day", bar.day), y: .value(showCost ? "USD" : "Tokens", bar.plotted))
                .foregroundStyle(color(for: bar))
        }
        .chartXAxis(.hidden)
        .chartYAxis { valueAxis }
        .chartLegend(.hidden)
        .chartOverlay { proxy in
            GeometryReader { geo in
                ChartPointer(onMove: { point in
                    guard let point else {
                        chartInside = false
                        scheduleClear()
                        return
                    }
                    chartInside = true
                    guard let day = day(at: point, proxy: proxy, geo: geo) else { return }
                    hoverDay = day
                }, onClick: { point in
                    guard let day = day(at: point, proxy: proxy, geo: geo) else { return }
                    hoverDay = day
                    pinnedDay = pinnedDay == day ? nil : day
                })
            }
        }
    }

    private func day(at point: CGPoint, proxy: ChartProxy, geo: GeometryProxy) -> String? {
        guard let anchor = proxy.plotFrame else { return nil }
        let frame = geo[anchor]
        let x = point.x - frame.origin.x
        guard let idx = UsageChartModel.slotIndex(x: x, plotWidth: frame.width, count: slots.count) else { return nil }
        return slots[idx]
    }

    private func scheduleClear() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
            guard !chartInside, !cardInside, pinnedDay == nil else { return }
            hoverDay = nil
            hoverSource = nil
        }
    }

    private func dayCard(_ day: String) -> some View {
        let detail = UsageChartModel.detail(day: day, totals: logs.daily, tz: .current)
        let services = logs.services(on: day)
        let notes = dayNotes(day: day, detail: detail, services: services)
        let byID = Dictionary(uniqueKeysWithValues: notes.map { ($0.id, $0) })
        return VStack(alignment: .leading, spacing: 6) {
            if let title = byID["title"] {
                dayRow(id: title.id, tip: title.tip) {
                    Text(theme.name(title.label))
                        .font(theme.font(14, .semibold)).foregroundStyle(theme.fg)
                }
            }
            if services.isEmpty {
                Text(theme.name("No usage")).font(theme.font(12)).foregroundStyle(theme.dim)
            }
            ForEach(services, id: \.source) { service in
                serviceBlock(service, tip: byID[service.source]?.tip ?? "")
            }
            if let total = byID["total"] {
                dayRow(id: total.id, tip: total.tip) {
                    Text(theme.name(total.label))
                        .font(theme.font(13, .semibold)).foregroundStyle(theme.fg)
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.track.opacity(0.95), in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(theme.dim.opacity(0.35), lineWidth: 1))
    }

    /// A row in the pinned day card. The note is a view under the row, not a `.help` tooltip.
    private func dayRow<V: View>(id: String, tip: String, @ViewBuilder content: () -> V) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            content()
            if pinnedDay != nil, hoverSource == id, !tip.isEmpty {
                Text(theme.name(tip))
                    .font(theme.font(11))
                    .foregroundStyle(theme.fg)
                    .padding(6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(theme.fg.opacity(0.14), in: RoundedRectangle(cornerRadius: 4))
                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(theme.dim.opacity(0.45), lineWidth: 1))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .background(RowTracker(onChange: { inside in
            cardInside = inside || cardInside
            if inside {
                hoverSource = id
            } else if hoverSource == id {
                hoverSource = nil
            }
        }))
    }

    private func dayNotes(day: String, detail: UsageChartModel.DayDetail, services: [UsageLedger.DayServiceUse]) -> [DayCardNotes.Row] {
        let slots = UsageChartModel.slots(now: Date(), tz: .current)
        let sum = slots.reduce(0) { acc, key in
            acc + logs.daily.filter { $0.day == key }.reduce(0) { $0 + $1.tokens }
        }
        let average = slots.isEmpty ? 0 : Double(sum) / Double(slots.count)
        let share = DayCardNotes.sharePercent(dayTokens: detail.totalTokens, fourteenDayAverage: average)
            .map { "\($0)% of the 14-day average" }
        let ledger = logs.ledgerScannedAt.map { "ledger \(T.clock($0))" }
        let serviceNotes = services.map { service -> DayCardNotes.Service in
            let name = ProviderInfo.lookup(service.source).name
            let models = service.models.map { model in
                (name: model.model,
                 detail: T.t("chart.tokens",
                             Fmt.compact(Double(model.usage.input)),
                             Fmt.compact(Double(model.usage.output)),
                             Fmt.compact(Double(model.usage.cacheRead + model.usage.cacheWrite))),
                 cost: model.cost.map { Fmt.amount($0, "usd") })
            }
            return DayCardNotes.Service(
                id: service.source,
                label: "\(name)  \(Fmt.compact(Double(service.tokens))) · \(Fmt.amount(service.cost, "usd"))",
                name: name,
                summary: "\(Fmt.compact(Double(service.tokens))) · \(Fmt.amount(service.cost, "usd"))",
                models: models)
        }
        let totals = services.map { service in
            let usage = service.models.reduce(TokenUsage()) { $0 + $1.usage }
            return DayCardNotes.TotalLine(
                name: ProviderInfo.lookup(service.source).name,
                tokens: Fmt.compact(Double(service.tokens)),
                parts: DayCardNotes.tokenParts(input: usage.input, output: usage.output,
                                               cache: usage.cacheRead + usage.cacheWrite, text: { Fmt.compact(Double($0)) }))
        }
        return DayCardNotes.make(
            titleLabel: "\(detail.weekday) \(detail.dateText)",
            weekday: detail.weekday,
            date: detail.dateText,
            macs: logs.contributorNames(on: day),
            ledger: ledger,
            services: serviceNotes,
            totalLabel: "Total \(Fmt.compact(Double(detail.totalTokens))) · \(Fmt.amount(detail.totalCost, "usd"))",
            totals: totals,
            share: share)
    }

    private func serviceBlock(_ service: UsageLedger.DayServiceUse, tip: String) -> some View {
        let info = ProviderInfo.lookup(service.source)
        return dayRow(id: service.source, tip: tip) {
            Text(theme.name("\(info.name)  \(Fmt.compact(Double(service.tokens))) · \(Fmt.amount(service.cost, "usd"))"))
                .font(theme.font(13, .semibold)).foregroundStyle(theme.tint(info)).lineLimit(1)
        }
    }

    private var weekdayRow: some View {
        HStack(spacing: 0) {
            ForEach(slots, id: \.self) { key in
                Text(UsageChartModel.weekdayLetter(key, tz: .current))
                    .font(theme.font(8))
                    .foregroundStyle(key == slots.last ? theme.fg : theme.dim)
                    .frame(maxWidth: .infinity)
                    .lineLimit(1)
            }
        }
        .padding(.trailing, 28)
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

/// Per-row tracking. `.activeAlways` fires while the panel is not key. `.help` does not.
private struct RowTracker: NSViewRepresentable {
    var onChange: (Bool) -> Void

    func makeNSView(context: Context) -> TrackerView {
        let view = TrackerView()
        view.onChange = onChange
        return view
    }

    func updateNSView(_ view: TrackerView, context: Context) {
        view.onChange = onChange
    }

    final class TrackerView: NSView {
        var onChange: ((Bool) -> Void)?

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            trackingAreas.forEach(removeTrackingArea)
            addTrackingArea(NSTrackingArea(rect: bounds,
                                           options: [.activeAlways, .mouseEnteredAndExited, .inVisibleRect],
                                           owner: self, userInfo: nil))
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            window?.acceptsMouseMovedEvents = true
        }

        override func mouseEntered(with event: NSEvent) { onChange?(true) }
        override func mouseExited(with event: NSEvent) { onChange?(false) }

        override func layout() {
            super.layout()
            updateTrackingAreas()
        }
    }
}

/// Tracking that works while the HUD is not the key window. SwiftUI hover does not.
private struct ChartPointer: NSViewRepresentable {
    var onMove: (CGPoint?) -> Void
    var onClick: (CGPoint) -> Void

    func makeNSView(context: Context) -> PointerView {
        let view = PointerView()
        view.onMove = onMove
        view.onClick = onClick
        return view
    }

    func updateNSView(_ view: PointerView, context: Context) {
        view.onMove = onMove
        view.onClick = onClick
    }

    final class PointerView: NSView {
        var onMove: ((CGPoint?) -> Void)?
        var onClick: ((CGPoint) -> Void)?

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            trackingAreas.forEach(removeTrackingArea)
            addTrackingArea(NSTrackingArea(rect: bounds,
                                           options: [.activeAlways, .mouseMoved, .mouseEnteredAndExited, .inVisibleRect],
                                           owner: self, userInfo: nil))
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            window?.acceptsMouseMovedEvents = true
        }

        override func mouseMoved(with event: NSEvent) { onMove?(point(event)) }
        override func mouseDragged(with event: NSEvent) { onMove?(point(event)) }
        override func mouseEntered(with event: NSEvent) { onMove?(point(event)) }
        override func mouseExited(with event: NSEvent) { onMove?(nil) }
        override func mouseDown(with event: NSEvent) { onMove?(point(event)) }
        override func mouseUp(with event: NSEvent) { onClick?(point(event)) }

        private func point(_ event: NSEvent) -> CGPoint {
            let p = convert(event.locationInWindow, from: nil)
            return CGPoint(x: p.x, y: bounds.height - p.y)
        }
    }
}

import SwiftUI
import Charts
import PhosphorCore

/// Last 14 local days of tokens (or API-equivalent cost), stacked by tool.
/// Days are category strings, not dates, so Swift Charts cannot shift a KST midnight into the previous UTC day.
struct UsageChartView: View {
    @ObservedObject var logs: UsageLogs
    @ObservedObject var prefs = Prefs.shared
    let theme: Theme
    var extraLegend: [String] = []
    @State private var hoverDay: String?
    @State private var pinnedDay: String?
    @State private var hoverSource: String?
    @State private var hoverFrames: [String: CGRect] = [:]
    @State private var chartInside = false
    @State private var cardInside = false
    @StateObject private var explain = HoverState()

    private let chartHeight: CGFloat = 96
    private var picture: UsageLogs.ChartPicture { logs.chart(cost: showCost) }
    private var slots: [String] { picture.slots }
    private var bars: [ChartBar] { picture.bars }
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
        .onHover { explain.hover($0) }
        .popover(isPresented: explain.presented, arrowEdge: .leading) {
            ExplainCard(lines: DetailFacts.chart(cost: showCost, scanned: logs.ledgerScannedAt, now: Date()), theme: theme) {
                explain.cardHover($0)
            }
            .environment(\.colorScheme, .dark)
            .presentationBackground(Color(white: 0.11))
        }
    }

    private var header: some View {
        HStack(spacing: 6) {
            Text(theme.name(showCost ? T.t("hud.chartCost") : T.t("hud.chartTokens")))
                .font(theme.font(10, .semibold)).foregroundStyle(theme.dim)
            Spacer(minLength: 4)
            scopeButton(title: T.surface(showCost ? "tokens" : "cost"),
                        help: T.t("hud.chartToggle")) {
                prefs.chartCost.toggle()
            }
            scopeButton(title: T.t(logs.allMacs ? "chart.allMacs" : "chart.thisMac"),
                        help: T.t(logs.allMacs ? "chart.allMacsHelp" : "chart.thisMacHelp")) {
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
            Text(theme.name(T.t("hud.readingLogs")))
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
                dayRow(id: title.id) {
                    Text(theme.name(title.label))
                        .font(theme.font(14, .semibold)).foregroundStyle(theme.fg)
                }
            }
            if services.isEmpty {
                Text(theme.name(T.t("hud.noUsage"))).font(theme.font(12)).foregroundStyle(theme.dim)
            }
            ForEach(services, id: \.source) { service in
                serviceBlock(service)
            }
            if let total = byID["total"] {
                dayRow(id: total.id) {
                    Text(theme.name(total.label))
                        .font(theme.font(13, .semibold)).foregroundStyle(theme.fg)
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.track.opacity(0.95), in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(theme.dim.opacity(0.35), lineWidth: 1))
        .coordinateSpace(name: "dayCard")
        .onPreferenceChange(HoverFrameKey.self) { hoverFrames = $0 }
        .overlay {
            CardHover(frames: hoverFrames, tips: Dictionary(uniqueKeysWithValues: notes.map { ($0.id, $0.tip) }),
                      onInside: { inside in
                cardInside = inside
                if !inside {
                    hoverSource = nil
                    scheduleClear()
                }
            }, onRow: { hoverSource = $0 },
                      onClick: { if pinnedDay == day { pinnedDay = nil } })
        }
    }

    /// The row's frame is reported for the card-level tracking view. The note itself is a child window.
    private func dayRow<V: View>(id: String, @ViewBuilder content: () -> V) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .background {
            GeometryReader { geo in
                Color.clear.preference(key: HoverFrameKey.self,
                                       value: [id: geo.frame(in: .named("dayCard"))])
            }
        }
    }

    private func dayNotes(day: String, detail: UsageChartModel.DayDetail, services: [UsageLedger.DayServiceUse]) -> [DayCardNotes.Row] {
        let slots = self.slots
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

    private func serviceBlock(_ service: UsageLedger.DayServiceUse) -> some View {
        let info = ProviderInfo.lookup(service.source)
        return dayRow(id: service.source) {
            Text(theme.name("\(info.name)  \(Fmt.compact(Double(service.tokens))) · \(Fmt.amount(service.cost, "usd"))"))
                .font(theme.font(13, .semibold)).foregroundStyle(theme.tint(info)).lineLimit(1)
        }
    }

    private var weekdayRow: some View {
        HStack(spacing: 0) {
            ForEach(slots, id: \.self) { key in
                Text(UsageChartModel.weekdayLetter(key, tz: .current, korean: T.language.resolve() == .korean))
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

    private func legendChip(_ id: String) -> some View {
        let name = ProviderInfo.lookup(id).name
        return HStack(spacing: 2) {
            Circle().fill(theme.tint(ProviderInfo.lookup(id))).frame(width: 4, height: 4)
            Text(theme.name(name))
                .font(theme.font(7))
                .foregroundStyle(theme.dim)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: 72, alignment: .leading)
        }
        .fixedSize(horizontal: true, vertical: true)
        .help(name)
    }

    private var legendIDs: [String] {
        var seen = Set<String>()
        return (sourcesShown + extraLegend).filter { seen.insert($0).inserted }
    }

    private var legendPack: (shown: [String], overflow: [String]) {
        let widths = legendIDs.map { id -> CGFloat in
            let count = min(ProviderInfo.lookup(id).name.count, 12)
            return CGFloat(count) * 4.2 + 8
        }
        let fit = LegendRows.pack(widths: widths, maxWidth: 330, maxLines: 2, spacing: 4, overflowWidth: 28)
        return (Array(legendIDs.prefix(fit.shown)), Array(legendIDs.dropFirst(fit.shown)))
    }

    private var legend: some View {
        let pack = legendPack
        return VStack(alignment: .leading, spacing: 2) {
            ChipWrap(spacing: 4, lineSpacing: 2) {
                ForEach(pack.shown, id: \.self) { id in
                    legendChip(id)
                }
                if !pack.overflow.isEmpty {
                    Text("+\(pack.overflow.count)")
                        .font(theme.font(7, .semibold))
                        .foregroundStyle(theme.dim)
                        .lineLimit(1)
                        .help(pack.overflow.map { ProviderInfo.lookup($0).name }.joined(separator: ", "))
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
                    summary(T.t("hud.today"), logs.total(days: 1))
                    summary(T.t("hud.seven"), logs.total(days: 7))
                    summary(T.t("hud.thirty"), logs.total(days: 30))
                }
            }
        }
        .help(helpText)
    }

    private var helpText: String {
        let whereFrom = logs.allMacs ? T.t("hud.chartWhereAll") : T.t("hud.chartWhereOne")
        return whereFrom + T.t("hud.chartTip")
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

private struct HoverFrameKey: PreferenceKey {
    static var defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

/// Legend chips wrap as whole items. A name stays on one line and truncates instead of breaking.
struct ChipWrap: SwiftUI.Layout {
    var spacing: CGFloat = 8
    var lineSpacing: CGFloat = 3

    func sizeThatFits(proposal: ProposedViewSize, subviews: SwiftUI.Layout.Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .greatestFiniteMagnitude
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var used: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > maxWidth {
                used = max(used, x - spacing)
                x = 0
                y += rowHeight + lineSpacing
                rowHeight = 0
            }
            rowHeight = max(rowHeight, size.height)
            x += size.width + spacing
        }
        used = max(used, max(0, x - spacing))
        return CGSize(width: min(used, maxWidth), height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: SwiftUI.Layout.Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + lineSpacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(width: size.width, height: size.height))
            rowHeight = max(rowHeight, size.height)
            x += size.width + spacing
        }
    }
}

/// One tracking view over the day card. mouseMoved hits a row and a child window shows the note.
/// Internal so the macOS UI harness can re-register regions and deliver a mouse move.
final class DayCardHoverSurface: NSView {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func rightMouseDown(with event: NSEvent) {
        if HUDPanel.onRightClick?(event) == true { return }
        super.rightMouseDown(with: event)
    }
    var frames: [String: CGRect] = [:]
    var tips: [String: String] = [:]
    var onInside: ((Bool) -> Void)?
    var onRow: ((String?) -> Void)?
    var onClick: (() -> Void)?
    var logDirectory: URL = Paths.support
    private var shown: String?
    private var loggedRegions = ""
    private var loggedTracking = ""
    private var installing = false
    private var tipPanel: NSPanel?
    private var tipLabel: NSTextField?

    /// Stay in the hit chain so a SwiftUI re-render cannot leave the tracking area with no owner.
    /// A click is forwarded through `onClick` so the card can still unpin.
    override func hitTest(_ point: NSPoint) -> NSView? {
        bounds.contains(point) ? self : nil
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        installTracking()
    }

    /// Called after every SwiftUI update, including a ledger re-render that does not change the bounds.
    func installTracking() {
        if installing { return }
        installing = true
        defer { installing = false }
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(
            rect: bounds,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil))
        window?.acceptsMouseMovedEvents = true
        let mark = String(format: "tracking %.0fx%.0f", bounds.width, bounds.height)
        guard mark != loggedTracking else { return }
        loggedTracking = mark
        _ = HoverLog.write("\(mark) \(regionText())", directory: logDirectory)
    }

    @objc private func hideFromMenu() {
        hide(reason: "menu")
    }

    override func layout() {
        super.layout()
        installTracking()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        NotificationCenter.default.removeObserver(self, name: HUDTips.hideAnchors, object: nil)
        window?.acceptsMouseMovedEvents = true
        installTracking()
        if window != nil {
            NotificationCenter.default.addObserver(self, selector: #selector(hideFromMenu),
                                                   name: HUDTips.hideAnchors, object: nil)
        } else {
            hide(reason: "window")
        }
    }

    func logRegionsIfNeeded() {
        let parts = regionText()
        guard parts != loggedRegions else { return }
        loggedRegions = parts
        _ = HoverLog.write("regions \(parts)", directory: logDirectory)
    }

    private func regionText() -> String {
        tips.keys.sorted().map { "\($0):\(tips[$0]?.count ?? 0)" }.joined(separator: " ")
    }

    override func mouseUp(with event: NSEvent) {
        onClick?()
        super.mouseUp(with: event)
    }

        override func mouseEntered(with event: NSEvent) {
            onInside?(true)
            move(event)
        }

        override func mouseMoved(with event: NSEvent) {
            onInside?(true)
            move(event)
        }

        override func mouseExited(with event: NSEvent) {
            onInside?(false)
            onRow?(nil)
            hide(reason: "exit")
        }

        private func move(_ event: NSEvent) {
            let local = convert(event.locationInWindow, from: nil)
            let point = CGPoint(x: local.x, y: bounds.height - local.y)
            let hit = frames.first { $0.value.contains(point) }?.key
            let text = hit.flatMap { tips[$0] } ?? ""
            _ = HoverLog.write("hit id=\(hit ?? "none") len=\(text.count)", directory: logDirectory)
            guard hit != shown else { return }
            if let hit, !text.isEmpty {
                shown = hit
                onRow?(hit)
                show(text, near: event)
                _ = HoverLog.write("show id=\(hit) len=\(text.count)", directory: logDirectory)
            } else {
                onRow?(nil)
                hide(reason: "miss")
            }
        }

        private func show(_ text: String, near event: NSEvent) {
            guard let window, !HUDPanel.menuIsOpen else { return }
            let panel = tipPanel ?? makeTip()
            let field = tipLabel!
            field.stringValue = text
            let width: CGFloat = 280
            let measured = field.cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: width - 16, height: 400))
                ?? NSSize(width: width - 16, height: 16)
            let height = min(220, max(28, ceil(measured.height) + 12))
            field.frame = NSRect(x: 8, y: 6, width: width - 16, height: height - 12)
            let screenPoint = window.convertPoint(toScreen: event.locationInWindow)
            var origin = NSPoint(x: screenPoint.x + 12, y: screenPoint.y + 12)
            if let vis = window.screen?.visibleFrame {
                if origin.x + width > vis.maxX { origin.x = vis.maxX - width - 4 }
                if origin.x < vis.minX { origin.x = vis.minX + 4 }
                if origin.y + height > vis.maxY { origin.y = screenPoint.y - height - 8 }
            }
            panel.setFrame(NSRect(x: origin.x, y: origin.y, width: width, height: height), display: true)
            panel.orderFrontRegardless()
        }

        private func hide(reason: String) {
            guard shown != nil || tipPanel?.isVisible == true else { return }
            let id = shown ?? "none"
            shown = nil
            tipPanel?.orderOut(nil)
            _ = HoverLog.write("hide id=\(id) reason=\(reason)", directory: logDirectory)
        }

        private func makeTip() -> NSPanel {
            let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 280, height: 36),
                                styleMask: [.borderless, .nonactivatingPanel],
                                backing: .buffered, defer: false)
            panel.isFloatingPanel = true
            panel.level = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue + 2)
            panel.backgroundColor = NSColor(white: 0.12, alpha: 0.96)
            panel.isOpaque = false
            panel.hasShadow = true
            panel.ignoresMouseEvents = true
            panel.hidesOnDeactivate = false
            let field = NSTextField(wrappingLabelWithString: "")
            field.textColor = .white
            field.font = .systemFont(ofSize: 11)
            field.drawsBackground = false
            field.isBezeled = false
            field.isEditable = false
            field.isSelectable = false
            panel.contentView?.addSubview(field)
            tipPanel = panel
            tipLabel = field
            return panel
        }
}

/// SwiftUI wrapper. `updateNSView` re-registers tracking after every re-render.
private struct CardHover: NSViewRepresentable {
    var frames: [String: CGRect]
    var tips: [String: String]
    var onInside: (Bool) -> Void
    var onRow: (String?) -> Void
    var onClick: () -> Void

    func makeNSView(context: Context) -> DayCardHoverSurface {
        let view = DayCardHoverSurface()
        view.onInside = onInside
        view.onRow = onRow
        view.onClick = onClick
        view.frames = frames
        view.tips = tips
        return view
    }

    func updateNSView(_ view: DayCardHoverSurface, context: Context) {
        view.onInside = onInside
        view.onRow = onRow
        view.onClick = onClick
        view.frames = frames
        view.tips = tips
        view.logRegionsIfNeeded()
        view.installTracking()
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
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func rightMouseDown(with event: NSEvent) {
            if HUDPanel.onRightClick?(event) == true { return }
            super.rightMouseDown(with: event)
        }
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

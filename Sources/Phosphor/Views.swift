import SwiftUI
import AppKit
import PhosphorCore

// MARK: - Root

struct RootView: View {
    @ObservedObject var store: UsageStore
    @ObservedObject var prefs = Prefs.shared
    @ObservedObject var registry = ThemeRegistry.shared
    @ObservedObject private var dock = DockModel.shared
    @ObservedObject private var presence = HUDPresence.shared
    @State private var now = Date()
    var onResize: (CGSize) -> Void
    private static let clock = Timer.publish(every: 30, on: .main, in: .common).autoconnect()

    var body: some View {
        let theme = registry.theme(prefs.theme)
        Group {
            if presence.shown {
                live(theme, now: now)
            } else {
                Color.clear
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .coordinateSpace(name: "phosphor-hud")
        .onReceive(Self.clock) { date in
            guard presence.shown else { return }
            now = date
        }
    }

    /// Countdown text moves on the slow clock. The chart and the log lines stay cached until the data changes.
    @ViewBuilder
    private func live(_ theme: Theme, now: Date) -> some View {
        if dock.tucked {
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .fill(theme.fg.opacity(0.72))
                .padding(3)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if !prefs.collapse.expanded {
            collapsedStrip(theme, now: now)
                .fixedSize()
                .onGeometryChange(for: CGSize.self) { $0.size } action: { onResize($0) }
        } else if presence.scrollOverflow || (prefs.hudUserSized && prefs.hudWidth >= 240 && prefs.hudHeight >= 140) {
            ScrollView(.vertical, showsIndicators: false) {
                panel(theme, now: now)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        } else {
            panel(theme, now: now)
                .fixedSize()
                .onGeometryChange(for: CGSize.self) { $0.size } action: { onResize($0) }
        }
    }

    /// One line: the title, the highest usage, and the soonest reset. The window keeps this height while folded.
    private func collapsedStrip(_ theme: Theme, now: Date) -> some View {
        HStack(spacing: 8) {
            Text(theme.name(stripLine(theme, now: now)))
                .font(theme.font(11, .semibold))
                .foregroundStyle(theme.fg)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .modifier(CollapseStripGestures())
            CollapsePinButton(theme: theme)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(width: panelWidth(theme, count: store.visible.count), alignment: .leading)
        .background { BackdropView(theme: theme) }
        .clipShape(RoundedRectangle(cornerRadius: theme.corner, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: theme.corner, style: .continuous)
                .strokeBorder(theme.border ?? .clear, lineWidth: theme.borderWidth)
        )
        .environment(\.colorScheme, .dark)
    }

    private func stripLine(_ theme: Theme, now: Date) -> String {
        let header = T.surface(theme.headerText(online: store.visible.count))
        let title = header.count <= 18 ? header : "Φ"
        let gauges = store.visible.flatMap(\.gauges)
        guard let peak = gauges.max(by: { $0.usedPercent < $1.usedPercent }) else { return title }
        let pct = "\(Int(peak.usedPercent.rounded()))%"
        let soonest = gauges.compactMap(\.resetsAt).filter { $0 > now }.min()
        let countdown = T.countdown(to: soonest, now: now)
        if countdown.isEmpty { return "\(title)  \(pct)" }
        return "\(title)  \(pct)  ·  \(countdown)"
    }

    private var serviceTipIDs: Set<String> { Set(ServiceConnect.apiKeyIDs).union(SubscriptionRows.ids) }

    /// "Logs 7D: 182M tokens · ≈$412 API-equivalent" for tools whose session logs Phosphor reads.
    /// Devin's numbers are on its row. The token chart does not mix ACU into those bars.
    private var devinLegend: [String] {
        store.visible.map(\.id).filter { serviceTipIDs.contains($0) }
    }

    private func loggedLine(_ id: String) -> String? {
        let stamp = "\(store.snapshots.count)|\(store.logs.snapshot.scannedAt?.timeIntervalSince1970 ?? 0)|\(store.logs.pricesReady)|\(prefs.language)"
        return store.logs.cachedLine(id: id, stamp: stamp) { freshLoggedLine(id) }
    }

    private func freshLoggedLine(_ id: String) -> String? {
        let tipped = serviceTipIDs
        if tipped.contains(id), let snap = store.snapshots.first(where: { $0.id == id }) {
            let text = snap.windows.map { window in
                "\(ProviderRow.shownLabel(window.label)) \(window.amountText ?? window.detail ?? "")"
            }.joined(separator: "\n")
            if DevinUsage.containsAccountIdentifier(text) { return T.t("devin.acuUnavailable") }
            return text
        }
        let waiting = id == "claude" ? store.claudeWaiting : nil
        guard ["claude", "codex"].contains(id), let w = store.logs.snapshot.week[id], w.tokens > 0 else { return waiting }
        if !store.logs.pricesReady && w.cost == 0 {
            let line = T.t("logs.weekMissing", Fmt.compact(Double(w.tokens)), T.t("logs.priceMissing"))
            return waiting.map { "\($0).\n\(line)" } ?? line
        }
        let cost = w.cost > 0 ? T.t("logs.apiBit", Fmt.amount(w.cost, "usd")) : ""
        let unpriced = store.logs.pricesReady && w.unpricedTokens > 0 ? T.t("logs.unpricedBit", Fmt.compact(Double(w.unpricedTokens))) : ""
        let line = T.t("logs.weekLine", Fmt.compact(Double(w.tokens)), cost, unpriced)
        return waiting.map { "\($0).\n\(line)" } ?? line
    }

    private func width(_ theme: Theme, count: Int) -> CGFloat {
        if theme.layout == .raid { return count > 3 ? 390 : 204 }
        return prefs.compact ? theme.compactWidth : theme.width
    }

    private func panelWidth(_ theme: Theme, count: Int) -> CGFloat {
        if prefs.hudUserSized, prefs.hudWidth >= 240 { return prefs.hudWidth }
        return width(theme, count: count)
    }

    @ViewBuilder
    private func panel(_ theme: Theme, now: Date) -> some View {
        let items = store.visible
        VStack(alignment: .leading, spacing: prefs.compact ? 6 : 10) {
            if prefs.showResetTicker {
                ResetTickerBar(feed: store.resetNews, theme: theme)
            }
            Header(theme: theme, store: store, now: now, count: items.count)
            if !store.logs.pricesReady {
                Button { store.logs.refreshPrices() } label: {
                    Text(theme.name(T.t("logs.priceBanner")))
                        .font(theme.font(10, .semibold))
                        .foregroundStyle(theme.warn)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .lineLimit(1)
                }
                .buttonStyle(.plain)
                .help(T.t("logs.priceBanner"))
            } else if store.logs.priceOrigin == "bundle" {
                Text(theme.name(T.t("logs.bundledPrices", store.logs.bundledPriceDate ?? "")))
                    .font(theme.font(9)).foregroundStyle(theme.dim).lineLimit(1)
            }
            if prefs.showDevStats && theme.layout != .raid { DevStatsView(store: store, dev: store.dev, theme: theme) }
            if !store.loadedOnce {
                Text(theme.name(T.t("hud.loading")))
                    .font(theme.font(10))
                    .foregroundStyle(theme.dim)
            } else if items.isEmpty {
                Text(theme.name(T.t("hud.noServices")))
                    .font(theme.font(10))
                    .foregroundStyle(theme.dim)
                    .fixedSize(horizontal: false, vertical: true)
            } else if theme.layout == .raid && !prefs.simpleView {
                RaidGrid(items: items, theme: theme, compact: prefs.compact, now: now, revivedAt: store.revivedAt)
                if !prefs.compact, let line = store.log.last { CombatLog(line: line, theme: theme) }
                if prefs.showChart { UsageChartView(logs: store.logs, theme: theme, extraLegend: devinLegend) }
            } else {
                let labelWidth = ProviderRow.labelWidth(items.flatMap(\.windows), theme: theme)
                let segments = HUDSegment.build(items)
                let scope = segments.map(\.id)
                ForEach(segments) { seg in
                    switch seg {
                    case .single(let s):
                        ProviderRow(snap: s, theme: theme, compact: prefs.compact, now: now, labelWidth: labelWidth,
                                    connect: connectAction(s, store: store),
                                    note: store.connectNotes[s.id], account: store.accounts[s.id],
                                    health: store.status.health[s.id], logged: loggedLine(s.id),
                                    logSnapshot: store.logs.snapshot)
                            .reorderable(s.id, scope: scope, store: store, theme: theme)
                    case .group(let f, let members):
                        FamilyGroupView(family: f, members: members, theme: theme, compact: prefs.compact, now: now,
                                        labelWidth: labelWidth, store: store)
                            .reorderable(f.key, scope: scope, store: store, theme: theme)
                    }
                }
                if prefs.showChart { UsageChartView(logs: store.logs, theme: theme, extraLegend: devinLegend) }
            }
            UnusedServices(store: store, theme: theme, now: now)
            if ProcessInfo.processInfo.environment["PHOSPHOR_AUDIT_TALL"] == "1" {
                Color.clear.frame(height: 4000)
            }
            PanelIdentity(theme: theme)
        }
        .id(prefs.language)   // redraw burn-rate lines and menus when the language changes
        .modifier(Glow(theme: theme))
        .padding(14)
        .frame(width: panelWidth(theme, count: items.count), alignment: .leading)
        .background {
            ZStack {
                BackdropView(theme: theme)
                if theme.rain, presence.shown { MatrixRain(color: theme.fg).allowsHitTesting(false) }
            }
        }
        .overlay(Effects(theme: theme))
        .clipShape(RoundedRectangle(cornerRadius: theme.corner, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: theme.corner, style: .continuous)
                .strokeBorder(theme.border ?? .clear, lineWidth: theme.borderWidth)
        )
        .environment(\.colorScheme, .dark)
    }
}

// MARK: - Header

struct Header: View {
    let theme: Theme
    @ObservedObject var store: UsageStore
    @ObservedObject private var updates = AppUpdateCenter.shared
    let now: Date
    let count: Int

    /// The installed version stays on the button. A newer release replaces it with that version.
    private var updateLabel: String {
        if case .available(let version) = updates.phase {
            return T.t("menu.update") + " · " + T.t("update.available", version)
        }
        return T.t("menu.update") + " · " + Phosphor.version
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Text(T.surface(theme.headerText(online: count)))
                    .font(theme.font(11, .semibold))
                    .foregroundStyle(theme.dim)
                if theme.cursor { BlinkCursor(color: theme.fg) }
                Spacer(minLength: 8)
                Text(status)
                    .font(theme.font(10))
                    .foregroundStyle(theme.dim)
                HiddenServicesButton(theme: theme, store: store)
                CollapsePinButton(theme: theme)
                Button { Prefs.shared.showChart.toggle() } label: {
                    Image(systemName: Prefs.shared.showChart ? "chart.bar.fill" : "chart.bar")
                        .font(.system(size: 10)).foregroundStyle(theme.dim)
                }
                .buttonStyle(.plain)
                .help(T.t("hud.chartHelp"))
                Button { updates.activate() } label: {
                    Text(theme.name(updateLabel))
                        .font(theme.font(9, .semibold))
                        .foregroundStyle(theme.dim)
                }
                .buttonStyle(.plain)
                .help(updates.menuTitle)
            }
            .contentShape(Rectangle())
            .modifier(CollapseStripGestures())
            if let t = store.monthlyTotal {
                HStack(spacing: 6) {
                    Text(theme.name(T.t("hud.monthly"))).font(theme.font(10)).foregroundStyle(theme.dim)
                    Text(t.text).font(theme.font(12, .bold)).monospacedDigit().foregroundStyle(theme.fg)
                    Spacer(minLength: 4)
                    Text(theme.name(T.t("hud.priceRead", "\(t.read)", "\(t.of)"))).font(theme.font(9)).foregroundStyle(theme.dim)
                }
                .help(T.t("hud.monthlyHelp"))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }

    private var status: String {
        if store.refreshing { return theme.name("sync…") }
        guard let t = store.lastRefresh else { return "" }
        let m = Int(now.timeIntervalSince(t) / 60)
        return theme.name(m < 1 ? T.t("hud.live") : T.t("hud.minutesAgo", "\(m)"))
    }
}

/// Header pin. Filled and labelled while the HUD is held open. Clicking again returns to the saved fold mode.
struct CollapsePinButton: View {
    let theme: Theme
    @ObservedObject private var prefs = Prefs.shared

    var body: some View {
        Button { CollapseInput.send(.togglePin) } label: {
            HStack(spacing: 3) {
                Image(systemName: prefs.collapse.pinned ? "pin.fill" : "pin")
                if prefs.collapse.pinned {
                    Text(T.t("menu.collapsePin"))
                        .font(theme.font(9, .semibold))
                }
            }
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(prefs.collapse.pinned ? theme.warn : theme.dim)
            .padding(.horizontal, prefs.collapse.pinned ? 6 : 2)
            .padding(.vertical, 2)
            .background(prefs.collapse.pinned ? theme.warn.opacity(0.18) : Color.clear, in: Capsule())
        }
        .buttonStyle(.plain)
        .help(prefs.collapse.pinned ? T.t("collapse.unpinHelp") : T.t("collapse.pinHelp"))
        .accessibilityLabel(T.t("menu.collapsePin"))
        .accessibilityValue(prefs.collapse.pinned ? T.t("menu.collapsePin") : T.t("collapse.unpinHelp"))
    }
}

/// Double-click toggles. In auto mode a click holds the open panel until the pointer leaves.
private struct CollapseStripGestures: ViewModifier {
    @ObservedObject private var prefs = Prefs.shared

    func body(content: Content) -> some View {
        switch prefs.collapse.mode {
        case .doubleClick:
            content.onTapGesture(count: 2) { CollapseInput.send(.doubleClick) }
        case .auto:
            content.onTapGesture { CollapseInput.send(.clickStrip) }
        case .pin:
            content
        }
    }
}

/// Quiet product mark at the bottom of the usage panel, so a screenshot names the app.
/// The leading box is reserved for a logo image; Φ is the text stand-in until one exists.
/// Color is each theme's `dim`, the same muted ink as secondary labels, so it stays
/// legible on Clean, Retro, Matrix, Glasses, and Raid without a second palette.
struct UnusedServices: View {
    @ObservedObject var store: UsageStore
    let theme: Theme
    let now: Date
    @ObservedObject private var prefs = Prefs.shared
    @State private var open = false

    var body: some View {
        let rows = store.unused
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Button {
                    open.toggle()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: open ? "chevron.down" : "chevron.right")
                            .font(.system(size: 9, weight: .bold))
                        Text(theme.name(T.t("unused.fold", "\(rows.count)")))
                            .font(theme.font(11, .semibold))
                        Spacer(minLength: 0)
                    }
                    .foregroundStyle(theme.dim)
                }
                .buttonStyle(.plain)
                if open || prefs.showUnavailable {
                    let segments = HUDSegment.build(rows)
                    ForEach(segments) { seg in
                        switch seg {
                        case .single(let snap):
                            ProviderRow(snap: snap, theme: theme, compact: true, now: now,
                                        connect: connectAction(snap, store: store), note: nil, account: store.accounts[snap.id],
                                        health: store.status.health[snap.id], logged: nil, logSnapshot: nil)
                        case .group(let family, let members):
                            FamilyGroupView(family: family, members: members, theme: theme, compact: true,
                                            now: now, labelWidth: 34, store: store)
                        }
                    }
                }
            }
        }
    }
}

struct PanelIdentity: View {
    let theme: Theme

    var body: some View {
        HStack(alignment: .center, spacing: 0) {
            Text(Phosphor.identity)
                .font(theme.font(9, .medium))
                .foregroundStyle(theme.dim)
                .monospacedDigit()
            Spacer(minLength: 0)
        }
        .padding(.top, 2)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Phosphor.identity)
        .help(Phosphor.identity)
    }
}

struct BlinkCursor: View {
    let color: Color
    var body: some View {
        Rectangle().fill(color.opacity(0.9)).frame(width: 6, height: 11)
    }
}

// MARK: - List rows (Clean / Retro / Matrix / Glasses)

@MainActor
func billingTitle(_ id: String, _ name: String) -> String {
    let shown = T.surface(name)
    switch BillingLabel.kind(of: id) {
    case "subscription": return "\(shown) — \(T.t("menu.kindSubscription"))"
    case "api":
        let base = String(id.split(separator: "@").first ?? Substring(id))
        let admin = base == "openai-api" || base == "anthropic-api"
        return admin ? "\(shown) — \(T.t("menu.kindAdmin")), \(T.t("menu.kindAPI"))" : "\(shown) — \(T.t("menu.kindAPI"))"
    default: return shown
    }
}

@MainActor
func connectAction(_ snap: ProviderSnapshot, store: UsageStore) -> (() -> Void)? {
    let base = String(snap.id.split(separator: "@").first ?? Substring(snap.id))
    // Unused rows stay folded at the bottom. A missing API key still has to open Connect.
    if UsageStore.tier(of: snap) == .unused {
        if case .apiKey = ServiceConnect.kind(for: base) {
            let needsKey = snap.windows.contains { $0.notice == "l10n:sub.keyNeeded" } || snap.needsSignIn
            return needsKey ? { store.connect(base) } : nil
        }
        return nil
    }
    switch ServiceConnect.kind(for: base) {
    case .apiKey:
        let needsKey = snap.windows.contains { $0.notice == "l10n:sub.keyNeeded" } || snap.needsSignIn
        return needsKey ? { store.connect(base) } : nil
    case .subscription:
        return {
            if base == "replit", let raw = ProviderCatalog.spec(base)?.billingURL, let url = URL(string: raw) {
                NSWorkspace.shared.open(url)
            }
            store.connect(base)
        }
    case .cli:
        let signingIn = snap.needsSignIn || store.connectNotes[base] != nil
        return signingIn ? { store.connect(base) } : nil
    case nil:
        return nil
    }
}

struct ProviderRow: View {
    let snap: ProviderSnapshot
    let theme: Theme
    let compact: Bool
    let now: Date
    var labelWidth: CGFloat = 34
    var connect: (() -> Void)? = nil
    var note: String? = nil
    var account: AccountInfo? = nil
    /// The provider's public status page reports a problem.
    var health: ProviderHealth? = nil
    /// Token totals from local session logs, for the hover card.
    var logged: String? = nil
    /// Today's local-log totals, keyed by source. Nil until a scan has finished.
    var logSnapshot: UsageLogs.Snapshot? = nil
    @StateObject private var hover = HoverState()
    @ObservedObject private var prefs = Prefs.shared

    var body: some View {
        Group {
            if prefs.simpleView { simpleLine } else if compact { compactRow } else { fullRow }
        }
        .contentShape(Rectangle())
        .onTapGesture { if connect != nil { connect?() } }
        .onHover { inside in
            hover.hover(inside)
            let text = logged ?? snap.info.name
            if inside {
                _ = HoverLog.write("hit id=\(snap.id) len=\(text.count) surface=panel", directory: Paths.support)
                _ = HoverLog.write("show id=\(snap.id) len=\(text.count) surface=panel", directory: Paths.support)
            } else {
                _ = HoverLog.write("hide id=\(snap.id) reason=exit surface=panel", directory: Paths.support)
            }
        }
        .popover(isPresented: hover.presented, arrowEdge: .leading) {
            ExplainCard(lines: DetailFacts.row(snap, account: account, logged: logged, shownToday: todayFact, now: now), theme: theme) {
                hover.cardHover($0)
            }
            .environment(\.colorScheme, .dark)
            .presentationBackground(Color(white: 0.11))
            .onTapGesture { hover.togglePin() }
        }
        .overlay(alignment: .topTrailing) {
            if hover.inside {
                Button { Prefs.shared.hideProvider(snap.id) } label: {
                    Image(systemName: "minus.circle.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(theme.dim.opacity(0.9))
                        .padding(2)
                }
                .buttonStyle(.plain)
                .help(T.t("hide.help"))
            }
        }
    }

    /// A coloured dot when the provider's status page reports trouble (hover for what).
    @ViewBuilder private var statusDot: some View {
        if let health {
            Circle()
                .fill(health.level >= .partialOutage ? theme.danger : theme.warn)
                .frame(width: 6, height: 6)
                .help("\(T.t("health.\(health.level)")): \(health.summary) — \(health.pageURL)")
        }
    }

    /// Reset / refill credits worth seeing at a glance (Grok Bot's extra credit already has its own bar).
    private var creditLines: [CreditInfo] {
        guard let account else { return [] }
        return account.credits.filter { !(snap.id == "grokbot" && $0.title == "Extra usage credit") }
    }

    private var title: String {
        (theme.prompt.map { $0 + " " } ?? "") + theme.name(billingTitle(snap.id, snap.info.name))
    }

    /// Logo, name, the main remaining percent or balance, a thin bar, and the reset countdown.
    private var simpleLine: some View {
        let reading = SimpleReading.of(windows: snap.windows)
        return HStack(spacing: 6) {
            Badge(info: snap.info, theme: theme, size: 16)
            Text(theme.name(snap.info.name))
                .font(theme.font(12, .semibold))
                .foregroundStyle(theme.tint(snap.info))
                .lineLimit(1)
            statusDot
            Spacer(minLength: 6)
            Text(theme.name(reading.text))
                .font(theme.font(11, .bold))
                .monospacedDigit()
                .foregroundStyle(theme.tint(snap.info))
                .lineLimit(1)
                .frame(minWidth: 36, alignment: .trailing)
            SimpleBar(remaining: reading.bar, tint: theme.tint(snap.info), track: theme.track)
                .frame(width: 64, height: 3)
            Text(T.countdown(to: reading.resetsAt, now: now))
                .font(theme.font(10))
                .monospacedDigit()
                .foregroundStyle(theme.tint(snap.info).opacity(0.85))
                .lineLimit(1)
                .minimumScaleFactor(0.65)
                .frame(width: 72, alignment: .trailing)
        }
        .frame(minHeight: 18)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(snap.info.name) \(reading.text)")
    }

    private var compactRow: some View {
        HStack(spacing: 6) {
            Badge(info: snap.info, theme: theme, size: 14)
            Text(theme.name(billingTitle(snap.id, snap.info.name)))
                .font(theme.font(11, .semibold))
                .foregroundStyle(theme.tint(snap.info))
                .lineLimit(1)
            statusDot
            Spacer(minLength: 4)
            if case .idle = snap.state {
                Text(theme.name(T.t("status.signedIn"))).font(theme.font(10)).foregroundStyle(theme.dim)
            } else if snap.windows.isEmpty {
                Text(theme.name(T.t("hud.off"))).font(theme.font(10)).foregroundStyle(theme.dim)
            }
            ForEach(snap.windows.prefix(2)) { w in
                if w.forecast?.warnsBeforeReset == true {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 8, weight: .semibold))
                        .foregroundStyle(theme.warn)
                }
                Text(w.gauged ? "\(Int(w.usedPercent.rounded()))%" : (w.amountText ?? ""))
                    .font(theme.font(11, .bold))
                    .monospacedDigit()
                    .foregroundStyle(theme.tint(snap.info))
            }
        }
    }

    private var fullRow: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 7) {
                Badge(info: snap.info, theme: theme, size: 18)
                Text(title)
                    .font(theme.font(13, .semibold))
                    .foregroundStyle(theme.tint(snap.info))
                    .lineLimit(1)
                statusDot
                if let plan = snap.plan {
                    let shown = plan == "Local · free" ? T.t("row.localFree") : T.surface(plan)
                    let stale = snap.planOverride != nil && account?.staleText != nil
                    Text(theme.name(stale ? "⚠︎ " + shown : shown)).font(theme.font(10))
                        .foregroundStyle(stale ? theme.warn : theme.dim)
                        .opacity(stale ? 0.55 : 1)
                        .help(stale ? (account?.staleText ?? "") : "")
                }
                Spacer(minLength: 0)
            }
            Text(theme.name(todayFact + " · " + balanceFact))
                .font(theme.font(9)).foregroundStyle(theme.dim).lineLimit(1)
            if let stale = account?.staleText {
                Text(theme.name(T.t("hud.billingScreen", stale.lowercased())))
                    .font(theme.font(9)).foregroundStyle(theme.warn).opacity(0.75).lineLimit(1)
            }
            switch snap.state {
            case .loading:
                Text("…").font(theme.font(10)).foregroundStyle(theme.dim)
            case .ok(let windows, _):
                ForEach(windows) { w in
                    WindowLine(w: w, theme: theme, tint: theme.tint(snap.info),
                               warning: warning(for: w), now: now, labelWidth: labelWidth)
                        .opacity(snap.staleNote != nil && w.gauged ? 0.6 : 1)
                }
                if let cached = snap.staleNote {
                    Text(theme.name("◷ " + T.stale(cached, now: now))).font(theme.font(9)).foregroundStyle(theme.dim).lineLimit(1)
                        .help(T.t("stale.help"))
                }
                ForEach(creditLines, id: \.self) { c in
                    Text(theme.name("↻ \(T.credit(c.title)) · \(c.amount)" + (c.expires.map { " · " + T.t("hud.until", Fmt.shortDate($0)) } ?? "")))
                        .font(theme.font(9)).foregroundStyle(theme.tint(snap.info)).lineLimit(1)
                }
            case .idle(let m, _):
                // Signed in and fine: nothing to fix, so no Connect button.
                Text(theme.name(ClaudeSource.isWaiting(m) ? T.t("stale.logs") : T.surface(m))).font(theme.font(9)).foregroundStyle(theme.dim).lineLimit(1)
            case .error(let m), .unavailable(let m):
                HStack(spacing: 8) {
                    if let note {
                        Text(note).font(theme.font(9)).foregroundStyle(theme.tint(snap.info))
                            .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    } else {
                        Text(theme.name(T.surface(m))).font(theme.font(9)).foregroundStyle(theme.dim).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    // Only for sign-in problems: not for rate limits or server errors.
                    if let connect, note != nil || snap.needsSignIn {
                        Button(action: connect) {
                            Text(theme.name(note != nil && Connect.pending.contains(snap.id) ? T.t("hud.show") : T.t("hud.connect"))).font(theme.font(10, .semibold))
                                .padding(.horizontal, 8).padding(.vertical, 2)
                                .background(Capsule().fill(theme.tint(snap.info).opacity(0.22)))
                                .foregroundStyle(theme.tint(snap.info))
                        }
                        .buttonStyle(.plain)
                        .help(T.t("hud.connectHelp", snap.info.name))
                    }
                }
            }
        }
    }

    /// Wide enough for the longest label on screen ("7D FABLE"), so every bar starts at the same x.
    static func shownLabel(_ raw: String) -> String {
        switch raw {
        case "INSTALLED": return T.t("row.installed")
        case "LOADED": return T.t("row.loaded")
        default: return T.surface(raw)
        }
    }

    static func labelWidth(_ windows: [UsageWindow], theme: Theme) -> CGFloat {
        let longest = windows.map { theme.name(shownLabel($0.label)).count }.max() ?? 0
        return max(34, CGFloat(longest) * 7.2 + 4)
    }

    private static func logKey(_ id: String) -> String? {
        if id == "claude" || id.hasPrefix("claude@") { return "claude" }
        if id == "codex" || id.hasPrefix("codex@") { return "codex" }
        if id == "gemini" || id.hasPrefix("gemini@") { return "gemini" }
        if id == "cline" || id == "roo" { return id }
        return nil
    }

    private var todayFact: String {
        guard let key = Self.logKey(snap.id), let logs = logSnapshot, logs.scannedAt != nil else {
            return T.t("fact.todayUnknown")
        }
        let summary = logs.today[key] ?? .init()
        var text = Fmt.compact(Double(summary.tokens))
        if summary.cost > 0 { text += " · " + Fmt.amount(summary.cost, "usd") }
        return T.t("fact.today", text)
    }

    private var balanceFact: String {
        if !creditLines.isEmpty {
            let text = creditLines.map { T.credit($0.title) + " · " + $0.amount }.joined(separator: ", ")
            return T.t("fact.balance", text)
        }
        if case .ok(let windows, _) = snap.state {
            for w in windows {
                if case .balance = w.measure, let amount = w.amountText {
                    return T.t("fact.balance", amount)
                }
            }
        }
        return T.t("fact.balanceUnknown")
    }

    /// Yellow or red pace is a warning mark, not a new color for the bar.
    private func warning(for w: UsageWindow) -> IconColor.Band? {
        guard w.gauged else { return nil }
        let mode = IconColor.Mode(rawValue: prefs.iconColorMode) ?? .pace
        let band = IconColor.band(mode: mode, usedPercent: w.usedPercent,
                                  elapsedFraction: w.pacePercent.map { $0 / 100 }, forecast: w.forecast)
        switch band {
        case .yellow, .red: return band
        case .green, .neutral: return nil
        }
    }
}

struct WindowLine: View {
    let w: UsageWindow
    let theme: Theme
    let tint: Color
    var warning: IconColor.Band? = nil
    let now: Date
    var labelWidth: CGFloat = 34
    @ObservedObject private var prefs = Prefs.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                Text(theme.name(ProviderRow.shownLabel(w.label)))
                    .font(theme.font(10, .medium))
                    .foregroundStyle(tint)
                    .lineLimit(1)
                    .frame(width: labelWidth, alignment: .leading)
                if w.gauged {
                    UsageBar(percent: w.usedPercent, pace: w.pacePercent, style: theme.bar, theme: theme, tint: tint)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if let warning {
                        Image(systemName: warning == .red ? "exclamationmark.triangle.fill" : "exclamationmark.circle")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(warning == .red ? theme.danger : theme.warn)
                            .help(warning == .red ? T.t("row.limitHot") : T.t("row.limitWarm"))
                    }
                    Text("\(Int(w.usedPercent.rounded()))%")
                        .font(theme.font(12, .bold))
                        .monospacedDigit()
                        .foregroundStyle(tint)
                        .frame(width: 40, alignment: .trailing)
                } else {
                    // No limit to draw against: the number is the reading ("820K tokens", "$4.20 left").
                    Text(theme.name(w.amountText ?? ""))
                        .font(theme.font(12, .bold))
                        .monospacedDigit()
                        .foregroundStyle(tint)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                if w.isWeekly {
                    UsageSparkline(values: w.sparkline.isEmpty ? [w.gauged ? w.usedPercent : 0] : w.sparkline,
                                   tint: tint)
                }
                Text(T.countdown(to: w.resetsAt, now: now))
                    .font(theme.font(10))
                    .monospacedDigit()
                    .foregroundStyle(tint.opacity(0.85))
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
                    .frame(width: 72, alignment: .trailing)
            }
            if w.gauged, let amount = w.amountText {   // balance with a known total
                Text(theme.name(amount)).font(theme.font(10)).monospacedDigit().foregroundStyle(theme.dim)
                    .lineLimit(1).padding(.leading, labelWidth + 8)
            }
            if !w.tags.isEmpty {
                TagRow(tags: w.tags, theme: theme, tint: tint)
                    .padding(.leading, labelWidth + 8)
            } else if let detail = w.detail, !detail.isEmpty {
                Text(theme.name(T.detail(detail))).font(theme.font(9)).foregroundStyle(theme.dim)
                    .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, labelWidth + 8)
            }
            if let f = w.forecast {
                ForecastLine(f: f, theme: theme, tint: tint, now: now).padding(.leading, labelWidth + 8)
            }
        }
    }
}

/// Status under every quota bar: rate and run-out time, or a standing label when a slope
/// can't be fitted yet (measuring / steady / cap / no active session).
struct ForecastLine: View {
    let f: Forecast
    let theme: Theme
    let tint: Color
    let now: Date
    @ObservedObject private var prefs = Prefs.shared

    var body: some View {
        HStack(spacing: 4) {
            if emphasis {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundStyle(theme.warn)
            }
            Text(theme.name(caption))
                .foregroundStyle(tint)
            Spacer(minLength: 0)
            if let rate {
                Text(theme.name(rate))
                    .foregroundStyle(tint)
            }
        }
        .font(theme.font(10, emphasis ? .semibold : .regular))
        .monospacedDigit()
        .lineLimit(1)
    }

    private var emphasis: Bool { f.warnsBeforeReset || f.kind == .limitReached }

    private var caption: String {
        switch f.kind {
        case .rate:
            if f.warnsBeforeReset, let hits = f.hitsLimitAt {
                return T.t("forecast.limit", T.clock(hits, now: now), T.countdown(to: hits, now: now))
            }
            if let r = f.atReset {
                return T.t("forecast.atReset", "\(Int(r.rounded()))")
            }
            return T.t("forecast.rateOnly", rateValue)
        case .steady:
            if let r = f.atReset {
                return T.t("forecast.steadyAtReset", "\(Int(r.rounded()))")
            }
            return T.t("forecast.steady")
        case .measuring:
            return T.t("forecast.measuring")
        case .limitReached:
            if let r = f.resetsAt, r > now {
                return T.t("forecast.limitReachedIn", T.countdown(to: r, now: now))
            }
            return T.t("forecast.limitReached")
        case .noSession:
            return T.t("forecast.noSession")
        }
    }

    private var rate: String? {
        switch f.kind {
        case .rate: return T.t("forecast.rate", rateValue)
        case .steady, .measuring: return T.t("forecast.rateIdle")
        case .limitReached, .noSession: return nil
        }
    }

    private var rateValue: String {
        f.ratePerHour >= 10 ? String(Int(f.ratePerHour.rounded())) : String(format: "%.1f", f.ratePerHour)
    }
}

// MARK: - Bars

/// A 3 pt track. Filled with what is left, matching the percent on the compact line.
struct SimpleBar: View {
    var remaining: Double?
    var tint: Color
    var track: Color

    var body: some View {
        GeometryReader { g in
            let p = min(max(remaining ?? 0, 0), 100) / 100
            ZStack(alignment: .leading) {
                Capsule().fill(track.opacity(remaining == nil ? 0.35 : 1))
                if p > 0 {
                    Capsule().fill(tint).frame(width: max(2, g.size.width * p))
                }
            }
        }
    }
}

struct UsageBar: View {
    let percent: Double
    let pace: Double?
    let style: BarStyle
    let theme: Theme
    let tint: Color

    private var p: Double { min(max(percent, 0), 100) / 100 }

    var body: some View {
        switch style {
        case .blocks:
            // As many cells as fit (10 pt monospaced ≈ 6.02 pt per glyph).
            GeometryReader { g in
                let n = max(6, Int(g.size.width / 6.1))
                let f = Int((p * Double(n)).rounded())
                Text(String(repeating: "█", count: f) + String(repeating: "░", count: n - f))
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(tint)
                    .lineLimit(1)
                    .fixedSize()
                    .frame(maxHeight: .infinity)
            }
            .frame(height: 12)
        case .segments:
            let n = 16
            let f = Int((p * Double(n)).rounded())
            HStack(spacing: 2) {
                ForEach(0..<n, id: \.self) { i in
                    Rectangle().fill(i < f ? tint : theme.track).frame(height: 7)
                }
            }
            .overlay(paceTick)
        case .hairline:
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Rectangle().stroke(tint.opacity(0.6), lineWidth: 0.8)
                    Rectangle().fill(tint).frame(width: max(0, (g.size.width - 3) * p)).padding(1.5)
                }
            }
            .frame(height: 7)
            .overlay(paceTick)
        case .capsule, .health:
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(theme.track)
                    if p > 0 { Capsule().fill(tint).frame(width: max(5, g.size.width * p)) }
                }
            }
            .frame(height: 6)
            .overlay(paceTick)
        }
    }

    /// Thin marker showing where an even pace would be right now.
    @ViewBuilder private var paceTick: some View {
        if let pace {
            GeometryReader { g in
                ZStack {
                    Rectangle()
                        .fill(theme.fg.opacity(0.75))
                        .frame(width: 1.5, height: g.size.height + 4)
                    Color.clear   // wider hover target than the 1.5 pt line
                        .frame(width: 12, height: g.size.height + 10)
                        .contentShape(Rectangle())
                        .help(Self.paceHelp(used: percent, pace: pace))
                }
                .offset(x: g.size.width * pace / 100 - g.size.width / 2)
                .frame(width: g.size.width, height: g.size.height)
            }
        }
    }

    static func paceHelp(used: Double, pace: Double) -> String {
        let diff = Int((used - pace).rounded())
        let verdict = diff > 2 ? T.t("pace.ahead", "\(diff)")
            : diff < -2 ? T.t("pace.under", "\(-diff)")
            : T.t("pace.on")
        return T.t("pace.help", "\(Int(pace.rounded()))", "\(Int(used.rounded()))", verdict)
    }
}

// MARK: - Raid frames (MMO-style unit frames: HP = quota left)

struct RaidGrid: View {
    let items: [ProviderSnapshot]
    let theme: Theme
    let compact: Bool
    let now: Date
    let revivedAt: [String: Date]

    var body: some View {
        let cols = items.count > 3 ? 2 : 1
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(176), spacing: 6), count: cols),
                  alignment: .leading, spacing: 6) {
            ForEach(items) {
                RaidFrame(snap: $0, theme: theme, compact: compact, now: now, revivedAt: revivedAt[$0.id])
            }
        }
    }
}

struct RaidFrame: View {
    let snap: ProviderSnapshot
    let theme: Theme
    let compact: Bool
    let now: Date
    let revivedAt: Date?

    static let reviveDuration: TimeInterval = 2.4

    private var primary: UsageWindow? { snap.gauges.first }
    private var secondary: UsageWindow? { snap.gauges.dropFirst().first }
    private var online: Bool { primary != nil }
    private var hp: Double { primary?.remainingPercent ?? 0 }
    private var critical: Bool { snap.windows.contains { $0.usedPercent >= 90 } }
    private var doom: Forecast? {
        snap.windows.compactMap(\.forecast).filter(\.warnsBeforeReset)
            .min { ($0.hitsLimitAt ?? .distantFuture) < ($1.hitsLimitAt ?? .distantFuture) }
    }

    private var hpColor: Color {
        if !online { return Color.gray }
        if hp > 50 { return theme.hpHigh }
        if hp > 20 { return theme.hpMid }
        return theme.hpLow
    }

    var body: some View {
        // Animate only while something is happening; idle frames stay static.
        let reviving = revivedAt.map { Date().timeIntervalSince($0) < Self.reviveDuration + 0.2 } ?? false
        if (critical && online) || reviving {
            TimelineView(.animation(minimumInterval: 1.0 / 30)) { tl in frame(at: tl.date) }
        } else {
            frame(at: nil)
        }
    }

    /// 0…1 while the revive animation runs, nil otherwise.
    private func reviveProgress(_ t: Date?) -> Double? {
        guard let t, let r = revivedAt else { return nil }
        let p = t.timeIntervalSince(r) / Self.reviveDuration
        return (0..<1).contains(p) ? p : nil
    }

    private func frame(at t: Date?) -> some View {
        let revive = reviveProgress(t)
        // Pulse ~0.8 Hz between 35% and 100%.
        let pulse = t.map { 0.35 + 0.65 * (0.5 + 0.5 * sin($0.timeIntervalSinceReferenceDate * 2 * .pi / 1.25)) } ?? 1
        let fill = revive.map { hp * (1 - pow(1 - min(1, $0 / 0.7), 3)) } ?? hp   // ease-out refill

        return VStack(alignment: .leading, spacing: 2) {
            ZStack(alignment: .leading) {
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Rectangle().fill(theme.track)
                        Rectangle()
                            .fill(LinearGradient(colors: [hpColor, hpColor.opacity(0.6)],
                                                 startPoint: .top, endPoint: .bottom))
                            .frame(width: g.size.width * fill / 100)
                        if let p = revive {   // golden wash sweeping across the bar
                            LinearGradient(colors: [.clear, Color(hex: "#FFF3B0").opacity(0.9), .clear],
                                           startPoint: .leading, endPoint: .trailing)
                                .frame(width: g.size.width * 0.45)
                                .offset(x: g.size.width * (p * 1.5 - 0.45))
                                .blendMode(.screen)
                        }
                    }
                }
                HStack(spacing: 5) {
                    Rectangle().fill(online ? snap.info.color : .gray).frame(width: 3)
                        .padding(.vertical, 3)
                    Badge(info: snap.info, theme: theme, size: 16)
                    Text(snap.info.name)
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(online ? Color.white : .gray)
                        .shadow(color: .black, radius: 0, x: 1, y: 1)
                        .lineLimit(1)
                    Spacer(minLength: 2)
                    Text(online ? "\(Int(hp.rounded()))%" : "—")
                        .font(.system(size: 11, weight: .heavy))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .shadow(color: .black, radius: 0, x: 1, y: 1)
                }
                .padding(.trailing, 4)
            }
            .frame(height: 24)

            if !compact, let s = secondary {
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Rectangle().fill(theme.track)
                        Rectangle().fill(theme.mana).frame(width: g.size.width * s.remainingPercent / 100)
                    }
                }
                .frame(height: 5)
            }

            if !compact {
                HStack {
                    status(revive: revive != nil || recentlyRevived(t))
                    Spacer()
                    Text(T.countdown(to: primary?.resetsAt, now: now))
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(theme.dim)
                }
            }
        }
        .padding(3)
        .background(Color.black.opacity(0.4))
        .overlay(Rectangle().stroke((theme.border ?? .gray).opacity(0.6), lineWidth: 1))
        .overlay {
            if critical && online {
                Rectangle()
                    .stroke(theme.danger.opacity(pulse), lineWidth: 2)
                    .shadow(color: theme.danger.opacity(pulse * 0.9), radius: 5)
            }
        }
        .overlay {
            if let p = revive {   // halo + rising cross
                Rectangle().stroke(Color(hex: "#FFD966").opacity(1 - p), lineWidth: 2)
                    .shadow(color: Color(hex: "#FFD966").opacity(1 - p), radius: 8)
                Text("✚")
                    .font(.system(size: 16, weight: .black))
                    .foregroundStyle(Color(hex: "#FFE98A").opacity(1 - p))
                    .shadow(color: Color(hex: "#FFD966"), radius: 4)
                    .offset(y: -14 * p)
            }
        }
        .opacity(online ? 1 : 0.55)
    }

    private func recentlyRevived(_ t: Date?) -> Bool {
        guard let r = revivedAt else { return false }
        return (t ?? Date()).timeIntervalSince(r) < 30
    }

    private func status(revive: Bool) -> some View {
        let (text, color): (String, Color) = {
            guard online else {
                // Connected but nothing with a limit: show the reading, not "Offline".
                if let w = snap.windows.first, let t = w.amountText { return ("\(w.label) \(t)", theme.dim) }
                if case .idle = snap.state { return (T.t("raid.signedIn"), theme.dim) }
                return (T.t("raid.offline"), theme.dim)
            }
            if revive { return (T.t("raid.resurrected"), Color(hex: "#FFD966")) }
            if snap.windows.contains(where: { $0.usedPercent >= 95 }) { return (T.t("raid.exhausted"), theme.danger) }
            if let f = doom, let hits = f.hitsLimitAt { return (T.t("raid.outBy", T.clock(hits, now: now)), theme.warn) }
            if snap.windows.allSatisfy({ $0.usedPercent < 10 }) { return (T.t("raid.rested"), theme.hpHigh) }
            return (snap.plan ?? "", theme.dim)
        }()
        return Text(text)
            .font(.system(size: 9, weight: .semibold, design: .serif))
            .foregroundStyle(color)
            .lineLimit(1)
    }
}

/// One line of MMO-style combat log under the raid frames.
struct CombatLog: View {
    let line: LogLine
    let theme: Theme

    var body: some View {
        HStack(spacing: 6) {
            Text("[\(Fmt.clock(line.at))]")
                .foregroundStyle(theme.dim)
            Text(line.text)
                .foregroundStyle(color)
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .font(.system(size: 10, weight: .medium, design: .serif))
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.black.opacity(0.45))
        .overlay(Rectangle().stroke((theme.border ?? .gray).opacity(0.35), lineWidth: 1))
        .id(line.id)
        .transition(.opacity)
    }

    private var color: Color {
        switch line.kind {
        case .info: return theme.fg
        case .heal: return Color(hex: "#FFD966")
        case .warn: return theme.warn
        case .danger: return theme.danger
        }
    }
}

// MARK: - Hover explanation

struct ExplainCard: View {
    let lines: [String]
    let theme: Theme
    var onCard: (Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                Text(theme.name(line))
                    .font(theme.font(11))
                    .foregroundStyle(theme.fg)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12)
        .frame(width: 280, alignment: .leading)
        .onHover(perform: onCard)
        .onAppear { DetailWindows.mark() }
    }
}

enum DetailFacts {
    static func row(_ snap: ProviderSnapshot, account: AccountInfo?, logged: String?, shownToday: String?, now: Date) -> [String] {
        var lines = [snap.info.name]
        var usedToday = false
        for window in snap.windows {
            if window.label == "TODAY", let shownToday {
                if !usedToday { lines.append(replaceEpochs(shownToday)); usedToday = true }
                continue
            }
            lines.append(replaceEpochs(windowLine(window, now: now)))
        }
        if !usedToday, let shownToday { lines.append(replaceEpochs(shownToday)) }
        let plan = snap.plan ?? account?.plan
        lines.append(plan.map { T.t("detail.planLine", T.surface($0)) } ?? T.t("detail.planMissing"))
        lines.append(replaceEpochs(renewal(snap, account: account, now: now)))
        lines.append(connect(snap))
        lines.append(T.t("detail.sourceLine", source(snap, account: account)))
        let base = String(snap.id.split(separator: "@").first ?? Substring(snap.id))
        if SubscriptionRows.ids.contains(base) {
            if let raw = ProviderCatalog.spec(base)?.billingURL {
                lines.append(T.t("detail.usageLink", raw))
            }
            if let raw = ProviderCatalog.spec(base)?.secondaryURL {
                lines.append(T.t("detail.billingLink", raw))
            }
        }
        if let at = snap.updatedAt { lines.append(T.t("detail.refreshed", T.clock(at, now: now))) }
        else { lines.append(T.t("detail.refreshMissing")) }
        if let logged, !logged.isEmpty { lines.append(replaceEpochs(logged)) }
        if let price = account?.monthlyPrice {
            lines.append(price == 0 ? T.t("card.free") : T.t("card.perMonth", Fmt.money(price, account?.currency ?? "USD")))
        }
        return lines
    }

    static func group(_ family: ProviderFamily, members: [ProviderSnapshot], account: AccountInfo?) -> [String] {
        var lines = [T.t("detail.groupBody", family.name)]
        if let plan = account?.plan { lines.append(T.t("detail.planLine", T.surface(plan))) }
        if let bill = account?.nextBill { lines.append(T.t("detail.renewLine", Fmt.shortDate(bill))) }
        lines.append(members.map(\.info.name).joined(separator: ", "))
        if let source = account?.screenSource ?? account?.source, !source.isEmpty {
            lines.append(T.t("detail.sourceLine", source))
        }
        return lines
    }

    static func chart(cost: Bool, scanned: Date?, now: Date) -> [String] {
        var lines = [T.t(cost ? "detail.chartCostBody" : "detail.chartBody")]
        if let scanned { lines.append(T.t("detail.refreshed", T.clock(scanned, now: now))) }
        else { lines.append(T.t("detail.refreshMissing")) }
        return lines
    }

    private static func windowLine(_ window: UsageWindow, now: Date) -> String {
        let name: String
        if let key = DetailMeaning.windowKey(label: window.label) { name = T.t(key) }
        else if case .balance = window.measure { name = T.t("detail.windowBalance") }
        else { name = T.surface(ProviderRow.shownLabel(window.label)) }
        if window.gauged { return T.t("detail.usedOf", name, "\(Int(window.usedPercent.rounded()))") }
        if let amount = window.amountText, !amount.isEmpty { return T.t("detail.amount", name, amount) }
        let when = T.countdown(to: window.resetsAt, now: now)
        return when.isEmpty ? name : T.t("detail.resetLine", when)
    }

    private static func renewal(_ snap: ProviderSnapshot, account: AccountInfo?, now: Date) -> String {
        if let bill = account?.nextBill { return T.t("detail.renewLine", Fmt.shortDate(bill)) }
        if let reset = snap.windows.compactMap(\.resetsAt).filter({ $0 > now }).min() {
            return T.t("detail.resetLine", T.countdown(to: reset, now: now))
        }
        let base = String(snap.id.split(separator: "@").first ?? Substring(snap.id))
        let saved = Prefs.shared.subscription(for: base)
        if !saved.renewal.isEmpty { return T.t("detail.renewLine", saved.renewal) }
        return T.t("detail.renewMissing")
    }

    private static func connect(_ snap: ProviderSnapshot) -> String {
        switch snap.state {
        case .idle(let message, _):
            if ServiceUse.presence(forMessage: message, connected: false) == .installOnly {
                return T.surface(message)
            }
            return T.t("detail.connected")
        case .ok: return T.t("detail.connected")
        case .loading: return T.t("hud.loading")
        case .unavailable(let message), .error(let message): return T.surface(message)
        }
    }

    /// A 10-digit unix time is a date, not a usage figure.
    static func replaceEpochs(_ text: String) -> String {
        var out = ""
        var digits = ""
        func flush() {
            if digits.count == 10, let n = Double(digits), n > 1_000_000_000, n < 4_000_000_000 {
                out += Fmt.shortDate(Date(timeIntervalSince1970: n))
            } else {
                out += digits
            }
            digits = ""
        }
        for ch in text {
            if ch.isNumber { digits.append(ch) } else { flush(); out.append(ch) }
        }
        flush()
        return out
    }

    private static func source(_ snap: ProviderSnapshot, account: AccountInfo?) -> String {
        if let screen = account?.screenSource, !screen.isEmpty { return screen }
        if let source = account?.source, !source.isEmpty { return source }
        let base = String(snap.id.split(separator: "@").first ?? Substring(snap.id))
        if ["claude", "codex", "gemini", "cline", "roo"].contains(base) { return T.t("detail.sourceLogs") }
        return T.t("detail.sourceService")
    }
}

/// Marks the popover window so a pointer on the card still counts as inside the HUD.
enum DetailWindows {
    static let identifier = NSUserInterfaceItemIdentifier("PhosphorDetail")

    static func mark() {
        DispatchQueue.main.async {
            let mouse = NSEvent.mouseLocation
            for window in NSApp.windows where window.isVisible && window.frame.contains(mouse) {
                if window.identifier != NSUserInterfaceItemIdentifier("PhosphorStatus") {
                    window.identifier = identifier
                }
            }
        }
    }

    static func contains(_ mouse: NSPoint, panel: NSWindow) -> Bool {
        if panel.frame.contains(mouse) { return true }
        let related = (panel.childWindows ?? []) + NSApp.windows.filter { $0.parent === panel }
        if related.contains(where: { $0.isVisible && $0.frame.contains(mouse) }) { return true }
        return NSApp.windows.contains {
            $0.identifier == identifier && $0.isVisible && $0.frame.contains(mouse)
        }
    }
}

// MARK: - Account card (hover)

final class HoverState: ObservableObject {
    @Published var inside = false
    @Published var showCard = false
    @Published var pinned = false
    @Published var onCard = false
    private var showTicket = 0
    private var hideTicket = 0
    private var observer: NSObjectProtocol?

    init() {
        observer = NotificationCenter.default.addObserver(
            forName: HUDTips.hideAnchors, object: nil, queue: .main
        ) { [weak self] _ in
            self?.dismissFromOutside()
        }
    }

    deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }

    var presented: Binding<Bool> {
        Binding(get: { self.showCard }, set: { show in
            self.showCard = show
            if !show { self.pinned = false }
        })
    }

    func hover(_ inside: Bool, ready: Bool = true) {
        self.inside = inside
        if inside {
            hideTicket += 1
            let ticket = showTicket + 1
            showTicket = ticket
            DispatchQueue.main.asyncAfter(deadline: .now() + HUDTips.cardDelay) { [weak self] in
                guard let self, self.inside, ready, self.showTicket == ticket else { return }
                self.showCard = true
            }
        } else if !pinned {
            let ticket = hideTicket + 1
            hideTicket = ticket
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
                guard let self, !self.inside, !self.pinned, !self.onCard, self.hideTicket == ticket else { return }
                self.showCard = false
            }
        }
    }

    /// The pointer moved onto the card itself. That is not leaving.
    func cardHover(_ inside: Bool) {
        onCard = inside
        if inside {
            hideTicket += 1
            showCard = true
            DetailWindows.mark()
        } else if !self.inside && !pinned {
            showCard = false
        }
    }

    func dismissFromOutside() {
        inside = false
        onCard = false
        pinned = false
        showTicket += 1
        hideTicket += 1
        showCard = false
    }

    /// First click keeps the card open. The next click, or a click outside, closes it.
    func togglePin() {
        if pinned {
            pinned = false
            showCard = false
        } else {
            pinned = true
            showCard = true
        }
    }
}

struct AccountCard: View {
    let name: String
    let account: AccountInfo
    let theme: Theme
    var health: ProviderHealth? = nil
    var logged: String? = nil
    var pinned = false

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(name).font(.system(size: 13, weight: .semibold))
                .background(HoverTipAnchor(text: pinned ? T.t("card.pinClose") : T.t("card.pinOpen")))
            if let stale = account.staleText {
                Text("⚠︎ " + T.t("card.stale", stale))
                    .font(.system(size: 11, weight: .medium)).foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let health {
                Text("● \(T.t("health.\(health.level)")): \(health.summary)")
                    .font(.system(size: 11)).foregroundStyle(health.level >= .partialOutage ? .red : .yellow)
                    .fixedSize(horizontal: false, vertical: true)
            }
            field(T.t("card.plan"), account.plan.map { $0 + mark("plan") }, account.planNote)
            field(T.t("card.monthlyPrice"), account.monthlyPrice.map { p in
                (p == 0 ? T.t("card.free") : T.t("card.perMonth", Fmt.money(p, account.currency))) + mark("price")
            }, account.priceNote)
            field(T.t("card.nextBill"), account.nextBill.map { Fmt.shortDate($0) + mark("bill") }, account.billNote)
            VStack(alignment: .leading, spacing: 2) {
                Text(T.t("card.credits")).font(.system(size: 10)).foregroundStyle(.secondary)
                ForEach(account.credits, id: \.self) { c in
                    Text("\(T.credit(c.title)) · \(c.amount)" + (c.expires.map { " · " + T.t("card.expires", Fmt.shortDate($0)) } ?? ""))
                        .font(.system(size: 12))
                        .background(HoverTipAnchor(text: pinned ? creditDetail(c) : ""))
                }
                if let note = account.creditsNote {
                    Text(note).font(.system(size: 11)).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if account.credits.isEmpty && account.creditsNote == nil {
                    Text(T.t("card.none")).font(.system(size: 12))
                }
            }
            if let logged {
                Text(logged).font(.system(size: 11)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .background(HoverTipAnchor(text: pinned ? T.t("card.localLogs") : ""))
            }
            Divider()
            Text(T.t("card.readFrom", account.source)).font(.system(size: 10)).foregroundStyle(.secondary)
            if let checked = account.screenCheckedAt {
                Text(T.t("card.screen", account.screenSource ?? T.t("card.screenDefault"), Fmt.shortDate(checked)))
                    .font(.system(size: 10)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12)
        .frame(width: 300, alignment: .leading)
    }

    private func mark(_ f: String) -> String { account.fromScreen.contains(f) ? " *" : "" }

    private func creditDetail(_ c: CreditInfo) -> String {
        var text = T.t("card.creditFrom", T.credit(c.title), c.amount, account.source)
        if let expires = c.expires { text += T.t("card.creditExpires", Fmt.shortDate(expires)) }
        return text
    }

    @ViewBuilder
    private func field(_ label: String, _ value: String?, _ note: String?) -> some View {
        let detail = note ?? (value == nil
            ? T.t("card.missing", label, account.source)
            : T.t("card.from", label, account.source))
        VStack(alignment: .leading, spacing: 1) {
            Text(label).font(.system(size: 10)).foregroundStyle(.secondary)
            if let value {
                Text(value).font(.system(size: 12, weight: .medium))
            } else {
                Text(T.t("card.couldnt", note ?? T.t("card.notReported"))).font(.system(size: 11)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .background(HoverTipAnchor(text: pinned ? detail : ""))
    }
}

/// HUD tooltips. NSInitialToolTipDelay is milliseconds. 300 measured 0.41–0.45s
/// once the tooltip window appeared, so the delay is 170ms and the total is about 0.3s.
enum HUDTips {
    static let delay: TimeInterval = 0.3
    static let tooltipMilliseconds = 170
    /// The popover animation adds about a tenth, so the card is on screen at 0.3s.
    static let cardDelay: TimeInterval = 0.2
    static let hideAnchors = Notification.Name("phosphor-hide-tips")

    static func install() {
        UserDefaults.standard.set(tooltipMilliseconds, forKey: "NSInitialToolTipDelay")
        let center = NotificationCenter.default
        center.addObserver(forName: NSScrollView.didLiveScrollNotification, object: nil, queue: .main) { _ in dismiss() }
    }

    static func dismiss() {
        centerPost()
        let abort = NSSelectorFromString("abortToolTip")
        let sharedSel = NSSelectorFromString("sharedToolTipManager")
        guard let manager = NSClassFromString("NSToolTipManager") else { return }
        let object = manager as AnyObject
        guard object.responds(to: sharedSel),
              let shared = object.perform(sharedSel)?.takeUnretainedValue() else { return }
        if (shared as AnyObject).responds(to: abort) {
            _ = (shared as AnyObject).perform(abort)
        }
    }

    private static func centerPost() {
        NotificationCenter.default.post(name: hideAnchors, object: nil)
    }
}

/// `.help` does not appear inside a SwiftUI popover. This tracking area does, including on a
/// non-key panel, and draws its own note above the card.
struct HoverTipAnchor: NSViewRepresentable {
    var text: String

    func makeNSView(context: Context) -> HoverTipHost {
        let view = HoverTipHost()
        view.text = text
        return view
    }

    func updateNSView(_ view: HoverTipHost, context: Context) {
        view.text = text
    }
}

final class HoverTipHost: NSView {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func rightMouseDown(with event: NSEvent) {
        if HUDPanel.onRightClick?(event) == true { return }
        super.rightMouseDown(with: event)
    }
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        NotificationCenter.default.addObserver(self, selector: #selector(hideFromNote), name: HUDTips.hideAnchors, object: nil)
    }
    required init?(coder: NSCoder) { return nil }

    @objc private func hideFromNote() {
        showTask?.cancel()
        hide()
    }

    var text: String = "" {
        didSet {
            guard text != oldValue else { return }
            updateTrackingAreas()
            if text.isEmpty { hide() }
        }
    }

    private var tip: NSPanel?
    private var label: NSTextField?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        guard !text.isEmpty else { return }
        addTrackingArea(NSTrackingArea(rect: bounds,
                                       options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }

    private var showTask: DispatchWorkItem?

    override func mouseEntered(with event: NSEvent) {
        showTask?.cancel()
        let task = DispatchWorkItem { [weak self] in self?.show() }
        showTask = task
        DispatchQueue.main.asyncAfter(deadline: .now() + HUDTips.delay, execute: task)
    }
    override func mouseExited(with event: NSEvent) {
        showTask?.cancel()
        hide()
    }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { hide() }
    }

    private func show() {
        guard !text.isEmpty, let window, !HUDPanel.menuIsOpen else { return }
        let panel = tip ?? makeTip()
        let field = label!
        field.stringValue = text
        let width: CGFloat = 280
        let measured = field.cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: width - 16, height: 400))
            ?? NSSize(width: width - 16, height: 16)
        let height = min(180, max(28, ceil(measured.height) + 12))
        field.frame = NSRect(x: 8, y: 6, width: width - 16, height: height - 12)
        let local = convert(NSPoint(x: bounds.midX - width / 2, y: bounds.maxY + 4), to: nil)
        var origin = window.convertPoint(toScreen: local)
        if let vis = window.screen?.visibleFrame ?? NSScreen.main?.visibleFrame {
            if origin.x + width > vis.maxX { origin.x = vis.maxX - width - 4 }
            if origin.x < vis.minX { origin.x = vis.minX + 4 }
            if origin.y + height > vis.maxY { origin.y = window.convertPoint(toScreen: convert(NSPoint(x: 0, y: bounds.minY - height - 4), to: nil)).y }
        }
        panel.setFrame(NSRect(x: origin.x, y: origin.y, width: width, height: height), display: true)
        panel.orderFrontRegardless()
    }

    private func hide() { tip?.orderOut(nil) }

    static func dismissAll() {
        NotificationCenter.default.post(name: HUDTips.hideAnchors, object: nil)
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
        tip = panel
        label = field
        return panel
    }

    deinit { tip?.orderOut(nil) }
}

// MARK: - Badge (monogram, or user-supplied icon)

enum ServiceIcon {
    static func image(_ id: String) -> NSImage { mark(id) }

    /// A file logo when one is installed, otherwise a drawn monogram. Never the blank app icon.
    static func mark(_ id: String) -> NSImage {
        if let logo = logo(id), let drawn = bitmap(logo), hasInk(drawn) { return drawn }
        return monogram(id)
    }

    /// NSAlert only draws an image that has a bitmap representation. lockFocus images stay blank.
    static func bitmap(_ image: NSImage) -> NSImage? {
        let pixels = 64
        let side = CGFloat(pixels)
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        rep.size = NSSize(width: side, height: side)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSColor.clear.setFill()
        NSRect(x: 0, y: 0, width: side, height: side).fill()
        image.draw(in: NSRect(x: 0, y: 0, width: side, height: side),
                   from: NSRect(origin: .zero, size: image.size),
                   operation: .sourceOver, fraction: 1)
        NSGraphicsContext.restoreGraphicsState()
        let out = NSImage(size: NSSize(width: side, height: side))
        out.addRepresentation(rep)
        return out
    }

    static func hasInk(_ image: NSImage) -> Bool {
        guard let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) else { return false }
        let width = rep.pixelsWide
        let height = rep.pixelsHigh
        guard width > 0, height > 0 else { return false }
        let step = max(1, min(width, height) / 8)
        for y in stride(from: 0, to: height, by: step) {
            for x in stride(from: 0, to: width, by: step) {
                if let color = rep.colorAt(x: x, y: y), color.alphaComponent > 0.2 { return true }
            }
        }
        return false
    }

    private static func monogram(_ id: String) -> NSImage {
        let info = ProviderInfo.lookup(id)
        let pixels = 64
        let side = CGFloat(pixels)
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                                   bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                   colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
        let image = NSImage(size: NSSize(width: side, height: side))
        if let rep {
            rep.size = NSSize(width: side, height: side)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
            fill(info.colorHex).setFill()
            NSBezierPath(roundedRect: NSRect(x: 0, y: 0, width: side, height: side), xRadius: 14, yRadius: 14).fill()
            let text = info.monogram as NSString
            let font = NSFont.boldSystemFont(ofSize: text.length > 1 ? 22 : 28)
            let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.white]
            let box = text.size(withAttributes: attrs)
            text.draw(at: NSPoint(x: (side - box.width) / 2, y: (side - box.height) / 2), withAttributes: attrs)
            NSGraphicsContext.restoreGraphicsState()
            image.addRepresentation(rep)
        }
        return image
    }

    private static func fill(_ hex: String) -> NSColor {
        var value: UInt64 = 0
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        Scanner(string: cleaned).scanHexInt64(&value)
        return NSColor(srgbRed: CGFloat((value >> 16) & 0xff) / 255,
                       green: CGFloat((value >> 8) & 0xff) / 255,
                       blue: CGFloat(value & 0xff) / 255,
                       alpha: 1)
    }

    /// A real logo, or nil. The application icon is a blank square on an unsigned build.
    static func logo(_ id: String) -> NSImage? {
        let base = String(id.split(separator: "@").first ?? Substring(id))
        return IconCache.image(base)
    }
}

enum BundledMark {
    /// SwiftPM's Bundle.module traps when Phosphor_Phosphor.bundle is missing.
    /// Look the bundle up by path, then the logos copied next to the app executable.
    static func image(_ id: String) -> NSImage? {
        let base = String(id.split(separator: "@").first ?? Substring(id))
        for ext in ["png", "svg"] {
            let url = bundledURL(base, ext: ext)
                ?? Bundle.main.url(forResource: base, withExtension: ext, subdirectory: "Logos")
            guard let url else { continue }
            if ext == "svg", let data = try? Data(contentsOf: url), let img = Logos.image(data, svg: true) {
                return img
            }
            if let img = NSImage(contentsOf: url) { return img }
        }
        return nil
    }

    private static func bundledURL(_ name: String, ext: String) -> URL? {
        let roots = [Bundle.main.resourceURL, Bundle.main.bundleURL].compactMap { $0 }
        let relative = [
            "BundledLogos/\(name).\(ext)",
            "\(name).\(ext)",
            "Contents/Resources/BundledLogos/\(name).\(ext)",
            "Contents/Resources/\(name).\(ext)",
        ]
        for root in roots {
            let bundle = root.appendingPathComponent("Phosphor_Phosphor.bundle")
            for path in relative {
                let file = bundle.appendingPathComponent(path)
                if FileManager.default.fileExists(atPath: file.path) { return file }
            }
        }
        return nil
    }
}

enum IconCache {
    private static var store: [String: NSImage?] = [:]
    static func reset() { store = [:] }
    /// Repo screenshots (--stage) never show third-party logos, even if this Mac has them.
    private static let disabled = CommandLine.arguments.contains("--stage")

    static func image(_ id: String) -> NSImage? {
        if disabled { return nil }
        if let hit = store[id] { return hit }
        // A file in ~/.config/phosphor/icons wins (user's own or downloaded), then the installed
        // app's own icon, else the monogram.
        let img = NSImage(contentsOf: Paths.icon(for: id)) ?? BundledMark.image(id) ?? Logos.localAppIcon(id)
        store[id] = img
        return img
    }
}

struct Badge: View {
    let info: ProviderInfo
    let theme: Theme
    let size: CGFloat

    var body: some View {
        if let img = IconCache.image(info.id) {
            Image(nsImage: img)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .padding(theme.layout == .raid ? size * 0.12 : 0)
                .frame(width: size, height: size)
                .background {   // on a coloured HP bar, logos need a dark plate to stay visible
                    if theme.layout == .raid {
                        RoundedRectangle(cornerRadius: size * 0.28).fill(Color.black.opacity(0.6))
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: size * 0.25))
                .saturation(theme.monochrome ? 0 : 1)
                .colorMultiply(theme.monochrome ? theme.fg : .white)
        } else {
            let tint = theme.tint(info)
            ZStack {
                if theme.layout == .raid {   // sits on a coloured HP bar: give it a dark plate
                    RoundedRectangle(cornerRadius: size * 0.28).fill(Color.black.opacity(0.6))
                }
                RoundedRectangle(cornerRadius: size * 0.28)
                    .fill(tint.opacity(theme.monochrome ? 0.08 : 0.22))
                RoundedRectangle(cornerRadius: size * 0.28)
                    .strokeBorder(tint.opacity(0.85), lineWidth: 1)
                Text(info.monogram)
                    .font(.system(size: size * (info.monogram.count > 1 ? 0.4 : 0.52), weight: .bold,
                                  design: theme.design))
                    .foregroundStyle(tint)
            }
            .frame(width: size, height: size)
        }
    }
}

// MARK: - Backdrops & effects

struct BackdropView: View {
    let theme: Theme
    var body: some View {
        switch theme.backdrop {
        case .material(let shade): ZStack { VisualEffect(); Color.black.opacity(shade) }
        case .solid(let c): c
        case .clear(let a): Color.black.opacity(a)
        }
    }
}

struct VisualEffect: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .hudWindow
        v.appearance = NSAppearance(named: .vibrantDark)   // stay dark over white windows
        // behindWindow + .active samples the desktop on a timer. A visible idle HUD was ~10% CPU.
        v.blendingMode = .withinWindow
        v.state = .inactive
        return v
    }
    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

struct Effects: View {
    let theme: Theme
    var body: some View {
        ZStack {
            if theme.scanlines { Scanlines() }
            if theme.vignette {
                GeometryReader { g in
                    let r = max(g.size.width, g.size.height)
                    RadialGradient(colors: [.clear, .black.opacity(0.4)], center: .center,
                                   startRadius: r * 0.3, endRadius: r * 0.75)
                }
            }
        }
        .allowsHitTesting(false)
    }
}

struct Glow: ViewModifier {
    let theme: Theme
    @ViewBuilder
    func body(content: Content) -> some View {
        if theme.glow {
            content.shadow(color: theme.fg.opacity(0.55), radius: theme.glowRadius)
        } else {
            content
        }
    }
}

struct Scanlines: View {
    var body: some View {
        Canvas { ctx, size in
            var y: CGFloat = 0
            while y < size.height {
                ctx.fill(Path(CGRect(x: 0, y: y, width: size.width, height: 1)), with: .color(.black.opacity(0.28)))
                y += 3
            }
        }
    }
}

struct MatrixRain: View {
    let color: Color
    private static let glyphs = Array("ｱｲｳｴｵｶｷｸｹｺｻｼｽｾｿﾀﾁﾂﾃﾄﾅﾆﾇﾈﾉ0123456789:=*+<>")

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 12)) { tl in
            Canvas { ctx, size in
                let t = tl.date.timeIntervalSinceReferenceDate
                let cell: CGFloat = 11
                let cols = Int(size.width / cell) + 1
                let rows = Int(size.height / cell) + 1
                let glyphs = MatrixRain.glyphs
                for c in 0..<cols {
                    let seed = (c &* 40503 &+ 7919) & 0xFFFF
                    let speed = 3.0 + Double(seed % 7)
                    let span = Double(rows + 14)
                    let head = Int((t * speed + Double(seed % 97)).truncatingRemainder(dividingBy: span))
                    for k in 0..<12 {
                        let r = head - k
                        guard r >= 0, r < rows else { continue }
                        let gi = (seed &+ r &* 31 &+ Int(t * 3)) % glyphs.count
                        let alpha = k == 0 ? 0.95 : 0.6 * (1 - Double(k) / 12)
                        ctx.draw(Text(String(glyphs[gi]))
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundColor(color.opacity(alpha)),
                                 at: CGPoint(x: CGFloat(c) * cell + cell / 2, y: CGFloat(r) * cell + cell / 2))
                    }
                }
            }
        }
        .opacity(0.28)
    }
}

// MARK: - Stage wallpaper (`--stage`, screenshots only)

struct StageWallpaper: View {
    /// PHOSPHOR_STAGE=white: a plain white "document" behind the HUD, to check contrast.
    private let white = ProcessInfo.processInfo.environment["PHOSPHOR_STAGE"] == "white"

    var body: some View {
        if white {
            ZStack(alignment: .topLeading) {
                Color.white
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(0..<24, id: \.self) { i in
                        Text("Lorem ipsum dolor sit amet, consectetur adipiscing elit, sed do eiusmod tempor \(i)")
                            .font(.system(size: 13)).foregroundStyle(.black.opacity(0.75))
                    }
                }
                .padding(30)
            }
        } else {
            wallpaper
        }
    }

    private var wallpaper: some View {
        ZStack {
            LinearGradient(colors: [Color(hex: "#0F1B3D"), Color(hex: "#2A1745"), Color(hex: "#0B2A36")],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            Circle().fill(Color(hex: "#FF7A59")).frame(width: 340).blur(radius: 90).offset(x: -260, y: -170)
            Circle().fill(Color(hex: "#3F8CFF")).frame(width: 380).blur(radius: 110).offset(x: 240, y: 120)
            Circle().fill(Color(hex: "#18C29C")).frame(width: 260).blur(radius: 90).offset(x: -120, y: 260)
        }
    }
}


// MARK: - Weekly sparkline

struct UsageSparkline: View {
    let values: [Double]
    let tint: Color
    var width: CGFloat = 52
    var helpText: String? = nil
    var body: some View {
        let pts = SparklineSeries.normalize(values)
        Canvas { ctx, size in
            guard let first = pts.first, pts.count >= 1 else { return }
            var line = Path()
            var fill = Path()
            func pt(_ i: Int, _ v: Double) -> CGPoint {
                let x = pts.count == 1 ? size.width / 2 : size.width * CGFloat(i) / CGFloat(pts.count - 1)
                let y = size.height - CGFloat(v) * (size.height - 2) - 1
                return CGPoint(x: x, y: y)
            }
            let start = pt(0, first)
            line.move(to: start)
            fill.move(to: CGPoint(x: start.x, y: size.height))
            fill.addLine(to: start)
            for (i, v) in pts.enumerated().dropFirst() {
                let p = pt(i, v)
                line.addLine(to: p)
                fill.addLine(to: p)
            }
            if let lastI = pts.indices.last {
                fill.addLine(to: CGPoint(x: pt(lastI, pts[lastI]).x, y: size.height))
                fill.closeSubpath()
            }
            ctx.fill(fill, with: .color(tint.opacity(0.22)))
            ctx.stroke(line, with: .color(tint.opacity(0.95)), lineWidth: 1.15)
        }
        .frame(width: width, height: 16)
        .help(helpText ?? T.t("sparkline.help"))
        .accessibilityLabel(T.t("sparkline.access"))
    }
}

struct TagRow: View {
    let tags: [String]
    let theme: Theme
    let tint: Color
    var body: some View {
        // Compact wrapping badges so every installed / loaded model name is visible.
        VStack(alignment: .leading, spacing: 3) {
            FlowTags(tags: tags, theme: theme, tint: tint)
        }
    }
}

/// Simple left-to-right wrapping row of name badges (no third-party layout helpers).
struct FlowTags: View {
    let tags: [String]
    let theme: Theme
    let tint: Color
    var body: some View {
        // A wrapping HStack via `+` text would truncate; use a flexible LazyVGrid with
        // adaptive columns so names stay readable even when many models are installed.
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 72), spacing: 4, alignment: .leading)],
                  alignment: .leading, spacing: 4) {
            ForEach(tags, id: \.self) { name in
                Text(name)
                    .font(theme.font(8, .medium))
                    .foregroundStyle(theme.fg)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(tint.opacity(0.18)))
                    .lineLimit(1)
            }
        }
    }
}

// MARK: - Hidden providers (restore)

struct HiddenServicesButton: View {
    let theme: Theme
    @ObservedObject var store: UsageStore
    @ObservedObject var prefs = Prefs.shared
    @StateObject private var pop = HoverFlag()

    var body: some View {
        Button { pop.on.toggle() } label: {
            HStack(spacing: 3) {
                Image(systemName: "eye")
                    .font(.system(size: 9, weight: .semibold))
                Text(theme.name(T.t("hidden.title")))
                    .font(theme.font(9, .medium))
                    .lineLimit(1)
            }
            .foregroundStyle(theme.dim)
        }
        .buttonStyle(.plain)
        .help(T.t("hidden.help"))
        .popover(isPresented: $pop.on, arrowEdge: .bottom) {
            HiddenServicesList(theme: theme, store: store)
                .environment(\.colorScheme, .dark)
                .presentationBackground(Color(white: 0.11))
        }
    }
}

struct HiddenServicesList: View {
    let theme: Theme
    @ObservedObject var store: UsageStore
    @ObservedObject var prefs = Prefs.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(T.t("hidden.title")).font(.system(size: 12, weight: .semibold))
            Text(T.t("hidden.body"))
                .font(.system(size: 10)).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            let catalog = ProviderCatalog.all.map(\.id)
            let extra = store.snapshots.map(\.id).filter { !catalog.contains($0) }
            let names = Dictionary(ProviderCatalog.all.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
            let ids = RowOrdering.sort(catalog + extra, defaultOrder: [], custom: prefs.rowOrder) { id in
                store.snapshots.first { $0.id == id }?.info.name ?? names[id] ?? ProviderInfo.lookup(id).name
            }
            ScrollView {
            ForEach(ids, id: \.self) { id in
                let name = store.snapshots.first { $0.id == id }?.info.name ?? ProviderInfo.lookup(id).name
                let mode = prefs.display(for: id)
                HStack(spacing: 8) {
                    Text(name).foregroundStyle(.primary).lineLimit(1)
                    Spacer(minLength: 8)
                    Menu(T.t(mode.labelKey)) {
                        ForEach(ServiceUse.Display.allCases, id: \.self) { choice in
                            Button(T.t(choice.labelKey)) { prefs.setDisplay(id, choice) }
                        }
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                }
            }
            }
            .frame(maxHeight: 420)
        }
        .padding(12)
        .frame(width: 320, alignment: .leading)
    }
}

private extension Array where Element: Hashable {
    func uniqued() -> [Element] {
        var seen = Set<Element>()
        return filter { seen.insert($0).inserted }
    }
}

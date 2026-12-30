import SwiftUI
import AppKit
import UniformTypeIdentifiers
import PhosphorCore

func placementLine(_ p: PRBenchmark.Placement) -> String {
    let tier = T.t("dev.tier.\(p.tier)")
    if p.tier == "Elite" { return T.t("dev.elite", tier, p.rate) }
    return T.t("dev.band", tier, p.rate, p.band)
}

/// Compact strip: PRs and commits, ROI, cost per PR, velocity and the benchmark tier. Hover for details.
struct DevStatsView: View {
    @ObservedObject var store: UsageStore
    @ObservedObject var dev: DevStatsService
    @ObservedObject private var prefs = Prefs.shared
    let theme: Theme
    @StateObject private var hover = HoverState()

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            if let e = Efficiency(store: store, dev: dev) {
                strip(e)
            } else {
                Text(theme.name(problemLine))
                    .font(theme.font(11, .semibold)).foregroundStyle(theme.warn)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 6).padding(.horizontal, 8)
        .background(RoundedRectangle(cornerRadius: 6).fill(theme.fg.opacity(0.06)))
        .contentShape(Rectangle())
        .onTapGesture { dev.refreshIfDue(force: true) }
        .help(T.t("dev.clickRefresh"))
        .onHover { hover.hover($0) }
        .popover(isPresented: hover.presented, arrowEdge: .leading) {
            if let e = Efficiency(store: store, dev: dev) {
                DevStatsDetail(e: e, store: store, dev: dev, theme: theme, pinned: hover.pinned)
                    .environment(\.colorScheme, .dark)
                    .presentationBackground(Color(white: 0.11))
                    .onHover { hover.cardHover($0) }
                    .onAppear { DetailWindows.mark() }
                    .onTapGesture { hover.togglePin() }
            }
        }
    }

    private var problemLine: String {
        guard let problem = dev.problem else {
            return dev.busy ? T.t("dev.reading") : T.t("dev.waiting")
        }
        if problem.hasPrefix("unknown-account:") {
            return T.t("dev.unknownAccount", String(problem.dropFirst("unknown-account:".count)))
        }
        return problem
    }

    @ViewBuilder private func strip(_ e: Efficiency) -> some View {
        let c = e.counts
        let stale = Date().timeIntervalSince(c.fetchedAt) > 600
        VStack(alignment: .leading, spacing: 2) {
            let pace = c.mergePace()
            Text(theme.name(pace.todayMultiple.map { T.t("dev.todayPace", "\(c.mergedToday)", DevCounts.multiple($0)) }
                             ?? T.t("dev.today", "\(c.mergedToday)")))
                .font(theme.font(15, .semibold))
                .foregroundStyle(theme.fg)
                .lineLimit(1)
            HStack(spacing: 6) {
                Text(theme.name(T.t("dev.summary", "\(c.merged30)", DevCounts.dayRate(pace.perDay), DevCounts.weekRate(pace.perWeek))))
                    .font(theme.font(12))
                    .foregroundStyle(theme.fg)
                    .lineLimit(1)
                Spacer(minLength: 4)
                PlacementBadge(label: placementLine(e.placement), elite: e.placement.tier == "Elite", theme: theme)
                    .help(PRBenchmark.source + " " + T.t("dev.teamMark"))
            }
            if prefs.rankBasis == "korea", dev.rankTable?.korea?.ready != true {
                Text(theme.name(koreaPending))
                    .font(theme.font(11))
                    .foregroundStyle(theme.dim)
                    .fixedSize(horizontal: false, vertical: true)
                if let built = dev.rankTable?.builtAt {
                    Text(theme.name(T.t("dev.rankAsOf", PRRankTable.asOf(built))))
                        .font(theme.font(9))
                        .foregroundStyle(theme.dim)
                }
            } else if dev.rankTable?.showsPersonalPercent == true, let hit = rankHit(c) {
                VStack(alignment: .leading, spacing: 1) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(theme.name(rankTitle(hit)))
                            .font(theme.font(15, .semibold))
                            .foregroundStyle(rankColor)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .layoutPriority(2)
                        if privateRankIncluded {
                            Text(theme.name(T.t("dev.rankPrivateBadge")))
                                .font(theme.font(9, .semibold))
                                .foregroundStyle(theme.dim)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                        }
                        Spacer(minLength: 4)
                        Text(theme.name(T.t("dev.rankAsOf", PRRankTable.asOf(hit.builtAt))))
                            .font(theme.font(9))
                            .foregroundStyle(theme.dim)
                            .lineLimit(1)
                            .layoutPriority(1)
                    }
                    if let percent = hit.nextPercent, let perWeek = hit.nextPerWeek, let more = hit.more {
                        Text(theme.name(T.t("dev.rankNext", "\(percent)", "\(perWeek)", "\(more)")))
                            .font(theme.font(9))
                            .foregroundStyle(theme.dim)
                            .lineLimit(1)
                    }
                }
                .help(rankHelp)
            } else if let covered = dev.rankTable?.hoursCovered, covered < PRRankTable.percentMinHours {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(theme.name(T.t("dev.rankCollecting")))
                        .font(theme.font(15, .semibold))
                        .foregroundStyle(rankColor)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                    Spacer(minLength: 4)
                    if let built = dev.rankTable?.builtAt, dev.rankTable?.bundled != true {
                        Text(theme.name(T.t("dev.rankAsOf", PRRankTable.asOf(built))))
                            .font(theme.font(9))
                            .foregroundStyle(theme.dim)
                            .lineLimit(1)
                    }
                }
                if prefs.rankBasis == "korea", let authors = dev.rankTable?.korea?.authors {
                    Text(theme.name(T.t("dev.rankKoreaBasis", "\(authors)")))
                        .font(theme.font(9))
                        .foregroundStyle(theme.dim)
                        .lineLimit(1)
                }
            }
            HStack(spacing: 6) {
                Text("@\(c.login)").foregroundStyle(theme.dim)
                Text(theme.name(T.t("dev.updated", T.clock(c.fetchedAt))))
                    .foregroundStyle(theme.dim)
                Spacer(minLength: 0)
            }
            .font(theme.font(9)).opacity(stale ? 0.45 : 1)
            // The efficiency values move to their own line before any of them is cut off.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) {
                    commitCounts(c)
                    Spacer(minLength: 2)
                    efficiency(e)
                }
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 6) {
                        commitCounts(c)
                        Spacer(minLength: 0)
                    }
                    HStack(spacing: 6) {
                        Spacer(minLength: 0)
                        efficiency(e)
                    }
                }
            }
            .font(theme.font(10)).monospacedDigit().lineLimit(1)
        }
    }

    @ViewBuilder
    private func commitCounts(_ c: DevCounts) -> some View {
        Text(theme.name(T.t("dev.commits"))).foregroundStyle(theme.dim)
        Text("\(c.commits7.formatted())/\(c.commits30.formatted())").foregroundStyle(theme.fg)
            .help(T.t("dev.commitsHelp"))
    }

    @ViewBuilder
    private func efficiency(_ e: Efficiency) -> some View {
        if e.roi != nil || e.costPerPR != nil || e.tokensPerPR != nil {
            Text(theme.name(T.t("dev.window", "\(e.days)"))).foregroundStyle(theme.dim)
                .help(T.t("dev.windowHelp", "\(e.days)"))
        }
        if let r = e.roi {
            Text(theme.name(T.t("dev.roi", String(format: r >= 10 ? "%.0f" : "%.1f", r)))).foregroundStyle(theme.fg).fontWeight(.semibold)
        }
        if let p = e.costPerPR { Text(theme.name(T.t("dev.perPR", e.money(p, store: store)))).foregroundStyle(theme.dim) }
        if let tp = e.tokensPerPR { Text(theme.name(T.t("dev.tokPerPR", Fmt.compact(tp)))).foregroundStyle(theme.dim) }
    }

    /// Korean mode uses the Korean sentence. English mode uses the English sentence. Zeros are not
    /// filled in when the file has no Korea sample.
    private var koreaPending: String {
        guard let korea = dev.rankTable?.korea else { return T.t("dev.rankKoreaPendingEmpty") }
        let world = dev.rankTable?.worldAuthors ?? 0
        return T.t("dev.rankKoreaPending",
                   "\(korea.authors)",
                   "\(korea.lookedUp)",
                   "\(world)",
                   "\(PRRankTable.coveragePercent(korea.coverage))")
    }

    /// Public count, or public plus private when that menu item is on. Nil hides the line.
    private func rankHit(_ counts: DevCounts) -> PRRankTable.Line? {
        guard let table = dev.rankTable, let input = counts.rankCount(includePrivate: prefs.includePrivatePRs) else { return nil }
        if prefs.rankBasis == "korea" {
            guard let korea = table.korea, korea.ready, let shares = korea.shares, let marks = korea.milestones else { return nil }
            return table.line(publicCount: input.count, shareRows: shares, markRows: marks)
        }
        return table.line(publicCount: input.count)
    }

    private func rankTitle(_ line: PRRankTable.Line) -> String {
        let base: String
        switch line.label {
        case .percent(let text): base = T.t("dev.rank", text)
        case .aroundOne: base = T.t("dev.rankAround")
        case .withinOne: base = T.t("dev.rankWithin")
        }
        guard prefs.includePrivatePRs, let counts = dev.counts,
              let input = counts.rankCount(includePrivate: true) else { return base }
        if input.privateIncluded { return base }
        if input.privateMissing { return T.t("dev.rankPrivateUnknown", base) }
        return base
    }

    private var privateRankIncluded: Bool {
        guard prefs.includePrivatePRs, let counts = dev.counts,
              let input = counts.rankCount(includePrivate: true) else { return false }
        return input.privateIncluded
    }

    private var rankHelp: String {
        let period = dev.rankTable?.period ?? dev.rankTable?.builtAt ?? ""
        let base = T.t("dev.rankHelp", period)
        let source = dev.rankTable?.source ?? ""
        var text = base
        if prefs.rankBasis == "korea" { text += " " + T.t("dev.rankKoreaBasis", "\(dev.rankTable?.korea?.authors ?? 0)") }
        if prefs.includePrivatePRs { text += " " + T.t("dev.rankPrivateHelp") }
        return text + " " + source
    }

    /// Pastel lime on a dark panel. A deeper lime when the theme's ink is dark.
    private var rankColor: Color {
        let ns = NSColor(theme.fg).usingColorSpace(.sRGB)
        let light = RankAccent.foregroundIsLight(r: Double(ns?.redComponent ?? 1),
                                                 g: Double(ns?.greenComponent ?? 1),
                                                 b: Double(ns?.blueComponent ?? 1))
        let c = RankAccent.components(foregroundIsLight: light)
        return Color(red: c.r, green: c.g, blue: c.b)
    }
}

/// Elite keeps a thin outline. The outline shimmers on the same two periods as before.
/// The fill, the halo, and the gold are gone so the chip stays quiet on Clean.
struct PlacementBadge: View {
    let label: String
    let elite: Bool
    let theme: Theme

    var body: some View {
        chip(at: nil)
    }

    private func chip(at date: Date?) -> some View {
        let shimmer = date.map { 0.5 + 0.5 * sin($0.timeIntervalSinceReferenceDate * 2 * .pi / 3.6 + 0.7) } ?? 0.35
        let title = Text(theme.name(label))
            .font(theme.font(9, .bold))
            .foregroundStyle(elite ? theme.fg : theme.dim)
            .padding(.horizontal, 6).padding(.vertical, 1)
            .fixedSize()
        return title
            .background {
                if elite {
                    Capsule()
                        .strokeBorder(theme.fg.opacity(0.35 + 0.45 * shimmer), lineWidth: 1)
                } else {
                    Capsule().strokeBorder(theme.fg.opacity(0.16), lineWidth: 1)
                }
            }
            .accessibilityLabel(label)
    }
}

struct DevStatsDetail: View {
    let e: Efficiency
    let store: UsageStore
    let dev: DevStatsService
    let theme: Theme
    var pinned = false

    var body: some View {
        let c = e.counts
        VStack(alignment: .leading, spacing: 6) {
            Text(theme.name("GitHub · \(c.login)")).font(theme.font(12, .bold)).foregroundStyle(theme.fg)
                .background(HoverTipAnchor(text: pinned ? T.t("dev.pinClose") : T.t("dev.pinOpen")))
            grid([( "", T.t("dev.colToday"), T.t("dev.col7"), T.t("dev.col30")),
                  (T.t("dev.prsMerged"), "\(c.mergedToday)", "\(c.merged7)", "\(c.merged30)"),
                  (T.t("dev.prsOpened"), "\(c.openedToday)", "\(c.opened7)", "\(c.opened30)"),
                  (T.t("dev.commitsGH"), "\(c.commitsToday)", "\(c.commits7)", "\(c.commits30)")])
            if let l7 = c.localCommits7, let l30 = c.localCommits30 {
                let roots = (c.localRoots?.isEmpty == false ? c.localRoots! : ["~/Projects", "~/Developer", "~/code", "~/src", "~/workspace"]).joined(separator: ", ")
                Text(theme.name(T.t("dev.localRoots", "\(c.localRepos ?? 0)", roots, "\(l7)", "\(l30)")))
                    .font(theme.font(9)).foregroundStyle(theme.dim).fixedSize(horizontal: false, vertical: true)
            }
            weekly(T.t("dev.mergedWeek"), c.mergedWeeks)
            weekly(T.t("dev.commitsWeek"), c.commitWeeks)
            Divider()
            Text(theme.name(T.t("dev.efficiency", "\(e.days)"))).font(theme.font(10, .semibold)).foregroundStyle(theme.fg)
            line(T.t("dev.apiValue"), Fmt.amount(e.apiValue, "usd") + " · " + T.t("dev.tokensNote", Fmt.compact(Double(e.tokens))))
            line(T.t("dev.subsMonth"), e.spendText + (e.spendUSD.map { " ≈ " + Fmt.amount($0, "usd") } ?? ""))
            if let r = e.roi { line(T.t("dev.subROI"), T.t("dev.roiNote", String(format: "%.1fx", r), "\(e.days)")) }
            if let p = e.costPerPR { line(T.t("dev.costPR"), T.t("dev.costNote", e.money(p, store: store), "\(e.days)")) }
            if let v = e.valuePerPR { line(T.t("dev.apiPerPR"), Fmt.amount(v, "usd")) }
            if let t = e.tokensPerPR { line(T.t("dev.tokensPR"), Fmt.compact(t)) }
            Divider()
            Text(theme.name(placementLine(e.placement)))
                .font(theme.font(10, .semibold)).foregroundStyle(theme.fg)
            Text(theme.name(PRBenchmark.source))
                .font(theme.font(8)).foregroundStyle(theme.dim).fixedSize(horizontal: false, vertical: true)
            Text(theme.name(T.t("dev.notBoard", dev.fxDate.map { " (\($0))" } ?? "", Fmt.clock(c.fetchedAt, now: Date()))))
                .font(theme.font(8)).foregroundStyle(theme.dim).fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(width: 340)
    }

    private func line(_ k: String, _ v: String) -> some View {
        HStack(alignment: .top) {
            Text(theme.name(k)).foregroundStyle(theme.dim)
            Spacer(minLength: 6)
            Text(theme.name(v)).foregroundStyle(theme.fg).multilineTextAlignment(.trailing)
        }
        .font(theme.font(9)).monospacedDigit()
        .background(HoverTipAnchor(text: pinned ? lineDetail(k, v) : ""))
    }

    private func lineDetail(_ k: String, _ v: String) -> String {
        switch k {
        case T.t("dev.apiValue"): return T.t("dev.detailApi", v)
        case T.t("dev.subsMonth"): return T.t("dev.detailSubs", v)
        case T.t("dev.subROI"): return T.t("dev.detailROI", v)
        case T.t("dev.costPR"): return T.t("dev.detailCost", v)
        case T.t("dev.apiPerPR"): return T.t("dev.detailValue", v)
        case T.t("dev.tokensPR"): return T.t("dev.detailTokens", v)
        default: return "\(k): \(v)"
        }
    }

    private func grid(_ rows: [(String, String, String, String)]) -> some View {
        Grid(alignment: .trailing, horizontalSpacing: 10, verticalSpacing: 2) {
            ForEach(rows.indices, id: \.self) { i in
                let r = rows[i]
                GridRow {
                    Text(theme.name(r.0)).gridColumnAlignment(.leading).foregroundStyle(theme.dim)
                    Text(r.1); Text(r.2); Text(r.3)
                }
                .foregroundStyle(i == 0 ? theme.dim : theme.fg)
                .background(HoverTipAnchor(text: pinned && i > 0 ? gridDetail(r.0) : ""))
            }
        }
        .font(theme.font(9)).monospacedDigit()
    }

    private func gridDetail(_ name: String) -> String {
        switch name {
        case T.t("dev.prsMerged"): return T.t("dev.gridMerged")
        case T.t("dev.prsOpened"): return T.t("dev.gridOpened")
        case T.t("dev.commitsGH"): return T.t("dev.gridCommits")
        default: return name
        }
    }

    private func weekly(_ title: String, _ weeks: [Int]) -> some View {
        let maxV = max(1, weeks.max() ?? 1)
        return VStack(alignment: .leading, spacing: 2) {
            Text(theme.name(T.t("dev.weekOrder", title))).font(theme.font(8)).foregroundStyle(theme.dim)
            HStack(alignment: .bottom, spacing: 4) {
                ForEach(Array(weeks.reversed().enumerated()), id: \.offset) { _, v in
                    VStack(spacing: 1) {
                        Text("\(v)").font(theme.font(8)).foregroundStyle(theme.fg)
                        RoundedRectangle(cornerRadius: 2).fill(theme.fg.opacity(0.6))
                            .frame(width: 34, height: max(2, 22 * CGFloat(v) / CGFloat(maxV)))
                    }
                }
            }
        }
        .background(HoverTipAnchor(text: pinned ? T.t("dev.weekHelp", title) : ""))
    }
}


/// A shareable card for the month so far, saved as PNG and copied to the clipboard.
@MainActor
enum Receipt {
    static func text(_ e: Efficiency, store: UsageStore) -> String {
        let c = e.counts
        var t = """
        \(T.t("receipt.header", c.login))
        \(T.t("receipt.counts", "\(c.merged30)", "\(c.opened30)", "\(c.commits30)"))
        \(T.t("receipt.velocity", String(format: "%.1f", c.prsPerWeek), "\(Int(c.commitsPerWeek.rounded()))"))
        \(T.t("receipt.api", "\(e.days)", Fmt.amount(e.apiValue, "usd"), Fmt.compact(Double(e.tokens))))
        \(T.t("receipt.subs", e.spendText))
        """
        if let r = e.roi { t += "\n" + T.t("receipt.roi", String(format: "%.1f", r)) }
        if let p = e.costPerPR { t += T.t("receipt.per", e.money(p, store: store)) }
        t += "\n" + T.t("receipt.bench", placementLine(e.placement))
        return t
    }

    static func save(store: UsageStore) {
        guard let e = Efficiency(store: store, dev: store.dev) else { return }
        let body = text(e, store: store)
        let card = VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(body.split(separator: "\n").enumerated()), id: \.offset) { i, l in
                Text(String(l)).font(.system(size: i == 0 ? 15 : 12, weight: i == 0 ? .bold : .regular, design: .monospaced))
            }
        }
        .foregroundStyle(Color.green)
        .padding(20)
        .background(Color.black)
        let r = ImageRenderer(content: card)
        r.scale = 2
        guard let img = r.nsImage, let tiff = img.tiffRepresentation,
              let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else { return }
        let f = DateFormatter(); f.dateFormat = "yyyy-MM"
        let panel = NSSavePanel()
        panel.prompt = T.t("menu.githubSave")
        panel.nameFieldStringValue = "phosphor-\(f.string(from: Date())).png"
        panel.allowedContentTypes = [.png]
        guard Connect.run(panel) == .OK, let url = panel.url else { return }
        try? png.write(to: url, options: .atomic)
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects([img, body as NSString])
    }
}

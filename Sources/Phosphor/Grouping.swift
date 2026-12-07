import SwiftUI
import AppKit
import PhosphorCore

/// HUD rows as drawn: single providers, or one family (Google AI) as a group.
enum HUDSegment: Identifiable {
    case single(ProviderSnapshot)
    case group(ProviderFamily, [ProviderSnapshot])

    var id: String {
        switch self {
        case .single(let s): return s.id
        case .group(let f, _): return f.key
        }
    }

    /// One group per family, even when alphabetical order splits Gemini, Antigravity, and Vertex.
    /// A repeated provider id is drawn once.
    static func build(_ items: [ProviderSnapshot]) -> [HUDSegment] {
        let byID = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { _, latest in latest })
        return FamilyLayout.units(items.map(\.id)).compactMap { unit in
            switch unit {
            case .single(let id):
                return byID[id].map { .single($0) }
            case .family(let family, let ids):
                let members = ids.compactMap { byID[$0] }
                return members.isEmpty ? nil : .group(family, members)
            }
        }
    }
}

// MARK: - Drag to reorder

/// Where rows and grips are on screen, and what is being dragged. Frames are in window coordinates
/// (SwiftUI's global space, top-left origin), which the panel uses to tell a grip drag from a window drag.
@MainActor
final class ReorderModel: ObservableObject {
    static let shared = ReorderModel()
    var frames: [String: CGRect] = [:]
    var grips: [String: CGRect] = [:]
    @Published var dragging: String?
    @Published var offset: CGFloat = 0

    var scopes: [String: [String]] = [:]

    /// `point` is top-left window coordinates, the same space as `frame(in: .named("phosphor-hud"))`.
    func gripKey(at point: CGPoint) -> String? {
        grips.first { _, rect in rect.insetBy(dx: -8, dy: -6).contains(point) }?.key
    }

    func isGrip(_ p: CGPoint) -> Bool { gripKey(at: p) != nil }

    func finish(_ key: String, scope: [String], store: UsageStore) {
        defer { dragging = nil; offset = 0 }
        guard let f = frames[key], scope.count > 1 else { return }
        let others = scope.filter { $0 != key }
        let mids = others.compactMap { frames[$0]?.midY }.map(Double.init)
        guard mids.count == others.count else { return }
        let index = RowOrdering.dropIndex(draggedMid: Double(f.midY + offset), otherMids: mids)
        let order = RowOrdering.moved(scope, key: key, to: index)
        if order != scope { store.saveOrder(scope: order) }
    }
}

/// Makes a row (or group) draggable by a small grip in the left margin.
struct Reorderable: ViewModifier {
    let key: String
    let scope: [String]
    let store: UsageStore
    let theme: Theme
    @ObservedObject var model = ReorderModel.shared
    @StateObject private var hover = HoverFlag()

    func body(content: Content) -> some View {
        let active = model.dragging == key
        // The grip stays clickable everywhere but only shows on hover, so the HUD reads clean.
        let gripOpacity = active ? 0.9 : (hover.on && model.dragging == nil ? 0.45 : 0)
        content
            .onHover { hover.on = $0 }
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("phosphor-hud")) } action: { model.frames[key] = $0 }
            .overlay(alignment: .topLeading) {
                Image(systemName: "line.3.horizontal")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(theme.dim.opacity(gripOpacity))
                    .frame(width: 18, height: 18)
                    .contentShape(Rectangle())
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("phosphor-hud")) } action: { rect in
                        model.grips[key] = rect
                        model.scopes[key] = scope
                    }
                    .onDisappear {
                        model.grips[key] = nil
                        model.scopes[key] = nil
                    }
                    .help(T.t("row.drag"))
            }
            .onAppear { model.scopes[key] = scope }
            .offset(y: active ? model.offset : 0)
            .zIndex(active ? 1 : 0)
            .shadow(color: .black.opacity(active ? 0.5 : 0), radius: 6)
    }
}

final class HoverFlag: ObservableObject { @Published var on = false }

extension View {
    func reorderable(_ key: String, scope: [String], store: UsageStore, theme: Theme) -> some View {
        modifier(Reorderable(key: key, scope: scope, store: store, theme: theme))
    }
}

// MARK: - Google AI group

struct FamilyGroupView: View {
    let family: ProviderFamily
    let members: [ProviderSnapshot]
    let theme: Theme
    let compact: Bool
    let now: Date
    let labelWidth: CGFloat
    @ObservedObject var store: UsageStore
    @ObservedObject var prefs = Prefs.shared
    @StateObject private var hover = HoverState()

    private var collapsed: Bool { prefs.collapsedGroups.contains(family.id) }
    private var account: AccountInfo? { store.accounts[family.billingProvider] }

    var body: some View {
        if prefs.simpleView {
            VStack(alignment: .leading, spacing: 3) {
                memberRows
            }
        } else {
            detailed
        }
    }

    private var detailed: some View {
        VStack(alignment: .leading, spacing: compact ? 5 : 8) {
            header
            if collapsed {
                Text(theme.name(members.map(summary).joined(separator: " · ")))
                    .font(theme.font(9)).foregroundStyle(theme.dim).lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                memberRows
                    .padding(.leading, 12)
                    .overlay(alignment: .leading) {
                        Rectangle().fill(theme.dim.opacity(0.25)).frame(width: 1)
                    }
            }
        }
    }

    private var memberRows: some View {
        let scope = members.map(\.id)
        return ForEach(members) { s in
            ProviderRow(snap: s, theme: theme, compact: compact, now: now, labelWidth: labelWidth,
                        connect: connectAction(s, store: store),
                        note: store.connectNotes[s.id], account: store.accounts[s.id],
                        health: store.status.health[s.id], logged: nil,
                        logSnapshot: store.logs.snapshot)
                .reorderable(s.id, scope: scope, store: store, theme: theme)
        }
    }

    private var header: some View {
        HStack(spacing: 6) {
            Button {
                if collapsed { prefs.collapsedGroups.remove(family.id) } else { prefs.collapsedGroups.insert(family.id) }
            } label: {
                Image(systemName: collapsed ? "chevron.right" : "chevron.down")
                    .font(.system(size: 9, weight: .bold)).foregroundStyle(theme.dim)
                    .frame(width: 12, height: 14).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(collapsed ? T.t("group.expand", family.name) : T.t("group.collapse", family.name))
            Text(theme.name(family.name)).font(theme.font(compact ? 11 : 13, .bold)).foregroundStyle(theme.fg)
            if let plan = account?.plan {
                Text(theme.name(plan)).font(theme.font(10)).foregroundStyle(theme.dim).lineLimit(1)
            }
            Spacer(minLength: 4)
            if let a = account, let p = a.monthlyPrice {
                Text(Fmt.money(p, a.currency) + theme.name(T.t("hud.perMonth"))).font(theme.font(10, .semibold)).monospacedDigit()
                    .foregroundStyle(theme.fg)
                    .help(family.id == "google" ? T.t("group.googleHelp", family.name) : T.t("group.sharedHelp", family.name))
            }
        }
        .contentShape(Rectangle())
        .onHover { hover.hover($0) }
        .popover(isPresented: hover.presented, arrowEdge: .leading) {
            ExplainCard(lines: DetailFacts.group(family, members: members, account: account), theme: theme) {
                hover.cardHover($0)
            }
            .environment(\.colorScheme, .dark)
            .presentationBackground(Color(white: 0.11))
        }
    }

    private func summary(_ s: ProviderSnapshot) -> String {
        let short = s.info.name.replacingOccurrences(of: " (gcloud)", with: "")
        if let w = s.gauges.max(by: { $0.usedPercent < $1.usedPercent }) { return "\(short) \(Int(w.usedPercent.rounded()))%" }
        if let w = s.windows.first, let t = w.amountText { return "\(short) \(t)" }
        return "\(short) –"
    }
}

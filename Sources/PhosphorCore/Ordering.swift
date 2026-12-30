import Foundation

/// How a row is billed, so a group can keep subscription and API labels apart.
/// Which explanation a hover card uses for a window label. Nil means the label is shown as written.
public enum DetailMeaning {
    public static func windowKey(label: String) -> String? {
        switch label {
        case "5H": return "detail.window5h"
        case "7D": return "detail.window7d"
        case "14D": return "detail.window14d"
        case "30D": return "detail.window30d"
        case "TODAY": return "detail.windowToday"
        case "RENEW": return "detail.windowRenew"
        case "LIVE": return "detail.windowLive"
        case "ALLOW": return "detail.windowAllow"
        default: return nil
        }
    }
}

public enum BillingLabel {
    /// `subscription` or `api`. Nil for a product that is the only row of its company.
    public static func kind(of id: String) -> String? {
        let base = String(id.split(separator: "@").first ?? Substring(id))
        switch base {
        case "claude", "codex": return "subscription"
        case "openai-api", "anthropic-api", "gemini-api": return "api"
        default: return nil
        }
    }
}

/// Providers sold or metered by the same company, drawn as one group in the HUD.
/// The plan and monthly price belong to the group (one subscription), read from `billingProvider`.
public struct ProviderFamily: Sendable, Hashable {
    public let id: String
    public let name: String
    /// The row whose billing-screens.json entry holds the family's subscription (counted once).
    public let billingProvider: String
    /// Members in their default order.
    public let members: [String]
    public var key: String { "group:\(id)" }
}

public enum ProviderFamilies {
    public static let google = ProviderFamily(
        id: "google", name: "Google AI", billingProvider: "antigravity",
        members: ["antigravity", "gemini", "gemini-app", "google-ai-credits", "gemini-api", "vertex"])
    /// ChatGPT subscription and Codex are the same row (`codex`). The API bill sits beside it.
    public static let openai = ProviderFamily(
        id: "openai", name: "OpenAI", billingProvider: "codex",
        members: ["codex", "openai-api"])
    /// Claude subscription and Claude Code are the same row (`claude`). The API bill sits beside it.
    public static let anthropic = ProviderFamily(
        id: "anthropic", name: "Claude", billingProvider: "claude",
        members: ["claude", "anthropic-api"])

    public static let all = [google, openai, anthropic]

    /// The family of a row id ("gemini", or a profile id like "gemini@work").
    public static func family(of id: String) -> ProviderFamily? {
        let base = String(id.split(separator: "@").first ?? Substring(id))
        return all.first { $0.members.contains(base) }
    }
}

/// One pass over row ids. A family is a single unit even when alphabetical order
/// separates its members, and a repeated id is kept once.
public enum FamilyLayout {
    public enum Unit: Equatable, Sendable {
        case single(String)
        case family(ProviderFamily, [String])
    }

    public static func units(_ ids: [String]) -> [Unit] {
        var seen = Set<String>()
        var members: [String: [String]] = [:]
        var order: [String] = []
        for id in ids {
            guard seen.insert(id).inserted else { continue }
            let key = ProviderFamilies.family(of: id)?.key ?? id
            if members[key] == nil { order.append(key) }
            members[key, default: []].append(id)
        }
        return order.map { key in
            let rows = members[key] ?? []
            if let family = ProviderFamilies.all.first(where: { $0.key == key }), rows.count > 1 {
                return .family(family, rows)
            }
            return .single(rows[0])
        }
    }
}

/// How many legend chips fit on `maxLines` at `maxWidth`. The rest is an overflow count.
public enum LegendRows {
    public static func pack(widths: [CGFloat], maxWidth: CGFloat, maxLines: Int = 2,
                            spacing: CGFloat = 4, overflowWidth: CGFloat = 28) -> (shown: Int, overflow: Int) {
        guard !widths.isEmpty, maxWidth > 0, maxLines > 0 else { return (0, widths.count) }
        func lines(for count: Int, reserveOverflow: Bool) -> Int {
            var line = 1
            var x: CGFloat = 0
            let limit = maxWidth - (reserveOverflow ? overflowWidth + spacing : 0)
            for width in widths.prefix(count) {
                let next = x == 0 ? width : x + spacing + width
                if next > maxWidth, x > 0 {
                    line += 1
                    x = width
                } else {
                    x = next
                }
                if line == maxLines, x > limit, reserveOverflow { return maxLines + 1 }
            }
            return line
        }
        if lines(for: widths.count, reserveOverflow: false) <= maxLines {
            return (widths.count, 0)
        }
        var fit = 0
        for count in 1...widths.count {
            if lines(for: count, reserveOverflow: true) <= maxLines { fit = count }
            else { break }
        }
        return (fit, widths.count - fit)
    }
}

/// Row order in the HUD: top-level units (a single row, or a whole family group) and, inside a group,
/// its members. A custom order (from dragging rows) wins; anything not in it keeps the default order
/// after the ones that are.
public enum RowOrdering {
    public static func unitKey(_ id: String) -> String { ProviderFamilies.family(of: id)?.key ?? id }

    /// A family's rank is its best member. Members present in `tiers` share that rank, so the group is not split.
    public static func unitTier(_ id: String, tiers: [String: Int]) -> Int {
        guard let family = ProviderFamilies.family(of: id) else { return tiers[id] ?? Tier.unused.rawValue }
        let present = family.members.compactMap { tiers[$0] }
        return present.min() ?? tiers[id] ?? Tier.unused.rawValue
    }

    /// Lower is earlier: readable usage, then a plan with no usage, then a row that needs connecting.
    public enum Tier: Int, Sendable {
        case usage = 0
        case plan = 1
        case needsConnecting = 2
        case unused = 3
    }

    /// Subscription rows such as Perplexity, Suno, and Replit are plan-only once a plan is saved. A row with no install, login, or past connection is unused.
    public static func tier(base: String, connected: Bool, readableUsage: Bool, hasPlan: Bool, evidence: Bool) -> Tier {
        if readableUsage { return .usage }
        if hasPlan { return .plan }
        if evidence || connected { return .needsConnecting }
        return .unused
    }

    public static func sort(_ ids: [String], defaultOrder: [String], custom: [String],
                            name: (String) -> String = { $0 },
                            tier: (String) -> Int = { _ in 0 }) -> [String] {
        func idx(_ list: [String], _ k: String) -> Int { list.firstIndex(of: k) ?? Int.max }
        func base(_ id: String) -> String { String(id.split(separator: "@").first ?? Substring(id)) }
        func memberDefault(_ id: String) -> Int { ProviderFamilies.family(of: id).map { idx($0.members, base(id)) } ?? 0 }
        func unitTier(_ id: String) -> Int {
            let key = unitKey(id)
            return ids.filter { unitKey($0) == key }.map(tier).min() ?? tier(id)
        }
        func unitName(_ id: String) -> String {
            let key = unitKey(id)
            if let family = ProviderFamilies.all.first(where: { $0.key == key }) { return family.name }
            return name(id)
        }
        _ = defaultOrder
        if custom.isEmpty {
            return ids.sorted { a, b in
                let ta = unitTier(a), tb = unitTier(b)
                if ta != tb { return ta < tb }
                let ua = unitKey(a), ub = unitKey(b)
                if ua != ub {
                    let byName = unitName(a).localizedCaseInsensitiveCompare(unitName(b))
                    if byName != .orderedSame { return byName == .orderedAscending }
                    return ua < ub
                }
                let ma = memberDefault(a), mb = memberDefault(b)
                if ma != mb { return ma < mb }
                let byName = name(a).localizedCaseInsensitiveCompare(name(b))
                return byName != .orderedSame ? byName == .orderedAscending : a < b
            }
        }
        return ids.sorted { a, b in
            let ta = unitTier(a), tb = unitTier(b)
            if ta != tb { return ta < tb }
            let ua = unitKey(a), ub = unitKey(b)
            if ua != ub {
                func saved(_ id: String) -> Int {
                    let key = unitKey(id)
                    let direct = idx(custom, key)
                    if direct != Int.max { return direct }
                    return ids.filter { unitKey($0) == key }.map { idx(custom, $0) }.min() ?? Int.max
                }
                let ka = (saved(a), unitName(a)), kb = (saved(b), unitName(b))
                if ka.0 != kb.0 { return ka.0 < kb.0 }
                return ka.1 != kb.1 ? ka.1.localizedCaseInsensitiveCompare(kb.1) == .orderedAscending : ua < ub
            }
            let ma = (idx(custom, a), memberDefault(a)), mb = (idx(custom, b), memberDefault(b))
            if ma.0 != mb.0 { return ma.0 < mb.0 }
            if ma.1 != mb.1 { return ma.1 < mb.1 }
            return name(a) < name(b)
        }
    }

    /// Moves `key` within `keys` to `index` (clamped).
    public static func moved(_ keys: [String], key: String, to index: Int) -> [String] {
        var out = keys.filter { $0 != key }
        guard keys.contains(key) else { return keys }
        out.insert(key, at: max(0, min(index, out.count)))
        return out
    }

    /// Where a dragged item lands: the number of other items whose middle is above its new middle.
    public static func dropIndex(draggedMid: Double, otherMids: [Double]) -> Int {
        otherMids.filter { $0 < draggedMid }.count
    }

    /// Saves a scope's new order into the custom list, keeping other scopes' entries.
    public static func merge(custom: [String], scope newOrder: [String]) -> [String] {
        let s = Set(newOrder)
        return newOrder + custom.filter { !s.contains($0) }
    }
}

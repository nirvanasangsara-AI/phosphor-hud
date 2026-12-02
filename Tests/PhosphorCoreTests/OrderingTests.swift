import CoreGraphics
import Testing
@testable import PhosphorCore

@Suite struct OrderingTests {
    let defaults = ["claude", "codex", "antigravity", "grok", "grokbot", "copilot", "muse"]

    @Test func anUnorderedListIsAlphabeticalByDisplayName() {
        let ids = ["vertex", "claude", "gemini", "grok", "codex", "antigravity", "ollama", "gemini-app"]
        let names = ["vertex": "Vertex AI", "claude": "Claude Code", "gemini": "Gemini CLI",
                     "grok": "Grok CLI", "codex": "Codex", "antigravity": "Antigravity",
                     "ollama": "Ollama", "gemini-app": "Gemini app"]
        let out = RowOrdering.sort(ids, defaultOrder: defaults, custom: [], name: { names[$0] ?? $0 })
        #expect(out == ["claude", "antigravity", "gemini", "gemini-app", "vertex", "grok", "ollama", "codex"])
    }

    @Test func customOrderMovesWholeGroupAndMembers() {
        let ids = ["claude", "codex", "antigravity", "gemini", "grok"]
        let custom = ["group:google", "grok", "claude", "codex", "gemini", "antigravity"]
        #expect(RowOrdering.sort(ids, defaultOrder: defaults, custom: custom)
                == ["gemini", "antigravity", "grok", "claude", "codex"])
    }

    @Test func newProvidersGoAfterCustomOnes() {
        let out = RowOrdering.sort(["claude", "muse", "codex"], defaultOrder: defaults, custom: ["codex", "claude"])
        #expect(out == ["codex", "claude", "muse"])
    }

    @Test func moveDropAndMerge() {
        #expect(RowOrdering.moved(["a", "b", "c"], key: "a", to: 2) == ["b", "c", "a"])
        #expect(RowOrdering.dropIndex(draggedMid: 55, otherMids: [10, 40, 80]) == 2)
        #expect(RowOrdering.merge(custom: ["x", "a", "b"], scope: ["b", "a"]) == ["b", "a", "x"])
    }

    @Test func googleAIIsOneGroupEvenWhenNamesAreApart() {
        let ids = ["claude", "gemini", "codex", "antigravity", "gemini", "vertex"]
        let units = FamilyLayout.units(ids)
        let families = units.compactMap { unit -> [String]? in
            if case .family(let family, let members) = unit, family.id == "google" { return members }
            return nil
        }
        #expect(families == [["gemini", "antigravity", "vertex"]])
    }

    @Test func legendStopsAtTwoLines() {
        let widths = Array(repeating: CGFloat(70), count: 12)
        let pack = LegendRows.pack(widths: widths, maxWidth: 330, maxLines: 2, spacing: 4, overflowWidth: 28)
        #expect(pack.shown < 12)
        #expect(pack.shown + pack.overflow == 12)
        #expect(pack.shown >= 4)
    }

    @Test func familyLookup() {
        #expect(ProviderFamilies.family(of: "gemini-api")?.id == "google")
        #expect(ProviderFamilies.family(of: "openai-api")?.id == "openai")
        #expect(ProviderFamilies.family(of: "anthropic-api")?.id == "anthropic")
        #expect(ProviderFamilies.family(of: "deepseek") == nil)
        #expect(ProviderFamilies.family(of: "openrouter") == nil)
        #expect(RowOrdering.unitKey("vertex") == "group:google")
        #expect(BillingLabel.kind(of: "codex") == "subscription")
        #expect(BillingLabel.kind(of: "openai-api") == "api")
    }

    @Test func apiRowJoinsItsCompanyAndALoneRowStaysSingle() {
        let units = FamilyLayout.units(["claude", "codex", "openai-api", "deepseek", "anthropic-api"])
        let openai = units.compactMap { unit -> [String]? in
            if case .family(let family, let members) = unit, family.id == "openai" { return members }
            return nil
        }
        #expect(openai == [["codex", "openai-api"]])
        let claude = units.compactMap { unit -> [String]? in
            if case .family(let family, let members) = unit, family.id == "anthropic" { return members }
            return nil
        }
        #expect(claude == [["claude", "anthropic-api"]])
        let singles = units.compactMap { unit -> String? in
            if case .single(let id) = unit { return id }
            return nil
        }
        #expect(singles == ["deepseek"])
        let tiered = RowOrdering.sort(["suno", "codex", "openai-api", "deepseek"], defaultOrder: [], custom: ["deepseek", "suno", "codex"],
                                      name: { $0 }, tier: { id in
            switch id {
            case "codex": return RowOrdering.Tier.usage.rawValue
            case "suno": return RowOrdering.Tier.plan.rawValue
            default: return RowOrdering.Tier.needsConnecting.rawValue
            }
        })
        #expect(tiered == ["codex", "openai-api", "suno", "deepseek"])
        #expect(RowOrdering.tier(base: "suno", connected: true, readableUsage: false, hasPlan: true, evidence: true) == .plan)
        #expect(RowOrdering.tier(base: "higgsfield", connected: false, readableUsage: false, hasPlan: false, evidence: false) == .unused)
        let tiers = ["gemini-api": RowOrdering.Tier.needsConnecting.rawValue,
                     "gemini": RowOrdering.Tier.unused.rawValue,
                     "antigravity": RowOrdering.Tier.unused.rawValue]
        #expect(RowOrdering.unitTier("gemini", tiers: tiers) == RowOrdering.Tier.needsConnecting.rawValue)
        #expect(RowOrdering.unitTier("antigravity", tiers: tiers) == RowOrdering.Tier.needsConnecting.rawValue)
        #expect(RowOrdering.unitTier("deepseek", tiers: ["deepseek": RowOrdering.Tier.unused.rawValue]) == RowOrdering.Tier.unused.rawValue)
        #expect(DetailMeaning.windowKey(label: "5H") == "detail.window5h")
        #expect(DetailMeaning.windowKey(label: "7D") == "detail.window7d")
        #expect(DetailMeaning.windowKey(label: "TODAY") == "detail.windowToday")
        #expect(DetailMeaning.windowKey(label: "CHAT") == nil)
        #expect(FamilyLayout.units(["codex"]).compactMap { if case .single(let id) = $0 { return id } else { return nil } } == ["codex"])
    }
}

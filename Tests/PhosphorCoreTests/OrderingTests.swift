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
        #expect(out == ["antigravity", "claude", "codex", "gemini-app", "gemini", "grok", "ollama", "vertex"])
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
        #expect(ProviderFamilies.family(of: "codex") == nil)
        #expect(RowOrdering.unitKey("vertex") == "group:google")
    }
}

import Testing
import Foundation
@testable import PhosphorCore

struct FakeProbe: FileProbe {
    var files: Set<String> = []
    var executables: Set<String> = []
    var regularFiles: Set<String> = []
    var children: [String: [String]] = [:]
    func exists(_ p: String) -> Bool { files.contains(p) || executables.contains(p) || regularFiles.contains(p) }
    func isExecutable(_ p: String) -> Bool { executables.contains(p) }
    func fileExists(_ p: String) -> Bool { regularFiles.contains(p) }
    func childNames(_ directory: String) -> [String] { children[directory] ?? [] }
}

@Suite struct CatalogTests {
    @Test func idsAreUniqueAndLowercase() {
        let ids = ProviderCatalog.all.map(\.id)
        #expect(Set(ids).count == ids.count)
        #expect(ids.allSatisfy { $0 == $0.lowercased() })
        #expect(ProviderCatalog.all.count >= 25)
    }

    @Test func replitIsATypedSubscriptionWithNoKey() {
        let spec = ProviderCatalog.spec("replit")
        #expect(spec?.name == "Replit")
        #expect(spec?.category == .subscription)
        #expect(spec?.sources == [.billingScreen])
        #expect(spec?.apiKeyEnv == nil)
        #expect(spec?.billingURL == "https://replit.com/settings/usage")
        #expect(spec?.secondaryURL == "https://replit.com/settings/billing")
        #expect(ServiceBalances.allowanceNote(id: "replit", plan: "Core") == "replit allowance core")
        #expect(ServiceBalances.allowanceNote(id: "replit", plan: "Pro Annual") == "replit allowance pro")
        #expect(ServiceBalances.allowanceNote(id: "replit", plan: "") == "replit allowance")
        #expect(ServiceBalances.allowanceNote(id: "suno", plan: "Pro") == nil)
        let reading = ServiceBalances.subscription(plan: "Core", renewal: "2026-12-01")
        #expect(reading.windows.contains { $0.note == "live numbers unavailable" })
        #expect(reading.windows.allSatisfy { ($0.used ?? 0) == 0 })
        #expect(!reading.windows.contains { $0.kind == "balance" })
        #expect(L10n.text("sub.replitAllowanceCore", language: .english).contains("Not a live balance"))
        #expect(L10n.text("sub.replitAllowanceCore", language: .korean).contains("실시간 잔액이 아닙니다"))
        #expect(L10n.text("menu.replitPlanHint", language: .english) == "Core, Pro")
    }

    @Test func coversRequestedProviders() {
        for id in ["cursor", "gemini", "openai-api", "anthropic-api", "openrouter", "devin",
                   "elevenlabs", "manus", "deepseek", "heygen", "liveavatar", "higgsfield", "perplexity", "suno", "replit",
                   "windsurf", "cline", "roo",
                   "aider", "kiro", "warp", "amp", "jetbrains", "ollama",
                   "gemini-app", "google-ai-credits", "gemini-api", "vertex"] {
            #expect(ProviderCatalog.spec(id) != nil, "missing \(id)")
        }
    }

    @Test func googleSurfacesAreSeparateAndLabelled() {
        let names = ["antigravity", "gemini", "gemini-app", "google-ai-credits", "gemini-api", "vertex"]
            .compactMap { ProviderCatalog.spec($0)?.name }
        #expect(Set(names).count == 6)
        #expect(ProviderCatalog.spec("gemini-app")?.screenOnly == true)
        #expect(ProviderCatalog.spec("gemini")?.name == "Gemini CLI")
    }

    @Test func apiProvidersNameAKeyVariable() {
        for s in ProviderCatalog.all where s.sources.contains(.apiKey) {
            #expect(s.apiKeyEnv != nil, "\(s.id) needs apiKeyEnv")
        }
    }

    @Test func detectsBinaryAppAndPath() {
        let probe = FakeProbe(files: ["/Applications/Cursor.app", "/Users/t/.kiro"],
                              executables: ["/opt/homebrew/bin/ollama"])
        let d = Detector(home: "/Users/t", environmentPath: "/usr/bin", probe: probe)
        let found = d.detected()
        #expect(found["cursor"] == "app Cursor.app")
        #expect(found["kiro"] == "~/.kiro")
        #expect(found["ollama"] == "bin ollama")
        #expect(found["windsurf"] == nil)
        #expect(found["openrouter"] == nil)   // key-only providers are never "installed"
    }

    @Test func geminiSettingsAndDevinAppAreInstallEvidence() {
        let probe = FakeProbe(
            files: ["/Applications/Devin.app", "/Applications/Muse.app",
                    "/Users/t/Library/Application Support/Devin"],
            regularFiles: ["/Users/t/.gemini/settings.json"])
        let d = Detector(home: "/Users/t", environmentPath: "/usr/bin", probe: probe)
        #expect(d.detected()["gemini"] == "~/.gemini/settings.json")
        #expect(d.useEvidence()["gemini"] == "~/.gemini/settings.json")
        #expect(d.detected()["devin"] == "app Devin.app")
        #expect(d.detected()["muse"] == nil)
    }

    @Test func useEvidenceIgnoresInstallAndBareConfigFolders() {
        let probe = FakeProbe(
            files: ["/Users/t/.factory", "/Users/t/Library/Application Support/JetBrains",
                    "/Applications/IntelliJ IDEA.app", "/Users/t/.config/amp"],
            executables: ["/opt/homebrew/bin/amp", "/opt/homebrew/bin/droid"],
            regularFiles: ["/Users/t/.grok/auth.json", "/Users/t/.aider.conf.yml"],
            children: [
                "/Users/t/.factory": ["settings.json"],
                "/Users/t/.config/amp": ["auth.json"],
                "/Users/t/.gemini/tmp": ["session.json"],
                "/Users/t/.ollama/models": ["llama3"],
            ])
        let d = Detector(home: "/Users/t", environmentPath: "/usr/bin", probe: probe)
        let installed = d.detected()
        let used = d.useEvidence()
        #expect(installed["amp"] != nil)
        #expect(installed["jetbrains"] != nil)
        #expect(used["droid"] == nil)          // settings.json is config, not a login or a log
        #expect(used["jetbrains"] == nil)
        #expect(used["amp"] == "~/.config/amp")
        #expect(used["grok"] == "~/.grok/auth.json")
        #expect(used["aider"] == "~/.aider.conf.yml")
        #expect(used["gemini"] == "~/.gemini/tmp")
        #expect(used["ollama"] == "~/.ollama/models")
    }

    @Test func userChoiceWinsOverDetection() {
        let cat = ProviderCatalog.all
        let on = ProviderSelection.enabled(catalog: cat, detected: ["cursor", "ollama"],
                                           overrides: ["ollama": false, "warp": true])
        #expect(on.contains("cursor"))
        #expect(on.contains("warp"))
        #expect(!on.contains("ollama"))
        #expect(!on.contains("kiro"))
    }
}

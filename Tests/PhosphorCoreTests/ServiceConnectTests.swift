import Testing
@testable import PhosphorCore

@Suite struct ServiceConnectTests {
    @Test func keyPagesAreHttpsAndCliCommandsAreTheOfficialOnes() {
        guard case .apiKey(let devin, true) = ServiceConnect.kind(for: "devin") else {
            Issue.record("Devin"); return
        }
        #expect(devin == "https://app.devin.ai/settings/devin-api")
        guard case .apiKey(let heygen, true) = ServiceConnect.kind(for: "heygen") else {
            Issue.record("HeyGen"); return
        }
        #expect(heygen == "https://platform.heygen.com/api-keys")
        #expect(ServiceConnect.kind(for: "claude") == .cli(command: "claude auth login"))
        #expect(ServiceConnect.kind(for: "codex") == .cli(command: "codex login"))
        #expect(ServiceConnect.kind(for: "gemini") == .cli(command: "gemini"))
        #expect(ServiceConnect.kind(for: "grok") == .cli(command: "grok login"))
        #expect(ServiceConnect.kind(for: "muse") == .cli(command: "muse login"))
        #expect(ConnectCatalog.step(id: "opencode", binaryPresent: false) == nil)
        let missing = ConnectCatalog.step(id: "antigravity", binaryPresent: false)
        #expect(missing?.command == nil)
        #expect(missing?.installCommand == "brew install --cask antigravity-cli")
        #expect(missing?.page == "https://antigravity.google")
        #expect(ConnectCatalog.step(id: "antigravity", binaryPresent: true)?.command == "agy")
        #expect(ConnectCatalog.step(id: "antigravity", binaryPresent: true)?.installCommand == nil)
        #expect(ConnectCatalog.step(id: "claude", binaryPresent: false)?.command == nil)
        #expect(ConnectCatalog.step(id: "gemini", binaryPresent: true)?.command == "gemini")
        #expect(ConnectCatalog.step(id: "grok", binaryPresent: false)?.installCommand == nil)
        #expect(ServiceConnect.kind(for: "suno") == .subscription)
        #expect(ServiceConnect.kind(for: "perplexity") == .subscription)
        #expect(ServiceConnect.kind(for: "replit") == .subscription)
        #expect(!ServiceConnect.apiKeyIDs.contains("replit"))
        for id in ServiceConnect.apiKeyIDs {
            guard case .apiKey(let url, _) = ServiceConnect.kind(for: id) else {
                Issue.record("missing \(id)"); continue
            }
            #expect(url.hasPrefix("https://"))
            if id == "openai-api" {
                #expect(url == "https://platform.openai.com/settings/organization/admin-keys")
            }
            if id == "anthropic-api" {
                #expect(url == "https://console.anthropic.com/settings/admin-keys")
            }
        }
    }
}

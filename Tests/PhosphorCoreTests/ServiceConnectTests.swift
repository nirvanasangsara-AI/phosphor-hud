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
        #expect(ServiceConnect.kind(for: "suno") == .subscription)
        #expect(ServiceConnect.kind(for: "perplexity") == .subscription)
        for id in ServiceConnect.apiKeyIDs {
            guard case .apiKey(let url, _) = ServiceConnect.kind(for: id) else {
                Issue.record("missing \(id)"); continue
            }
            #expect(url.hasPrefix("https://"))
        }
    }
}

import Foundation

/// How an unconnected row starts a session. API-key pages are the official key screen.
/// `verified` is false when the docs do not name that exact page, so the app opens the
/// service home instead. CLI commands are the official login command, not a browser scrape.
public enum ServiceConnectKind: Equatable, Sendable {
    case apiKey(url: String, verified: Bool)
    case cli(command: String)
    case subscription
}

public enum ServiceConnect {
    public static func kind(for id: String) -> ServiceConnectKind? {
        switch id {
        case "devin":
            return .apiKey(url: "https://app.devin.ai/settings/devin-api", verified: true)
        case "elevenlabs":
            return .apiKey(url: "https://elevenlabs.io/app/settings/api-keys", verified: true)
        case "manus":
            return .apiKey(url: "https://manus.im/app#settings/developers", verified: true)
        case "deepseek":
            return .apiKey(url: "https://platform.deepseek.com/api_keys", verified: true)
        case "heygen":
            return .apiKey(url: "https://platform.heygen.com/api-keys", verified: true)
        case "liveavatar":
            return .apiKey(url: "https://app.liveavatar.com/developers", verified: true)
        case "higgsfield":
            return .apiKey(url: "https://open.higgsfield.ai", verified: true)
        case "openrouter":
            return .apiKey(url: "https://openrouter.ai/keys", verified: true)
        case "openai-api":
            return .apiKey(url: "https://platform.openai.com/api-keys", verified: true)
        case "anthropic-api":
            return .apiKey(url: "https://console.anthropic.com/settings/keys", verified: true)
        case "gemini-api":
            return .apiKey(url: "https://aistudio.google.com/apikey", verified: true)
        case "claude":
            return .cli(command: "claude auth login")
        case "codex":
            return .cli(command: "codex login")
        case "gemini":
            return .cli(command: "gemini")
        case "grok":
            return .cli(command: "grok login")
        case "antigravity":
            return .cli(command: "agy")
        case "copilot":
            return .cli(command: "gh auth login --hostname github.com --web --git-protocol https")
        case "muse":
            return .cli(command: "muse login")
        case "perplexity", "suno":
            return .subscription
        default:
            return nil
        }
    }

    public static var apiKeyIDs: [String] {
        ["devin", "elevenlabs", "manus", "deepseek", "heygen", "liveavatar", "higgsfield",
         "openrouter", "openai-api", "anthropic-api", "gemini-api"]
    }
}

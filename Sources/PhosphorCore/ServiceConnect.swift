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
            return .apiKey(url: "https://platform.openai.com/settings/organization/admin-keys", verified: true)
        case "anthropic-api":
            return .apiKey(url: "https://console.anthropic.com/settings/admin-keys", verified: true)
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
        case "perplexity", "suno", "replit":
            return .subscription
        default:
            return nil
        }
    }

    /// Plan and renewal are typed in. These rows have no API key and no live balance.
    public static var subscriptionIDs: Set<String> { ["perplexity", "suno", "replit"] }

    public static var apiKeyIDs: [String] {
        ["devin", "elevenlabs", "manus", "deepseek", "heygen", "liveavatar", "higgsfield",
         "openrouter", "openai-api", "anthropic-api", "gemini-api"]
    }
}

/// What a Connect click is allowed to do. Phosphor never runs an installer.
/// `command` is nil until the official CLI is already on the machine.
public struct ConnectStep: Equatable, Sendable {
    public var id: String
    /// Sign-in command, only when `binaryPresent` is true. Nil means do not open Terminal.
    public var command: String?
    /// Shown to the user. Never executed.
    public var installCommand: String?
    public var page: String?
    public var binary: String

    public init(id: String, command: String?, installCommand: String?, page: String?, binary: String) {
        self.id = id
        self.command = command
        self.installCommand = installCommand
        self.page = page
        self.binary = binary
    }
}

public enum ConnectCatalog {
    /// CLI flows Phosphor can start. OpenCode is intentionally absent: there is no official
    /// one-click login, so the row only shows whether `opencode` is installed.
    public static func step(id: String, binaryPresent: Bool) -> ConnectStep? {
        switch id {
        case "claude":
            return make(id, binaryPresent, "claude", "claude auth login",
                        "brew install --cask claude-code", "https://claude.com/download")
        case "codex":
            return make(id, binaryPresent, "codex", "codex login",
                        "brew install --cask codex", "https://developers.openai.com/codex/cli")
        case "gemini":
            return make(id, binaryPresent, "gemini", "gemini",
                        "npm install -g @google/gemini-cli", "https://github.com/google-gemini/gemini-cli")
        case "antigravity":
            return make(id, binaryPresent, "agy", "agy",
                        "brew install --cask antigravity-cli", "https://antigravity.google")
        case "grok":
            return make(id, binaryPresent, "grok", "grok login", nil, nil)
        case "copilot":
            return make(id, binaryPresent, "gh",
                        "gh auth login --hostname github.com --web --git-protocol https",
                        "brew install gh", "https://cli.github.com")
        case "muse":
            return make(id, binaryPresent, "muse", "muse login",
                        "curl -fsSL https://dev.meta.ai/install.sh | bash", "https://dev.meta.ai")
        default:
            return nil
        }
    }

    private static func make(_ id: String, _ present: Bool, _ binary: String, _ command: String,
                             _ install: String?, _ page: String?) -> ConnectStep {
        ConnectStep(id: id, command: present ? command : nil, installCommand: present ? nil : install,
                    page: page, binary: binary)
    }
}

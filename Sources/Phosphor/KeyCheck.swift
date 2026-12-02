import Foundation

/// One documented call to see whether a pasted key is accepted. The key and the
/// response body are not returned, logged, or drawn.
enum KeyCheck {
    static func validate(id: String, token: String) async -> String? {
        do {
            switch id {
            case "devin":
                _ = try await DevinClient.load(token: token)
            case "elevenlabs", "manus", "deepseek", "heygen", "liveavatar", "higgsfield":
                _ = try await KeyedBalanceClient.load(id: id, token: token)
            case "openrouter":
                try await probe(url: "https://openrouter.ai/api/v1/key", token: token, style: .bearer)
            case "openai-api":
                try await probe(url: "https://api.openai.com/v1/models", token: token, style: .bearer)
            case "anthropic-api":
                try await probe(url: "https://api.anthropic.com/v1/models", token: token, style: .anthropic)
            case "gemini-api":
                try await probe(url: "https://generativelanguage.googleapis.com/v1beta/models", token: token, style: .google)
            default:
                return nil
            }
            return nil
        } catch let error as ProviderError {
            if case .expired = error { return "The key was rejected." }
            return "Could not validate the key."
        } catch {
            return "Could not validate the key."
        }
    }

    private enum Style { case bearer, anthropic, google }

    private static func probe(url raw: String, token: String, style: Style) async throws {
        guard let url = URL(string: raw) else { throw ProviderError.parse("bad url") }
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        switch style {
        case .bearer:
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        case .anthropic:
            request.setValue(token, forHTTPHeaderField: "x-api-key")
            request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        case .google:
            request.setValue(token, forHTTPHeaderField: "x-goog-api-key")
        }
        let (_, response) = try await URLSession.shared.data(for: request)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        if code == 401 || code == 403 { throw ProviderError.expired("the key was rejected") }
        if !(200..<300).contains(code) { throw ProviderError.http(code) }
    }
}

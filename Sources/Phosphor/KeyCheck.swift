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
                try await adminCost(models: "https://api.openai.com/v1/models", token: token, style: .bearer) {
                    var c = URLComponents(string: "https://api.openai.com/v1/organization/costs")!
                    let start = Calendar.current.date(from: Calendar.current.dateComponents([.year, .month], from: Date())) ?? Date()
                    c.queryItems = [.init(name: "start_time", value: String(Int(start.timeIntervalSince1970))),
                                    .init(name: "bucket_width", value: "1d"), .init(name: "limit", value: "1")]
                    return c.url!
                }
            case "anthropic-api":
                try await adminCost(models: "https://api.anthropic.com/v1/models", token: token, style: .anthropic) {
                    var c = URLComponents(string: "https://api.anthropic.com/v1/organizations/cost_report")!
                    let start = Calendar.current.date(from: Calendar.current.dateComponents([.year, .month], from: Date())) ?? Date()
                    let iso = ISO8601DateFormatter()
                    c.queryItems = [.init(name: "starting_at", value: iso.string(from: start)),
                                    .init(name: "limit", value: "1")]
                    return c.url!
                }
            case "gemini-api":
                try await probe(url: "https://generativelanguage.googleapis.com/v1beta/models", token: token, style: .google)
            default:
                return nil
            }
            return nil
        } catch let error as ProviderError {
            if case .expired = error { return "The key was rejected." }
            if case .parse(let why) = error, why == "cost" { return "This key cannot read cost. Paste an admin key." }
            return "Could not validate the key."
        } catch {
            return "Could not validate the key."
        }
    }

    /// A normal key can list models and still be refused by the cost endpoint.
    private static func adminCost(models: String, token: String, style: Style, cost: () -> URL) async throws {
        try await probe(url: models, token: token, style: style)
        let code = try await status(url: cost(), token: token, style: style)
        if code == 401 || code == 403 { throw ProviderError.parse("cost") }
        if !(200..<300).contains(code) { throw ProviderError.http(code) }
    }

    private static func status(url: URL, token: String, style: Style) async throws -> Int {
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
        return (response as? HTTPURLResponse)?.statusCode ?? 0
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

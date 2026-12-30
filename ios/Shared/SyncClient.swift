import Darwin
import Foundation

struct DesktopEndpoint: Codable, Equatable {
    let host: String
    let port: UInt16

    init(host: String, port: UInt16) throws {
        let host = host.trimmingCharacters(in: .whitespacesAndNewlines)
        var address = in_addr()
        guard inet_pton(AF_INET, host, &address) == 1,
              (PhoneSyncProtocol.defaultPort..<(PhoneSyncProtocol.defaultPort + 10)).contains(port) else {
            throw SyncError.invalidAddress
        }
        self.host = host
        self.port = port
    }

    func url(path: String) throws -> URL {
        var components = URLComponents()
        components.scheme = "http"
        components.host = host
        components.port = Int(port)
        components.path = path
        guard let url = components.url else { throw SyncError.invalidAddress }
        return url
    }
}

struct PairingRequest {
    let endpoint: DesktopEndpoint
    let code: String

    init(endpoint: DesktopEndpoint, code: String) throws {
        guard code.utf8.count == 6, code.utf8.allSatisfy({ (48...57).contains($0) }) else {
            throw SyncError.invalidCode
        }
        self.endpoint = endpoint
        self.code = code
    }

    init(link: URL) throws {
        guard let components = URLComponents(url: link, resolvingAgainstBaseURL: false),
              components.scheme == "phosphor", components.host == "pair",
              components.user == nil, components.password == nil, components.port == nil,
              components.path.isEmpty, components.fragment == nil,
              let items = components.queryItems, items.count == 4,
              queryValue("v", in: items) == "1",
              let host = queryValue("host", in: items),
              let port = queryValue("port", in: items).flatMap(UInt16.init),
              let code = queryValue("code", in: items) else {
            throw SyncError.invalidLink
        }
        try self.init(endpoint: DesktopEndpoint(host: host, port: port), code: code)
    }
}

private func queryValue(_ name: String, in items: [URLQueryItem]) -> String? {
    items.first(where: { $0.name == name })?.value
}

struct DesktopPairing: Codable {
    let id: UUID
    let endpoint: DesktopEndpoint
    let token: String
}

enum SyncError: LocalizedError {
    case invalidAddress, invalidCode, invalidLink, rejectedCode, unauthorized, invalidResponse, unavailable, storage

    var errorDescription: String? {
        switch self {
        case .invalidAddress: "Enter the IPv4 address and port (47321–47330) shown in desktop Phosphor."
        case .invalidCode: "Enter the six-digit pairing code shown in desktop Phosphor."
        case .invalidLink: "This is not a Phosphor pairing QR code."
        case .rejectedCode: "The desktop rejected the code. Generate a new code and try again."
        case .unauthorized: "The desktop no longer recognizes this phone. Forget the desktop and pair again."
        case .invalidResponse: "The desktop sent an unsupported response."
        case .unavailable: "Could not reach desktop Phosphor. Check Phone sync, Local Network access, and your Wi-Fi."
        case .storage: "Could not access shared storage. Check that both targets are signed for the same App Group."
        }
    }
}

struct SyncClient {
    private let session: URLSession

    init(session: URLSession? = nil) {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForResource = 8
        config.timeoutIntervalForRequest = 4
        self.session = session ?? URLSession(configuration: config, delegate: NoRedirects(), delegateQueue: nil)
    }

    func pair(_ input: PairingRequest) async throws -> DesktopPairing {
        struct Code: Encodable { let code: String }
        struct Reply: Decodable { let token: String }

        var request = URLRequest(url: try input.endpoint.url(path: "/v1/pair"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(Code(code: input.code))
        let data = try await send(request, unauthorized: .rejectedCode)
        guard let reply = try? JSONDecoder().decode(Reply.self, from: data), !reply.token.isEmpty else {
            throw SyncError.invalidResponse
        }
        return DesktopPairing(id: UUID(), endpoint: input.endpoint, token: reply.token)
    }

    func snapshot(for pairing: DesktopPairing) async throws -> PhoneSnapshot {
        var request = URLRequest(url: try pairing.endpoint.url(path: "/v1/snapshot"))
        request.setValue("Bearer \(pairing.token)", forHTTPHeaderField: "Authorization")
        let data = try await send(request, unauthorized: .unauthorized)
        guard let snapshot = try? JSONDecoder().decode(PhoneSnapshot.self, from: data), snapshot.version == 1 else {
            throw SyncError.invalidResponse
        }
        return snapshot
    }

    private func send(_ request: URLRequest, unauthorized: SyncError) async throws -> Data {
        var request = request
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let result: (Data, URLResponse)
        do {
            result = try await session.data(for: request)
        } catch {
            throw SyncError.unavailable
        }
        guard let response = result.1 as? HTTPURLResponse else { throw SyncError.invalidResponse }
        if response.statusCode == 401 { throw unauthorized }
        guard response.statusCode == 200 else { throw SyncError.invalidResponse }
        return result.0
    }
}

private final class NoRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

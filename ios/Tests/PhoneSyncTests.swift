import XCTest
@testable import Phosphor

final class PhoneSyncTests: XCTestCase {
    func testBalanceWithoutTotalShowsAmountInsteadOfZeroPercent() throws {
        let window = try JSONDecoder().decode(PhoneWindow.self, from: Data(
            #"{"label":"BAL","kind":"balance","usedPercent":0,"amount":"$4.20 left","warns":false}"#.utf8
        ))
        XCTAssertEqual(window.usageText, "$4.20 left")
        XCTAssertNil(window.progress)
    }

    func testMeasuredBalanceAndZeroQuotaStillHaveProgress() {
        let balance = PhoneWindow(label: "BAL", usedPercent: 50, kind: "balance", amount: "$5 of $10 left")
        XCTAssertEqual(balance.progress, 0.5)
        XCTAssertNotEqual(balance.usageText, balance.amount)
        XCTAssertEqual(PhoneWindow(label: "5H", usedPercent: 0, kind: "quota").progress, 0)
    }

    func testDesktopLinkUsesAdvertisedPortAndPreservesLeadingZeros() throws {
        let link = try XCTUnwrap(URL(string: PhoneSyncProtocol.pairLink(host: "192.168.1.20", port: 47330, code: "004293")))
        let request = try PairingRequest(link: link)
        XCTAssertEqual(request.code, "004293")
        XCTAssertEqual(try request.endpoint.url(path: "/v1/pair").absoluteString, "http://192.168.1.20:47330/v1/pair")
    }

    func testInvalidPairingInputs() throws {
        for link in [
            "phosphor://other?v=1&host=192.168.1.20&port=47321&code=482913",
            "phosphor://pair?v=2&host=192.168.1.20&port=47321&code=482913",
            "phosphor://pair?v=1&host=example.org&port=47321&code=482913",
            "phosphor://pair?v=1&host=192.168.1.20&port=80&code=482913",
            "phosphor://pair?v=1&host=192.168.1.20&port=47321&code=12345",
        ] {
            XCTAssertThrowsError(try PairingRequest(link: XCTUnwrap(URL(string: link))))
        }
    }

    func testPairingAndBearerSnapshotAgainstDesktopProtocol() async throws {
        let endpoint = try DesktopEndpoint(host: "192.168.1.20", port: 47321)
        let source = PhoneSnapshot(generatedAt: "2026-11-28T12:00:00Z", hostName: "Studio",
                                   rows: [PhoneRow(id: "claude", name: "Claude Code", monogram: "C",
                                                  color: "#D97757", plan: "Max", status: "ok",
                                                  windows: [PhoneWindow(label: "5H", usedPercent: 62.5, kind: "quota")])])
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [DesktopURLProtocol.self]
        let client = SyncClient(session: URLSession(configuration: config))
        var desktop = SyncSession(code: "004293", codeUntil: 600)
        DesktopURLProtocol.handle = { request, body in
            PhoneSyncProtocol.handle(method: request.httpMethod ?? "", path: request.url?.path ?? "",
                                     authorization: request.value(forHTTPHeaderField: "Authorization"),
                                     body: body, now: 1, session: &desktop, snapshot: source.json(),
                                     issueToken: { "test-token" })
        }
        defer { DesktopURLProtocol.handle = nil }

        let input = try PairingRequest(endpoint: endpoint, code: "004293")
        let pairing = try await client.pair(input)
        let snapshot = try await client.snapshot(for: pairing)
        XCTAssertEqual(snapshot, source)
        do {
            _ = try await client.pair(input)
            XCTFail("The desktop must reject a reused code")
        } catch SyncError.rejectedCode {}
        do {
            let wrongPairing = DesktopPairing(id: pairing.id, endpoint: endpoint, token: "invalid")
            _ = try await client.snapshot(for: wrongPairing)
            XCTFail("The desktop must reject an invalid token")
        } catch SyncError.unauthorized {}
    }

    func testSharedStorePersistsSnapshotAndClearsOnForget() throws {
        let store = SyncStore()
        try store.forget()
        defer { try? store.forget() }
        let pairing = DesktopPairing(id: UUID(), endpoint: try DesktopEndpoint(host: "192.168.1.20", port: 47321),
                                     token: "test-token")
        let snapshot = PhoneSnapshot(generatedAt: "2026-11-28T12:00:00Z", hostName: "Studio", rows: [])

        try store.setPairing(pairing)
        try store.save(snapshot, for: pairing)
        XCTAssertEqual(try SyncStore().pairing()?.token, pairing.token)
        XCTAssertEqual(SyncStore().snapshot(for: pairing), snapshot)

        try store.forget()
        try store.save(snapshot, for: pairing)
        XCTAssertNil(try SyncStore().pairing())
        XCTAssertNil(SyncStore().snapshot(for: pairing))
    }
}

private final class DesktopURLProtocol: URLProtocol {
    static var handle: ((URLRequest, Data) -> (status: Int, json: Data))?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        var body = request.httpBody ?? Data()
        if let stream = request.httpBodyStream {
            stream.open()
            defer { stream.close() }
            var bytes = [UInt8](repeating: 0, count: 1024)
            while stream.hasBytesAvailable {
                let count = stream.read(&bytes, maxLength: bytes.count)
                if count <= 0 { break }
                body.append(contentsOf: bytes.prefix(count))
            }
        }
        guard let result = Self.handle?(request, body), let url = request.url,
              let response = HTTPURLResponse(url: url, statusCode: result.status, httpVersion: "HTTP/1.1",
                                             headerFields: ["Content-Type": "application/json"]) else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: result.json)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

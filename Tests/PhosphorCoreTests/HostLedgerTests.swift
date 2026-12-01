import Foundation
import Testing
@testable import PhosphorCore

@Suite struct HostLedgerTests {
    private func days(_ tokens: Int, cost: Double = 0) -> [String: [String: TokenUsage]] {
        ["2026-11-29": ["claude|opus": TokenUsage(input: tokens, loggedCost: cost)]]
    }

    private func peer(_ host: String, tokens: Int, updated: Date, cost: Double = 0) -> HostLedger {
        HostLedger(host: host, name: host, updatedAt: updated, days: days(tokens, cost: cost))
    }

    @Test func sameHostKeepsTheNewerFileAndThisMacReplacesItsOwnCopy() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let older = now.addingTimeInterval(-3600)
        let peers = [
            peer("mac-studio", tokens: 100, updated: older),
            peer("Mac-Studio.local", tokens: 5, updated: now),
            peer("macbook", tokens: 1000, updated: older),
        ]
        let merged = HostLedgers.combine(localDays: days(10), localHost: "macbook.local", peers: peers, now: now)
        let studio = merged["2026-11-29"]?["claude|opus"]
        #expect(studio?.input == 15)
        #expect(HostLedgers.hostID("Mac-Studio.local") == "mac-studio")
    }

    @Test func aStaleFileIsLeftOutAndDoesNotAddToALiveOne() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let fresh = peer("studio", tokens: 4, updated: now)
        let stale = peer("studio", tokens: 80, updated: now.addingTimeInterval(-50 * 86_400))
        let gone = peer("mini", tokens: 70, updated: now.addingTimeInterval(-50 * 86_400))
        let blank = HostLedger(host: "", name: "", updatedAt: now, days: days(9))
        let merged = HostLedgers.combine(localDays: days(1), localHost: "book", peers: [stale, fresh, gone, blank], now: now)
        #expect(merged["2026-11-29"]?["claude|opus"]?.input == 5)
    }

    @Test func twoMacsAddAndTheBreakdownNamesEachHost() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let peers = [
            peer("studio", tokens: 20, updated: now, cost: 2),
            peer("mini", tokens: 7, updated: now, cost: 0.5),
        ]
        var local = UsageLedger()
        local.days = days(3, cost: 0.16)
        let shares = HostLedgers.shares(local: local, localHost: "MacBook.local", peers: peers,
                                         dayKeys: ["2026-11-29"], prices: PriceTable(), now: now)
        #expect(shares.map(\.host).sorted() == ["macbook", "mini", "studio"])
        #expect(shares.first { $0.host == "macbook" }?.cost == 0.16)
        #expect(shares.map(\.tokens).reduce(0, +) == 30)

        let id = "46e0c8d5-afc2-4c1e-9b0a-111111111111"
        let named = HostLedgers.shares(local: local, localHost: id, localName: "Junseok's MacBook Pro",
                                       peers: [], dayKeys: ["2026-11-29"], prices: PriceTable(), now: now)
        #expect(named.first?.host == id)
        #expect(named.first?.name == "Junseok's MacBook Pro")
        #expect(HostLedgers.computerName(localized: "Studio", hostName: id) == "Studio")
        #expect(HostLedgers.computerName(localized: "  ", hostName: "Book.local") == "Book")

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("phosphor-ledgers-\(UUID().uuidString)")
        let snap = HostLedgers.snapshot(local, id: "mac-1", name: "MacBook", now: now)
        try HostLedgers.save(snap, directory: dir)
        let loaded = HostLedgers.load(directory: dir).ledgers
        #expect(loaded.count == 1)
        #expect(loaded[0].host == "mac-1")
        #expect(loaded[0].name == "MacBook")
        #expect(loaded[0].days["2026-11-29"]?["claude|opus"]?.input == 3)
        try? FileManager.default.removeItem(at: dir)

        let home = FileManager.default.temporaryDirectory.appendingPathComponent("phosphor-home-\(UUID().uuidString)")
        let support = home.appendingPathComponent("support")
        #expect(HostLedgers.directory(home: home, support: support, cloudExists: false) == support.appendingPathComponent("ledgers"))
        let cloud = HostLedgers.directory(home: home, support: support, cloudExists: true)
        #expect(cloud.path.hasSuffix("Library/Mobile Documents/com~apple~CloudDocs/Phosphor/ledgers"))
    }

    @Test func aRenameKeepsTheInstallationIDAndDoesNotDoubleCount() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let older = now.addingTimeInterval(-86_400)
        let support = FileManager.default.temporaryDirectory.appendingPathComponent("phosphor-id-\(UUID().uuidString)")
        let first = HostLedgers.installationID(in: support)
        let second = HostLedgers.installationID(in: support)
        #expect(first == second)
        #expect(!first.isEmpty)

        var ledger = UsageLedger()
        ledger.days = days(100)
        let before = HostLedgers.snapshot(ledger, id: first, name: "Mac mini", now: older)
        ledger.days = days(110)
        let after = HostLedgers.snapshot(ledger, id: first, name: "Mac Studio", now: now)
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("phosphor-rename-\(UUID().uuidString)")
        try HostLedgers.save(before, directory: dir)
        try HostLedgers.save(after, directory: dir)
        let loaded = HostLedgers.load(directory: dir).ledgers
        #expect(loaded.count == 1)
        #expect(loaded[0].name == "Mac Studio")
        let merged = HostLedgers.combine(localDays: days(110), localHost: first, peers: [before, after], now: now)
        #expect(merged["2026-11-29"]?["claude|opus"]?.input == 110)
        try? FileManager.default.removeItem(at: support)
    }

    @Test func aDatalessLedgerIsSkippedAndLaunchDoesNotWaitForIt() {
        let ready = URL(fileURLWithPath: "/tmp/ready.json")
        let stuck = URL(fileURLWithPath: "/tmp/icloud.json")
        #expect(HostLedgers.presence(isUbiquitous: false, isCurrent: false) == .ready)
        #expect(HostLedgers.presence(isUbiquitous: true, isCurrent: true) == .ready)
        #expect(HostLedgers.presence(isUbiquitous: true, isCurrent: false) == .dataless)
        let split = HostLedgers.plan([(ready, .ready), (stuck, .dataless)])
        #expect(split.read == [ready])
        #expect(split.download == [stuck])
        let waited = HostLedgers.deferOffCaller {
            Thread.sleep(forTimeInterval: 1)
        }
        #expect(waited < 0.5)
    }

    @Test @MainActor func quitDoesNotWaitOnALedgerRead() {
        let missing = FileManager.default.temporaryDirectory
            .appendingPathComponent("phosphor-missing-\(UUID().uuidString).json")
        let start = Date()
        #expect(HostLedgers.coordinatedData(at: missing) == nil)
        #expect(Date().timeIntervalSince(start) < 1)
    }
}

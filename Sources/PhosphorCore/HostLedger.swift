import Foundation
import SystemConfiguration

/// One Mac's usage days, small enough to drop in iCloud Drive. Scanner offsets stay on that Mac.
public struct HostLedger: Codable, Equatable, Sendable {
    public var version: Int
    public var host: String
    public var name: String
    public var updatedAt: Date
    /// day → "source|model" → usage. Same shape as `UsageLedger.days`.
    public var days: [String: [String: TokenUsage]]

    public init(version: Int = 1, host: String, name: String, updatedAt: Date, days: [String: [String: TokenUsage]]) {
        self.version = version
        self.host = host
        self.name = name
        self.updatedAt = updatedAt
        self.days = days
    }
}

public struct HostShare: Equatable, Sendable {
    public var name: String
    public var host: String
    public var tokens: Int
    public var cost: Double

    public init(name: String, host: String, tokens: Int, cost: Double) {
        self.name = name
        self.host = host
        self.tokens = tokens
        self.cost = cost
    }
}

/// Per-host ledger files. One file per Mac. The newest file for a host wins, and this Mac's
/// live ledger replaces its own file so a stale copy cannot be added on top.
public enum HostLedgers {
    /// A peer that has not written in this long is left out. A newer file for the same host always wins.
    public static let staleAfter: TimeInterval = 45 * 86_400

    public static func hostID(_ raw: String) -> String {
        var s = raw
        if s.lowercased().hasSuffix(".local") { s.removeLast(6) }
        let cleaned = s.lowercased().map { ch -> Character in
            (ch.isLetter || ch.isNumber || ch == "-") ? ch : "-"
        }
        let trimmed = String(cleaned).trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        return trimmed.isEmpty ? "mac" : String(trimmed.prefix(48))
    }

    public static func displayName(_ raw: String) -> String {
        var s = raw
        if s.lowercased().hasSuffix(".local") { s.removeLast(6) }
        return s.isEmpty ? "Mac" : s
    }

    /// The name a person gave the Mac. The installation id stays the file key and is not shown.
    public static func computerName(localized: String?, hostName: String) -> String {
        if let localized = localized?.trimmingCharacters(in: .whitespacesAndNewlines), !localized.isEmpty {
            return localized
        }
        return displayName(hostName)
    }

    /// Sharing name from System Configuration, then the Bonjour host name without `.local`.
    public static func localComputerName() -> String {
        let localized = SCDynamicStoreCopyComputerName(nil, nil) as String?
        return computerName(localized: localized, hostName: ProcessInfo.processInfo.hostName)
    }

    /// iCloud Drive when that folder exists, otherwise Application Support. No login, no server.
    public static func directory(home: URL, support: URL, cloudExists: Bool) -> URL {
        if cloudExists {
            return home.appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs/Phosphor/ledgers")
        }
        return support.appendingPathComponent("ledgers")
    }

    public static func cloudRoot(home: URL) -> URL {
        home.appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs")
    }

    /// Stable id for this installation. A rename changes the display name, not this id, so the old file is overwritten instead of counted as a second Mac.
    public static func installationID(in support: URL, fileManager: FileManager = .default) -> String {
        let file = support.appendingPathComponent("machine-id")
        if let existing = try? String(contentsOf: file, encoding: .utf8) {
            let trimmed = existing.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { return trimmed }
        }
        let id = UUID().uuidString.lowercased()
        try? fileManager.createDirectory(at: support, withIntermediateDirectories: true)
        try? id.write(to: file, atomically: true, encoding: .utf8)
        return id
    }

    public static func snapshot(_ ledger: UsageLedger, id: String, name: String, now: Date) -> HostLedger {
        HostLedger(host: id, name: name, updatedAt: now, days: ledger.days)
    }

    public static func save(_ ledger: HostLedger, directory: URL, fileManager: FileManager = .default) throws {
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        enc.outputFormatting = [.sortedKeys]
        let data = try enc.encode(ledger)
        try data.write(to: directory.appendingPathComponent("\(ledger.host).json"), options: .atomic)
    }

    /// A ubiquitous file that is not the current copy is dataless. Reading it on the main thread
    /// downloads it and can leave the window at 0×0. Those files are started and skipped.
    public enum Presence: Equatable, Sendable {
        case ready
        case dataless
    }

    public static func presence(isUbiquitous: Bool, isCurrent: Bool) -> Presence {
        if !isUbiquitous || isCurrent { return .ready }
        return .dataless
    }

    public static func plan(_ files: [(url: URL, presence: Presence)]) -> (read: [URL], download: [URL]) {
        var read: [URL] = []
        var download: [URL] = []
        for file in files {
            switch file.presence {
            case .ready: read.append(file.url)
            case .dataless: download.append(file.url)
            }
        }
        return (read, download)
    }

    /// Schedules `body` off the caller. The caller returns as soon as the work is queued.
    public static func deferOffCaller(queue: DispatchQueue = .global(qos: .utility), _ body: @escaping () -> Void) -> TimeInterval {
        let start = Date()
        queue.async(execute: body)
        return Date().timeIntervalSince(start)
    }

    /// Set false on quit so a file coordinator cannot keep the process alive.
    public static var allowReads = true
    /// File coordination never runs on the main queue or the caller's queue.
    static let readQueue = DispatchQueue(label: "phosphor.ledger.read", qos: .utility)

    /// Reads with a file coordinator and gives up after `timeout`. The main thread never waits.
    public static func coordinatedData(at url: URL, timeout: TimeInterval = 0.4) -> Data? {
        guard allowReads else { return nil }
        if Thread.isMainThread {
            let message = "Phosphor refused a main-thread file read of \(url.lastPathComponent)\n"
            if let bytes = message.data(using: .utf8) {
                try? FileHandle.standardError.write(contentsOf: bytes)
            }
            fputs(message, stderr)
            fflush(stderr)
            return nil
        }
        let box = CoordinatedBox()
        let done = DispatchSemaphore(value: 0)
        // A private queue, not the caller's. coordinate() can message the main thread;
        // the caller must not be the main thread, and quit must not wait out the timeout.
        HostLedgers.readQueue.async {
            guard HostLedgers.allowReads else {
                done.signal()
                return
            }
            var error: NSError?
            NSFileCoordinator().coordinate(readingItemAt: url, options: .withoutChanges, error: &error) { readURL in
                guard HostLedgers.allowReads else { return }
                box.data = try? Data(contentsOf: readURL)
            }
            done.signal()
        }
        let slice = 0.05
        let deadline = Date().addingTimeInterval(timeout)
        while HostLedgers.allowReads && Date() < deadline {
            if done.wait(timeout: .now() + slice) == .success { return box.data }
        }
        return nil
    }

    public static func load(directory: URL, fileManager: FileManager = .default) -> (ledgers: [HostLedger], pending: [URL]) {
        let keys: Set<URLResourceKey> = [.isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey]
        guard let names = try? fileManager.contentsOfDirectory(at: directory, includingPropertiesForKeys: Array(keys)) else {
            return ([], [])
        }
        let classified: [(url: URL, presence: Presence)] = names.filter { $0.pathExtension == "json" }.map { url in
            let values = try? url.resourceValues(forKeys: keys)
            let ubiquitous = values?.isUbiquitousItem == true
            let current = values?.ubiquitousItemDownloadingStatus == .current
            return (url, presence(isUbiquitous: ubiquitous, isCurrent: current))
        }
        let split = plan(classified)
        for url in split.download {
            try? fileManager.startDownloadingUbiquitousItem(at: url)
        }
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        let ledgers = split.read.compactMap { url -> HostLedger? in
            guard let data = coordinatedData(at: url) else { return nil }
            return try? dec.decode(HostLedger.self, from: data)
        }
        return (ledgers, split.download)
    }

    public static func loadReady(directory: URL, fileManager: FileManager = .default) -> [HostLedger] {
        load(directory: directory, fileManager: fileManager).ledgers
    }

    /// This Mac's live days, plus one ledger per other host. Same host twice keeps the newer `updatedAt`.
    /// A file older than `staleAfter`, or with an empty host, is ignored.
    public static func kept(localDays: [String: [String: TokenUsage]], localHost rawHost: String,
                            localName: String? = nil,
                            peers: [HostLedger], now: Date, staleAfter: TimeInterval = staleAfter) -> [HostLedger] {
        let mine = hostID(rawHost)
        var best: [String: HostLedger] = [:]
        for peer in peers {
            let id = hostID(peer.host)
            guard !peer.host.isEmpty, id != mine else { continue }
            guard now.timeIntervalSince(peer.updatedAt) <= staleAfter else { continue }
            if let have = best[id], have.updatedAt >= peer.updatedAt { continue }
            var copy = peer
            copy.host = id
            best[id] = copy
        }
        let shown = resolvedName(localName, fallbackHost: rawHost)
        var out = [HostLedger(host: mine, name: shown, updatedAt: now, days: localDays)]
        out += best.values.sorted { $0.host < $1.host }
        return out
    }

    /// A non-empty computer name wins. Otherwise the host string is only a fallback label.
    static func resolvedName(_ localName: String?, fallbackHost: String) -> String {
        if let localName {
            let trimmed = localName.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { return trimmed }
        }
        return displayName(fallbackHost)
    }

    public static func combine(localDays: [String: [String: TokenUsage]], localHost: String,
                               localName: String? = nil,
                               peers: [HostLedger], now: Date, staleAfter: TimeInterval = staleAfter) -> [String: [String: TokenUsage]] {
        var days: [String: [String: TokenUsage]] = [:]
        for host in kept(localDays: localDays, localHost: localHost, localName: localName, peers: peers, now: now, staleAfter: staleAfter) {
            for (day, rows) in host.days {
                for (key, usage) in rows {
                    days[day, default: [:]][key, default: TokenUsage()] += usage
                }
            }
        }
        return days
    }

    /// "all" forces every Mac. "this" forces this Mac. "auto" uses every Mac once another host has a fresh file.
    public static func wantsAllMacs(pref: String, peers: [HostLedger], localHost: String, now: Date) -> Bool {
        let others = kept(localDays: [:], localHost: localHost, peers: peers, now: now)
            .filter { $0.host != hostID(localHost) }
        switch pref {
        case "this": return false
        case "all": return true
        default: return !others.isEmpty
        }
    }

    public static func shares(local: UsageLedger, localHost: String, localName: String? = nil,
                              peers: [HostLedger], dayKeys: Set<String>,
                              prices: PriceTable, now: Date) -> [HostShare] {
        kept(localDays: local.days, localHost: localHost, localName: localName, peers: peers, now: now).compactMap { host in
            var ledger = UsageLedger()
            ledger.days = host.days
            let rows = ledger.dailyTotals(prices: prices).filter { dayKeys.contains($0.day) }
            let tokens = rows.reduce(0) { $0 + $1.tokens }
            let cost = rows.reduce(0) { $0 + $1.cost }
            guard tokens > 0 || cost > 0 else { return nil }
            return HostShare(name: host.name, host: host.host, tokens: tokens, cost: cost)
        }
    }
}

private final class CoordinatedBox: @unchecked Sendable {
    var data: Data?
}

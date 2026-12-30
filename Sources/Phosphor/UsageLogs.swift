import Foundation
import PhosphorCore

/// Token history from local session logs (Claude Code, Codex, Gemini CLI, Cline, Roo Code),
/// priced at API list rates from LiteLLM's public table. Read-only: only usage numbers are kept,
/// never prompts or replies. The ledger lives in ~/Library/Application Support/Phosphor.
@MainActor
final class UsageLogs: ObservableObject {
    struct Snapshot: Sendable {
        var today: [String: UsageLedger.Summary] = [:]
        var week: [String: UsageLedger.Summary] = [:]
        var month: [String: UsageLedger.Summary] = [:]
        var scannedAt: Date?
        var pricesReady = false
    }

    @Published private(set) var daily: [UsageLedger.DayTotal] = []
    /// Chart bars for the current day and cost mode. A redraw reads this instead of rebuilding it.
    struct ChartPicture {
        var day: String
        var cost: Bool
        var slots: [String]
        var bars: [ChartBar]
    }
    private var chartCache: [Bool: ChartPicture] = [:]
    private var chartDay = ""
    /// How many times the bars were built. A hidden HUD must not add to this.
    static var chartBuilds = 0
    /// True when the chart is adding every Mac's ledger, not only this one.
    @Published private(set) var allMacs = false
    /// One line per Mac for the chart window. Empty unless more than this Mac is included.
    @Published private(set) var hostShares: [HostShare] = []
    @Published private(set) var snapshot = Snapshot()
    @Published private(set) var scanning = false
    @Published private(set) var pricesAt: Date?
    @Published private(set) var priced = 0
    /// Set when every price URL failed. Rows use this only while the table is still empty.
    @Published private(set) var priceError: String?
    /// Host that supplied the cached file (`raw.githubusercontent.com` or `cdn.jsdelivr.net`).
    @Published private(set) var priceHost: String?
    /// `cache`, `bundle`, `demo`, or `none`.
    @Published private(set) var priceOrigin = "none"
    @Published private(set) var bundledPriceDate: String?
    var pricesReady: Bool { priced > 0 }
    private var ledger = UsageLedger()
    /// What the HUD is showing: this Mac, or this Mac plus peers.
    private var shown = UsageLedger()
    private var peers: [HostLedger] = []
    /// Persistent per-installation id. The hostname is only the label inside the ledger.
    private var localHost = ""
    private var localName = ""
    private var prices = PriceTable()
    private var lastScan: Date?
    private var priceBusy = false
    private var priceRetry: Task<Void, Never>?
    private let loader: any PriceURLLoading

    nonisolated static var ledgerFile: URL { Paths.support.appendingPathComponent("usage-ledger.json") }
    nonisolated static var pricesFile: URL { Paths.caches.appendingPathComponent("litellm-prices.json") }
    static let sources = ["claude", "codex", "gemini", "cline", "roo"]

    init(load: Bool, loader: any PriceURLLoading = URLSessionPriceLoader()) {
        self.loader = loader
        guard load else { return }
        let support = Paths.support
        let home = Paths.home
        let ledgerURL = Self.ledgerFile
        let pricesURL = Self.pricesFile
        // Disk and iCloud reads happen after the first frame. A dataless ledger must not stall launch.
        Task.detached(priority: .utility) { [weak self] in
            let id = HostLedgers.installationID(in: support)
            let name = HostLedgers.localComputerName()
            let cloud = HostLedgers.cloudRoot(home: home)
            let cloudExists = FileManager.default.fileExists(atPath: cloud.path)
            let directory = HostLedgers.directory(home: home, support: support, cloudExists: cloudExists)
            let localData = HostLedgers.coordinatedData(at: ledgerURL)
            let loaded = HostLedgers.load(directory: directory)
            let priceData = HostLedgers.coordinatedData(at: pricesURL)
            await MainActor.run {
                guard let self else { return }
                self.localHost = id
                self.localName = name
                if let localData, let decoded = try? JSONDecoder().decode(UsageLedger.self, from: localData) {
                    self.ledger = decoded
                }
                self.peers = loaded.ledgers
                self.loadPrices(data: priceData)
                self.recompute()
                if !loaded.pending.isEmpty { self.watchPending(directory) }
            }
        }
    }

    /// Switches the chart between this Mac and every Mac, and remembers the choice.
    func toggleMacScope() {
        Prefs.shared.usageScope = allMacs ? "this" : "all"
        recompute()
    }

    private func ledgerDirectory() -> URL {
        let cloud = HostLedgers.cloudRoot(home: Paths.home)
        return HostLedgers.directory(home: Paths.home, support: Paths.support,
                                     cloudExists: FileManager.default.fileExists(atPath: cloud.path))
    }

    private func publishLedger() {
        let snap = HostLedgers.snapshot(ledger, id: localHost, name: localName, now: Date())
        let directory = ledgerDirectory()
        Task.detached(priority: .utility) { [weak self] in
            try? HostLedgers.save(snap, directory: directory)
            let loaded = HostLedgers.load(directory: directory)
            await MainActor.run {
                guard let self else { return }
                self.peers = loaded.ledgers
                self.recompute()
                if !loaded.pending.isEmpty { self.watchPending(directory) }
            }
        }
    }

    /// Peer files that were not current are downloading. Pick them up when they arrive.
    private func watchPending(_ directory: URL) {
        Task.detached(priority: .utility) { [weak self] in
            for _ in 0..<30 {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                let loaded = HostLedgers.load(directory: directory)
                await MainActor.run {
                    guard let self else { return }
                    self.peers = loaded.ledgers
                    self.recompute()
                }
                if loaded.pending.isEmpty { break }
            }
        }
    }

    /// Scans at most every 10 minutes (incremental: only bytes added since the last scan).
    /// Price retries are separate: a failed download tries again in two minutes even while this guard holds.
    func refreshIfDue(force: Bool = false) {
        guard !scanning, force || (lastScan.map { Date().timeIntervalSince($0) > 600 } ?? true) else { return }
        scanning = true
        lastScan = Date()
        let start = ledger
        Task {
            async let priceUpdate: Void = updatePricesIfStale()
            let scanned = await Task.detached(priority: .background) { () -> UsageLedger in
                var l = start
                LogScanner().scan(&l)
                if let data = try? JSONEncoder().encode(l) {
                    try? FileManager.default.createDirectory(at: Paths.support, withIntermediateDirectories: true)
                    try? data.write(to: UsageLogs.ledgerFile, options: .atomic)
                }
                return l
            }.value
            _ = await priceUpdate
            ledger = scanned
            publishLedger()
            recompute()
            scanning = false
        }
    }

    /// Banner click. Does not wait for the log-scan guard.
    func refreshPrices() {
        Task { await updatePricesIfStale(force: true) }
    }

    /// Bars for the chart. Built again only when the day, the cost mode, or the ledger changes.
    func chart(cost: Bool, now: Date = Date()) -> ChartPicture {
        let day = DayKey.of(now)
        if chartDay == day, let hit = chartCache[cost] { return hit }
        if chartDay != day {
            chartCache.removeAll()
            chartDay = day
        }
        Self.chartBuilds += 1
        let slots = UsageChartModel.slots(now: now, tz: .current)
        let bars = UsageChartModel.bars(slots: slots, totals: daily, cost: cost)
        let picture = ChartPicture(day: day, cost: cost, slots: slots, bars: bars)
        chartCache[cost] = picture
        return picture
    }

    private func publishDaily(_ rows: [UsageLedger.DayTotal]) {
        daily = rows
        chartCache.removeAll()
        chartDay = ""
    }

    private var lineCache: [String: String?] = [:]
    private var lineStamp = ""

    /// The line for one row. Rebuilt only when the stamp (ledger, language) changes.
    func cachedLine(id: String, stamp: String, compute: () -> String?) -> String? {
        if lineStamp != stamp {
            lineStamp = stamp
            lineCache.removeAll()
        }
        if let hit = lineCache[id] { return hit }
        let value = compute()
        lineCache[id] = value
        return value
    }

    func services(on day: String) -> [UsageLedger.DayServiceUse] {
        shown.services(on: day, prices: prices)
    }

    /// Computer names that contributed tokens on `day`. This Mac's name when the chart is not combined.
    func contributorNames(on day: String) -> [String] {
        if !allMacs {
            let name = localName.trimmingCharacters(in: .whitespacesAndNewlines)
            return name.isEmpty ? [] : [name]
        }
        return HostLedgers.shares(local: ledger, localHost: localHost, localName: localName, peers: peers,
                                  dayKeys: [day], prices: prices, now: Date()).map(\.name)
    }

    var ledgerScannedAt: Date? { shown.scannedAt ?? ledger.scannedAt }

    func models(_ source: String, days: Int) -> [(model: String, usage: TokenUsage, cost: Double?)] {
        ledger.modelBreakdown(lastDays: days, source: source).map { ($0.model, $0.usage, prices.cost($0.usage, model: $0.model)) }
    }

    /// One point per day for the last `days` days (oldest first), including zeros for missing days.
    func sparkline(source: String, days: Int, cost: Bool, now: Date = Date()) -> [Double] {
        let keys = (0..<days).reversed().map { DayKey.of(now.addingTimeInterval(-Double($0) * 86_400)) }
        let byDay = Dictionary(uniqueKeysWithValues: daily.filter { $0.source == source }.map { ($0.day, $0) })
        return keys.map { key in
            guard let row = byDay[key] else { return 0 }
            return cost ? row.cost : Double(row.tokens)
        }
    }

    private func recompute() {
        let combined = demoDaily == nil && HostLedgers.wantsAllMacs(pref: Prefs.shared.usageScope, peers: peers,
                                                                     localHost: localHost, now: Date())
        allMacs = combined
        var view = UsageLedger()
        view.scannedAt = ledger.scannedAt
        view.since = ledger.since
        view.days = combined
            ? HostLedgers.combine(localDays: ledger.days, localHost: localHost, localName: localName, peers: peers, now: Date())
            : ledger.days
        shown = view
        if demoDaily == nil {
            publishDaily(view.dailyTotals(prices: prices))
            let keys = Set(UsageChartModel.slots(now: Date(), tz: .current))
            let shares = combined
                ? HostLedgers.shares(local: ledger, localHost: localHost, localName: localName, peers: peers, dayKeys: keys, prices: prices, now: Date())
                : []
            hostShares = shares.count > 1 ? shares : []
        }
        var s = Snapshot(scannedAt: ledger.scannedAt, pricesReady: pricesReady)
        for src in Self.sources {
            s.today[src] = view.summary(lastDays: 1, source: src, prices: prices)
            s.week[src] = view.summary(lastDays: 7, source: src, prices: prices)
            s.month[src] = view.summary(lastDays: 30, source: src, prices: prices)
        }
        snapshot = s
    }

    /// The earliest day the ledger has fully read (the first scan covers 7 days, then grows to 30).
    var coverageStart: Date? { demoDaily != nil ? Date().addingTimeInterval(-40 * 86_400) : ledger.since }

    func total(days: Int) -> UsageLedger.Summary {
        if let demo = demoDaily {
            let keep = Set((0..<days).map { DayKey.of(Date().addingTimeInterval(-Double($0) * 86_400)) })
            var s = UsageLedger.Summary()
            for d in demo where keep.contains(d.day) { s.tokens += d.tokens; s.cost += d.cost }
            return s
        }
        return shown.summary(lastDays: days, prices: prices)
    }

    // MARK: Demo (`--demo`): made-up daily totals for screenshots

    private var demoDaily: [UsageLedger.DayTotal]?

    func seedDemo() {
        var out: [UsageLedger.DayTotal] = []
        for k in 0..<30 {
            let day = DayKey.of(Date().addingTimeInterval(-Double(k) * 86_400))
            let wave = 0.6 + 0.4 * sin(Double(k) * 0.9) + (k % 7 == 5 || k % 7 == 6 ? -0.35 : 0.1)
            for (src, base, perM) in [("claude", 180.0, 0.55), ("codex", 70.0, 0.9), ("gemini", 25.0, 0.4)] {
                let m = max(5, base * wave * (k == 0 ? 0.55 : 1))
                out.append(.init(day: day, source: src, tokens: Int(m * 1_000_000), cost: m * perM, unpricedTokens: 0))
            }
        }
        demoDaily = out
        publishDaily(out)
        priced = 1
        priceOrigin = "demo"
        priceError = nil
    }

    // MARK: Prices (cache, then the copy bundled in the app, then the network)

    private func bundleData() -> Data? {
        guard let url = Bundle.main.url(forResource: "litellm-prices", withExtension: "json") else { return nil }
        return try? Data(contentsOf: url)
    }

    private func loadPrices(data: Data? = nil, host: String? = nil) {
        let cache = data ?? (try? Data(contentsOf: Self.pricesFile))
        let outcome = PriceLoading.choose(cache: cache, bundle: bundleData())
        prices = outcome.table
        priced = outcome.table.prices.count
        priceOrigin = outcome.origin
        bundledPriceDate = outcome.bundledOn
        if outcome.origin == "cache" {
            pricesAt = (try? FileManager.default.attributesOfItem(atPath: Self.pricesFile.path))?[.modificationDate] as? Date
            priceHost = host ?? (try? String(contentsOf: Self.pricesFile.appendingPathExtension("source"), encoding: .utf8))
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        }
        if !outcome.table.isEmpty { priceError = nil }
    }

    private func updatePricesIfStale(force: Bool = false) async {
        guard !priceBusy else { return }
        guard force || PriceRefresh.shouldFetch(cachedAt: pricesAt, ready: pricesReady, origin: priceOrigin) else { return }
        priceBusy = true
        defer { priceBusy = false }
        if let got = await PriceFetcher.fetch(loader: loader) {
            do {
                let outcome = try PriceCache.storeAndReload(data: got.data, cache: Self.pricesFile, bundle: bundleData())
                try? got.host.write(to: Self.pricesFile.appendingPathExtension("source"), atomically: true, encoding: .utf8)
                prices = outcome.table
                priced = outcome.table.prices.count
                priceOrigin = outcome.origin
                bundledPriceDate = nil
                pricesAt = Date()
                priceHost = got.host
                priceError = nil
                priceRetry?.cancel()
                recompute()
                return
            } catch {
                // Fall through to the same visible failure as a refused download.
            }
        }
        priceError = "price table not loaded"
        schedulePriceRetry()
    }

    private func schedulePriceRetry() {
        priceRetry?.cancel()
        priceRetry = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(PriceRefresh.retryDelay * 1_000_000_000))
            guard !Task.isCancelled else { return }
            await self?.updatePricesIfStale(force: true)
        }
    }
}

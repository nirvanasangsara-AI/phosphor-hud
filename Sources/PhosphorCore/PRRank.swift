import Foundation

/// Measured share of human accounts with at least N public pull requests opened in 7 days.
/// One number per count. Zero public pull requests has no rank.
public struct PRRankTable: Codable, Equatable, Sendable {
    public var window: String
    public var builtAt: String
    public var period: String?
    public var bundled: Bool
    public var source: String
    public var shares: [Share]
    public var milestones: [Milestone]

    public struct Share: Codable, Equatable, Sendable {
        public var n: Int
        /// Share of accounts with at least `n` public pull requests. 0.147 is 14.7%.
        public var topShare: Double
    }

    public struct Milestone: Codable, Equatable, Sendable {
        public var topPercent: Int
        public var perWeek: Int
    }

    public enum Label: Equatable, Sendable {
        /// "15" or "8.5", already rounded for display.
        case percent(String)
        case aroundOne
        case withinOne
    }

    public struct Line: Equatable, Sendable {
        public var label: Label
        public var nextPercent: Int?
        public var nextPerWeek: Int?
        public var more: Int?
        public var builtAt: String
    }

    /// At least 10% rounds to a whole number. Under 10% keeps one decimal. Half rounds away from zero.
    public static func percentText(_ topShare: Double) -> String {
        let pct = topShare * 100
        if pct >= 10 {
            return String(Int(pct.rounded(.toNearestOrAwayFromZero)))
        }
        let tenths = (pct * 10).rounded(.toNearestOrAwayFromZero) / 10
        return String(format: "%.1f", locale: Locale(identifier: "en_US_POSIX"), tenths)
    }

    /// Nil when `publicCount` is 0. 101–117 and 118+ use the fixed phrases, not the table.
    public func line(publicCount: Int) -> Line? {
        guard publicCount > 0 else { return nil }
        let next = milestones.first { $0.perWeek > publicCount }
        let more = next.map { $0.perWeek - publicCount }
        if publicCount >= 118 {
            return Line(label: .withinOne, nextPercent: nil, nextPerWeek: nil, more: nil, builtAt: builtAt)
        }
        if publicCount >= 101 {
            return Line(label: .aroundOne, nextPercent: next?.topPercent, nextPerWeek: next?.perWeek,
                        more: more, builtAt: builtAt)
        }
        guard let share = shares.first(where: { $0.n == publicCount }) else { return nil }
        return Line(label: .percent(Self.percentText(share.topShare)),
                    nextPercent: next?.topPercent, nextPerWeek: next?.perWeek, more: more, builtAt: builtAt)
    }

    public static func decode(_ data: Data) -> PRRankTable? {
        try? JSONDecoder().decode(PRRankTable.self, from: data)
    }

    /// The measured table on `main`. An empty preference fetches this. A failed fetch keeps the copy in the app.
    /// Stable file published by the weekly `pr-rank` Action. An empty preference fetches this.
    /// A failed fetch keeps the copy shipped in the app. This is not a workers.dev or pages.dev host.
    public static let publishedURL = "https://github.com/nirvanasangsara-AI/phosphor-hud/releases/download/rank-data/rank.json"

    public static func fetchURL(pref: String) -> String {
        let trimmed = pref.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? publishedURL : trimmed
    }

    /// "2026-11-28" becomes "11/28". The rank cell shows this as the measurement date, not as the chart's today.
    public static func asOf(_ builtAt: String) -> String {
        let p = builtAt.split(separator: "-")
        guard p.count == 3, let month = Int(p[1]), let day = Int(p[2]) else { return builtAt }
        return "\(month)/\(day)"
    }

    /// Measured 7-day table, window 2026-11-21..27 UTC, built 2026-11-28.
    /// The app copy lives in Contents/Resources. That is where Xcode's Bundle.module
    /// looks, and it is a path codesign will seal. A native `swift build` accessor
    /// only checks the app root, which codesign rejects, so this looks the file up
    /// directly and uses Bundle.module for tests and `swift run`.
    public static var bundled: PRRankTable {
        guard let url = bundledSnapshotURL(),
              let data = try? Data(contentsOf: url),
              let table = decode(data) else {
            preconditionFailure("PR rank snapshot is missing from the PhosphorCore bundle")
        }
        return table
    }

    static func bundledSnapshotURL() -> URL? {
        let bundleName = "Phosphor_PhosphorCore.bundle"
        let relative = ["PRRankSnapshot.json", "Contents/Resources/PRRankSnapshot.json"]
        let roots = [Bundle.main.resourceURL, Bundle.main.bundleURL].compactMap { $0 }
        for root in roots {
            let bundle = root.appendingPathComponent(bundleName)
            for path in relative {
                let file = bundle.appendingPathComponent(path)
                if FileManager.default.fileExists(atPath: file.path) { return file }
            }
        }
        return Bundle.module.url(forResource: "PRRankSnapshot", withExtension: "json")
    }
}

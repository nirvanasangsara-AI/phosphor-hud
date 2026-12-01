import Foundation

/// Version check and in-place replace for an unsigned Phosphor.app.
/// Sparkle wants an EdDSA signature and a signed host app. This path uses the
/// public GitHub release instead: download Phosphor.zip, swap the bundle, clear
/// quarantine, and relaunch.
public enum AppUpdate {
    public static let releasesPage = URL(string: "https://github.com/nirvanasangsara-AI/phosphor-hud/releases/latest")!

    public struct Release: Equatable, Sendable {
        public var version: String
        public var page: URL
        public var assetURL: URL
        public var assetName: String

        public init(version: String, page: URL, assetURL: URL, assetName: String) {
            self.version = version
            self.page = page
            self.assetURL = assetURL
            self.assetName = assetName
        }
    }

    /// Numeric dotted versions. A leading `v` is ignored. Missing parts count as 0.
    public static func compare(_ lhs: String, _ rhs: String) -> ComparisonResult {
        let a = parts(lhs), b = parts(rhs)
        let n = max(a.count, b.count)
        for i in 0..<n {
            let x = i < a.count ? a[i] : 0
            let y = i < b.count ? b[i] : 0
            if x < y { return .orderedAscending }
            if x > y { return .orderedDescending }
        }
        return .orderedSame
    }

    public static func isNewer(_ latest: String, than current: String) -> Bool {
        compare(latest, current) == .orderedDescending
    }

    public static func parts(_ raw: String) -> [Int] {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.lowercased().hasPrefix("v") { s.removeFirst() }
        if s.isEmpty { return [0] }
        return s.split(separator: ".").map { part in
            let digits = part.prefix { $0.isNumber }
            return Int(digits) ?? 0
        }
    }

    /// Latest-release JSON from the GitHub API. Prefers `Phosphor.zip`, then `Phosphor.dmg`.
    public static func parseRelease(_ data: Data) -> Release? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tag = obj["tag_name"] as? String,
              let pageString = obj["html_url"] as? String,
              let page = URL(string: pageString),
              let assets = obj["assets"] as? [[String: Any]] else { return nil }
        let version = tag.lowercased().hasPrefix("v") ? String(tag.dropFirst()) : tag
        for name in ["Phosphor.zip", "Phosphor.dmg"] {
            guard let asset = assets.first(where: { ($0["name"] as? String) == name }),
                  let urlString = asset["browser_download_url"] as? String,
                  let url = URL(string: urlString) else { continue }
            return Release(version: version, page: page, assetURL: url, assetName: name)
        }
        return nil
    }

    /// True when `bundle` is an `.app` whose parent directory can be written.
    public static func canReplace(bundle: URL, fileManager: FileManager = .default) -> Bool {
        guard bundle.pathExtension == "app" else { return false }
        return fileManager.isWritableFile(atPath: bundle.deletingLastPathComponent().path)
    }

    /// `Phosphor.app` in `directory`, or one or two levels down (a zip often wraps a folder).
    public static func findApp(in directory: URL, named: String = "Phosphor.app",
                               fileManager: FileManager = .default, depth: Int = 2) -> URL? {
        guard depth >= 0,
              let items = try? fileManager.contentsOfDirectory(at: directory,
                                                               includingPropertiesForKeys: [.isDirectoryKey]) else { return nil }
        if let match = items.first(where: { $0.lastPathComponent == named }) { return match }
        guard depth > 0 else { return nil }
        for item in items {
            let isDir = (try? item.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            if isDir, let found = findApp(in: item, named: named, fileManager: fileManager, depth: depth - 1) {
                return found
            }
        }
        return nil
    }

    /// Waits until `pid` exits, replaces the bundle, clears quarantine, and opens the new app.
    public static func relaunchScript(pid: Int32, staged: URL, destination: URL) -> String {
        let stagedQ = shellQuote(staged.path)
        let destQ = shellQuote(destination.path)
        return """
        #!/bin/bash
        set -euo pipefail
        while kill -0 \(pid) 2>/dev/null; do sleep 0.2; done
        rm -rf \(destQ)
        ditto \(stagedQ) \(destQ)
        xattr -dr com.apple.quarantine \(destQ) || true
        open \(destQ)
        """
    }

    static func shellQuote(_ path: String) -> String {
        "'" + path.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}

/// Pastel neon lime for the personal-rank label only.
public enum RankAccent {
    /// #C8F59A. Readable on the dark CRT panel.
    public static let pastel = (r: 200.0 / 255, g: 245.0 / 255, b: 154.0 / 255)
    /// #3E6B22. Same hue, dark enough to read on a light panel.
    public static let deep = (r: 62.0 / 255, g: 107.0 / 255, b: 34.0 / 255)

    public static func foregroundIsLight(r: Double, g: Double, b: Double) -> Bool {
        func lin(_ c: Double) -> Double {
            let x = min(1, max(0, c))
            return x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4)
        }
        let l = 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(b)
        return l > 0.45
    }

    /// Light ink means a dark panel, so the pastel lime stays. Dark ink means a light panel.
    public static func components(foregroundIsLight: Bool) -> (r: Double, g: Double, b: Double) {
        foregroundIsLight ? pastel : deep
    }
}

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
        /// `sha256:` plus 64 hex characters, from the GitHub asset `digest` field.
        public var digest: String

        public init(version: String, page: URL, assetURL: URL, assetName: String, digest: String) {
            self.version = version
            self.page = page
            self.assetURL = assetURL
            self.assetName = assetName
            self.digest = digest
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
              page.host?.lowercased() == "github.com",
              page.scheme?.lowercased() == "https",
              let assets = obj["assets"] as? [[String: Any]] else { return nil }
        let version = tag.lowercased().hasPrefix("v") ? String(tag.dropFirst()) : tag
        for name in ["Phosphor.zip", "Phosphor.dmg"] {
            guard let asset = assets.first(where: { ($0["name"] as? String) == name }),
                  let urlString = asset["browser_download_url"] as? String,
                  let url = URL(string: urlString),
                  allowsDownload(url),
                  let digest = asset["digest"] as? String,
                  isSHA256Digest(digest) else { continue }
            return Release(version: version, page: page, assetURL: url, assetName: name, digest: digest.lowercased())
        }
        return nil
    }

    /// GitHub release downloads, including the host they redirect to.
    public static func allowsDownload(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https", let host = url.host?.lowercased() else { return false }
        return host == "github.com"
            || host == "objects.githubusercontent.com"
            || host == "release-assets.githubusercontent.com"
    }

    public static func isSHA256Digest(_ digest: String) -> Bool {
        let raw = digest.lowercased()
        guard raw.hasPrefix("sha256:"), raw.count == "sha256:".count + 64 else { return false }
        return raw.dropFirst("sha256:".count).allSatisfy { ch in
            guard let ascii = ch.asciiValue else { return false }
            return (ascii >= 48 && ascii <= 57) || (ascii >= 97 && ascii <= 102)
        }
    }

    public static func sha256Hex(_ data: Data) -> String {
        UpdateDigest.bytes(data).map { String(format: "%02x", $0) }.joined()
    }

    public static func matches(_ data: Data, digest: String) -> Bool {
        guard isSHA256Digest(digest) else { return false }
        let got = "sha256:" + sha256Hex(data)
        return got == digest.lowercased()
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

/// SHA-256 of an update zip. Named apart from CryptoKit.SHA256, which Claude's keychain id uses.
enum UpdateDigest {
    private static let k: [UInt32] = [
        0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
        0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
        0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
        0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
        0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
        0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
        0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
        0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2
    ]

    static func bytes(_ data: Data) -> [UInt8] {
        var h: [UInt32] = [
            0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a,
            0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19
        ]
        var bytes = [UInt8](data)
        let bitCount = UInt64(bytes.count) &* 8
        bytes.append(0x80)
        while bytes.count % 64 != 56 { bytes.append(0) }
        for shift in stride(from: 56, through: 0, by: -8) {
            bytes.append(UInt8((bitCount >> shift) & 0xff))
        }
        for offset in stride(from: 0, to: bytes.count, by: 64) {
            var w = [UInt32](repeating: 0, count: 64)
            for i in 0..<16 {
                let j = offset + i * 4
                w[i] = (UInt32(bytes[j]) << 24) | (UInt32(bytes[j + 1]) << 16)
                    | (UInt32(bytes[j + 2]) << 8) | UInt32(bytes[j + 3])
            }
            for i in 16..<64 {
                let s0 = rot(w[i - 15], 7) ^ rot(w[i - 15], 18) ^ (w[i - 15] >> 3)
                let s1 = rot(w[i - 2], 17) ^ rot(w[i - 2], 19) ^ (w[i - 2] >> 10)
                w[i] = w[i - 16] &+ s0 &+ w[i - 7] &+ s1
            }
            var a = h[0], b = h[1], c = h[2], d = h[3], e = h[4], f = h[5], g = h[6], hh = h[7]
            for i in 0..<64 {
                let s1 = rot(e, 6) ^ rot(e, 11) ^ rot(e, 25)
                let ch = (e & f) ^ (~e & g)
                let t1 = hh &+ s1 &+ ch &+ k[i] &+ w[i]
                let s0 = rot(a, 2) ^ rot(a, 13) ^ rot(a, 22)
                let maj = (a & b) ^ (a & c) ^ (b & c)
                let t2 = s0 &+ maj
                hh = g; g = f; f = e; e = d &+ t1; d = c; c = b; b = a; a = t1 &+ t2
            }
            h[0] = h[0] &+ a; h[1] = h[1] &+ b; h[2] = h[2] &+ c; h[3] = h[3] &+ d
            h[4] = h[4] &+ e; h[5] = h[5] &+ f; h[6] = h[6] &+ g; h[7] = h[7] &+ hh
        }
        return h.flatMap { word in
            (0..<4).reversed().map { UInt8((word >> ($0 * 8)) & 0xff) }
        }
    }

    private static func rot(_ x: UInt32, _ n: UInt32) -> UInt32 {
        (x >> n) | (x << (32 - n))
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

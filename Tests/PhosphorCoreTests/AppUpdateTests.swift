import Foundation
import Testing
@testable import PhosphorCore

@Suite struct AppUpdateTests {
    @Test func dottedVersionsCompareNumerically() {
        #expect(AppUpdate.compare("0.4.0", "0.4.1") == .orderedAscending)
        #expect(AppUpdate.compare("v0.4.1", "0.4.0") == .orderedDescending)
        #expect(AppUpdate.compare("0.4.0", "0.4") == .orderedSame)
        #expect(AppUpdate.compare("0.10.0", "0.9.9") == .orderedDescending)
        #expect(AppUpdate.isNewer("0.4.1", than: "0.4.0"))
        #expect(!AppUpdate.isNewer("0.4.0", than: "0.4.0"))
    }

    @Test func releaseJsonPrefersTheZipAndRequiresAGitHubDigest() throws {
        let digest = "sha256:" + String(repeating: "ab", count: 32)
        let json = """
        {"tag_name":"v0.4.1","html_url":"https://github.com/nirvanasangsara-AI/phosphor-hud/releases/tag/v0.4.1","assets":[
          {"name":"Phosphor.dmg","browser_download_url":"https://github.com/nirvanasangsara-AI/phosphor-hud/releases/download/v0.4.1/Phosphor.dmg","digest":"\(digest)"},
          {"name":"Phosphor.zip","browser_download_url":"https://github.com/nirvanasangsara-AI/phosphor-hud/releases/download/v0.4.1/Phosphor.zip","digest":"\(digest)"}
        ]}
        """.data(using: .utf8)!
        let release = try #require(AppUpdate.parseRelease(json))
        #expect(release.version == "0.4.1")
        #expect(release.assetName == "Phosphor.zip")
        #expect(release.assetURL.host == "github.com")
        #expect(release.digest == digest)
        #expect(AppUpdate.parseRelease(Data("[]".utf8)) == nil)
        let offHost = """
        {"tag_name":"v0.4.1","html_url":"https://github.com/nirvanasangsara-AI/phosphor-hud/releases/tag/v0.4.1","assets":[
          {"name":"Phosphor.zip","browser_download_url":"https://example.com/Phosphor.zip","digest":"\(digest)"}
        ]}
        """.data(using: .utf8)!
        #expect(AppUpdate.parseRelease(offHost) == nil)
        let bare = """
        {"tag_name":"v0.4.1","html_url":"https://github.com/nirvanasangsara-AI/phosphor-hud/releases/tag/v0.4.1","assets":[
          {"name":"Phosphor.zip","browser_download_url":"https://github.com/nirvanasangsara-AI/phosphor-hud/releases/download/v0.4.1/Phosphor.zip"}
        ]}
        """.data(using: .utf8)!
        #expect(AppUpdate.parseRelease(bare) == nil)
    }

    @Test func sha256MatchesKnownVectors() {
        #expect(AppUpdate.sha256Hex(Data()) == "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
        #expect(AppUpdate.sha256Hex(Data("abc".utf8)) == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        let digest = "sha256:" + AppUpdate.sha256Hex(Data("abc".utf8))
        #expect(AppUpdate.matches(Data("abc".utf8), digest: digest))
        #expect(!AppUpdate.matches(Data("abd".utf8), digest: digest))
        #expect(!AppUpdate.allowsDownload(URL(string: "http://github.com/Phosphor.zip")!))
        #expect(AppUpdate.allowsDownload(URL(string: "https://release-assets.githubusercontent.com/file")!))
    }

    @Test func replacePlanFindsTheAppAndTheScriptClearsQuarantine() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("phosphor-upd-\(UUID().uuidString)")
        let nested = root.appendingPathComponent("wrap")
        try FileManager.default.createDirectory(at: nested.appendingPathComponent("Phosphor.app"), withIntermediateDirectories: true)
        let found = try #require(AppUpdate.findApp(in: root))
        #expect(found.lastPathComponent == "Phosphor.app")
        #expect(AppUpdate.canReplace(bundle: found))
        #expect(!AppUpdate.canReplace(bundle: root))
        let script = AppUpdate.relaunchScript(pid: 42, staged: found,
                                              destination: URL(fileURLWithPath: "/Applications/Phosphor.app"))
        #expect(script.contains("xattr -dr com.apple.quarantine"))
        #expect(script.contains("ditto"))
        #expect(script.contains("kill -0 42"))
        #expect(script.contains("/Applications/Phosphor.app"))
        try? FileManager.default.removeItem(at: root)
    }

    @Test func rankLimeStaysReadable() {
        let pastel = RankAccent.components(foregroundIsLight: true)
        #expect(abs(pastel.r - 200.0 / 255) < 0.001)
        #expect(abs(pastel.g - 245.0 / 255) < 0.001)
        #expect(RankAccent.foregroundIsLight(r: 1, g: 1, b: 1))
        #expect(!RankAccent.foregroundIsLight(r: 0.1, g: 0.1, b: 0.1))
        let deep = RankAccent.components(foregroundIsLight: false)
        #expect(deep.g < 0.5)
    }
}

import AppKit
import PhosphorCore

/// Checks the latest GitHub release and, on click, replaces this unsigned app in place.
@MainActor
final class AppUpdateCenter: ObservableObject {
    static let shared = AppUpdateCenter()

    enum Phase: Equatable {
        case idle
        case checking
        case current
        case available(String)
        case installing(String)
        case failed
    }

    @Published private(set) var phase: Phase = .idle
    private var release: AppUpdate.Release?
    private var page = AppUpdate.releasesPage
    private var lastCheck: Date?
    private var task: Task<Void, Never>?

    var menuTitle: String {
        switch phase {
        case .idle, .checking:
            return T.t("menu.update") + " · " + T.t("update.checking")
        case .current:
            return T.t("menu.update") + " · " + T.t("update.current")
        case .available(let version):
            return T.t("menu.update") + " · " + T.t("update.available", version)
        case .installing(let version):
            return T.t("update.installing", version)
        case .failed:
            return T.t("menu.update") + " · " + T.t("update.failed")
        }
    }

    func checkIfStale() {
        if phase == .checking { return }
        if case .installing = phase { return }
        if let lastCheck, Date().timeIntervalSince(lastCheck) < 600 { return }
        check()
    }

    func check() {
        if case .installing = phase { return }
        phase = .checking
        task?.cancel()
        task = Task { await self.fetch(alertOnFailure: false) }
    }

    /// A click installs a newer build, opens the release page after a failure, or checks again.
    func activate() {
        switch phase {
        case .available:
            Task { await install() }
        case .failed:
            NSWorkspace.shared.open(page)
        case .installing:
            break
        default:
            task?.cancel()
            phase = .checking
            task = Task { await self.fetch(alertOnFailure: true) }
        }
    }

    private func fetch(alertOnFailure: Bool) async {
        var request = URLRequest(url: URL(string: "https://api.github.com/repos/nirvanasangsara-AI/phosphor-hud/releases/latest")!)
        request.setValue("Phosphor", forHTTPHeaderField: "User-Agent")
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200, let found = AppUpdate.parseRelease(data) else {
                noteFailure(T.t("update.noAsset"), alert: alertOnFailure)
                return
            }
            page = found.page
            lastCheck = Date()
            if AppUpdate.isNewer(found.version, than: Phosphor.version) {
                release = found
                phase = .available(found.version)
            } else {
                release = nil
                phase = .current
            }
        } catch {
            noteFailure(T.t("update.offline"), alert: alertOnFailure)
        }
    }

    private func install() async {
        guard let release else { return }
        let bundle = Bundle.main.bundleURL
        guard AppUpdate.canReplace(bundle: bundle) else {
            noteFailure(T.t("update.notWritable"), alert: true)
            return
        }
        guard release.assetName == "Phosphor.zip" else {
            noteFailure(T.t("update.noAsset"), alert: true)
            return
        }
        phase = .installing(release.version)
        do {
            var request = URLRequest(url: release.assetURL)
            request.setValue("Phosphor", forHTTPHeaderField: "User-Agent")
            let (downloaded, response) = try await URLSession.shared.download(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                  AppUpdate.allowsDownload(http.url ?? release.assetURL) else { throw URLError(.badServerResponse) }
            let bytes = try Data(contentsOf: downloaded)
            guard AppUpdate.matches(bytes, digest: release.digest) else { throw URLError(.badServerResponse) }
            let zip = FileManager.default.temporaryDirectory.appendingPathComponent("Phosphor-update.zip")
            try? FileManager.default.removeItem(at: zip)
            try FileManager.default.moveItem(at: downloaded, to: zip)
            let unpack = FileManager.default.temporaryDirectory.appendingPathComponent("phosphor-update-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: unpack, withIntermediateDirectories: true)
            let ditto = Process()
            ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            ditto.arguments = ["-x", "-k", zip.path, unpack.path]
            try ditto.run()
            ditto.waitUntilExit()
            guard ditto.terminationStatus == 0, let staged = AppUpdate.findApp(in: unpack) else {
                noteFailure(T.t("update.replaceFailed"), alert: true)
                return
            }
            let script = AppUpdate.relaunchScript(pid: ProcessInfo.processInfo.processIdentifier,
                                                  staged: staged, destination: bundle)
            let scriptURL = FileManager.default.temporaryDirectory.appendingPathComponent("phosphor-relaunch-\(UUID().uuidString).sh")
            try script.write(to: scriptURL, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scriptURL.path)
            let bash = Process()
            bash.executableURL = URL(fileURLWithPath: "/bin/bash")
            bash.arguments = [scriptURL.path]
            try bash.run()
            NSApp.terminate(nil)
        } catch {
            noteFailure(T.t("update.replaceFailed"), alert: true)
        }
    }

    private func noteFailure(_ message: String, alert: Bool) {
        phase = .failed
        guard alert else { return }
        let box = NSAlert()
        box.messageText = T.t("update.failed")
        box.informativeText = message
        box.addButton(withTitle: T.t("update.openPage"))
        box.addButton(withTitle: T.t("menu.githubCancel"))
        Connect.armConfirmDefault(box)
        if Connect.run(box) == .alertFirstButtonReturn {
            NSWorkspace.shared.open(page)
        }
    }
}

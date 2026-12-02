import AppKit
import PhosphorCore

/// "Connect" = run the service's own official sign-in (installing its CLI first if needed) in a
/// Terminal window the user can see, then pick the result up the moment it finishes.
/// Phosphor never handles the password, the OAuth code or the token itself: the official CLI does
/// the login and stores the credential exactly where it always does, and Phosphor reads it as usual.
enum Connect {
    struct Plan {
        let title: String          // first line shown in the Terminal window
        let script: String         // zsh, run as a login shell so Homebrew/npm PATHs are set up
    }

    /// Where the finished sign-in drops a marker for Phosphor to notice.
    static var dir: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Phosphor/connect")
    }

    static let supported = ["claude", "codex", "antigravity", "grok", "copilot", "muse", "gemini"]

    static func plan(for id: String) -> Plan? {
        let brew = Shell.which("brew")
        let npm = Shell.which("npm")
        func have(_ bin: String) -> String? { Shell.which(bin) }
        func install(_ name: String, brewPkg: String?, npmPkg: String?) -> String {
            if let brewPkg, let brew { return "\"\(brew)\" install \(brewPkg)" }
            if let npmPkg, let npm { return "\"\(npm)\" install -g \(npmPkg)" }
            return "echo 'Install \(name) first (Homebrew or npm not found).'; exit 1"
        }
        switch id {
        case "claude":
            let bin = have("claude")
            return Plan(title: "Sign in to Claude Code", script: """
                \(bin == nil ? install("Claude Code", brewPkg: "--cask claude-code", npmPkg: "@anthropic-ai/claude-code") : ":")
                claude auth login
                """)
        case "codex":
            let bin = have("codex")
            return Plan(title: "Sign in to Codex with ChatGPT", script: """
                \(bin == nil ? install("Codex CLI", brewPkg: "--cask codex", npmPkg: "@openai/codex") : ":")
                codex login
                """)
        case "antigravity":
            let bin = have("agy")
            let installer = brew != nil ? "\"\(brew!)\" install --cask antigravity-cli"
                : "curl -fsSL https://antigravity.google/cli/install.sh | bash"
            return Plan(title: "Sign in to Antigravity", script: """
                \(bin == nil ? installer + " || exit 1" : ":")
                export PATH="$HOME/.local/bin:$PATH"
                echo
                echo "  Sign in with Google in the browser."
                echo "  When agy is ready, type /quit here and Phosphor checks the connection."
                echo
                agy
                """)
        case "grok":
            // Absolute path on purpose: a shell function named `grok` (e.g. an API-key wrapper)
            // must not shadow the CLI's own login.
            guard let bin = have("grok") else {
                return Plan(title: "Grok CLI not found", script: "echo 'Install the Grok CLI from xAI, then press Connect again.'; exit 1")
            }
            return Plan(title: "Sign in to Grok", script: "\"\(bin)\" login")
        case "copilot":
            let bin = have("gh")
            return Plan(title: "Sign in to GitHub (Copilot)", script: """
                \(bin == nil ? install("GitHub CLI", brewPkg: "gh", npmPkg: nil) : ":")
                gh auth login --hostname github.com --web --git-protocol https
                """)
        case "gemini":
            let bin = have("gemini")
            return Plan(title: "Sign in to Gemini CLI", script: """
                \(bin == nil ? install("Gemini CLI", brewPkg: nil, npmPkg: "@google/gemini-cli") : ":")
                echo
                echo "  Choose Sign in with Google. Phosphor does not see the password."
                echo
                gemini
                """)
        case "muse":
            // Meta's own installer (checks the launcher's sha256) puts `muse` in ~/.local/bin.
            // `muse login` is a device-code flow: it shows a code, you approve it in the browser.
            let bin = have("muse")
            return Plan(title: "Sign in to Muse Code", script: """
                \(bin == nil ? "curl -fsSL https://dev.meta.ai/install.sh | bash || exit 1" : ":")
                export PATH="$HOME/.local/bin:$PATH"
                echo
                echo "  Open the link, check the code matches, and press Approve in the browser."
                echo "  Nothing happens until you press Approve."
                echo
                muse login
                """)
        default:
            return nil
        }
    }

    enum Started { case opened, alreadyOpen, unsupported }

    /// Opens Terminal running the plan, unless that sign-in is already open (then it's brought
    /// to the front instead of opening a second window).
    static func start(_ id: String, name: String) -> Started {
        if isRunning(id) {
            NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Terminal").first?.activate()
            return .alreadyOpen
        }
        guard let plan = plan(for: id) else { return .unsupported }
        let fm = FileManager.default
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        try? fm.removeItem(at: url(id, "failed"))
        let q = { (u: URL) in "\"" + u.path + "\"" }
        let work = dir.appendingPathComponent("workspace")
        let phosphor = Bundle.main.executablePath ?? CommandLine.arguments[0]
        // Each step is visible; nothing is hidden from the user. The CLI exiting proves nothing,
        // so the script ends by asking Phosphor itself to read the usage with the new login.
        let body = """
            #!/bin/zsh -l
            echo $$ > \(q(url(id, "pid")))
            trap 'rm -f \(q(url(id, "pid")))' EXIT
            # Run from an empty folder: agent CLIs ask whether to trust the current directory,
            # and that question shouldn't be about the user's home folder.
            mkdir -p \(q(work)) && cd \(q(work))
            clear
            print -P "%B\(plan.title)%b  ·  started by Phosphor"
            echo
            (
            \(plan.script)
            )
            echo
            echo "Checking that \(name) is really connected…"
            for i in 1 2 3 4; do
              out="$(\(q(URL(fileURLWithPath: phosphor))) --check \(id) 2>&1)" && {
                print -P "%B$out%b"; echo; echo "You can close this window."; exit 0; }
              sleep 3
            done
            print -r -- "$out" > \(q(url(id, "failed")))
            print -P "%B$out%b"
            echo
            echo "Not connected yet. Press Connect in Phosphor to try again."
            """
        do {
            let file = url(id, "command")
            try body.write(to: file, atomically: true, encoding: .utf8)
            try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: file.path)
            try Date().description.write(to: url(id, "started"), atomically: true, encoding: .utf8)
            NSWorkspace.shared.open(file)
        } catch { return .unsupported }
        return .opened
    }

    private static func url(_ id: String, _ ext: String) -> URL { dir.appendingPathComponent("\(id).\(ext)") }

    /// The sign-in window for `id` is still running (its script wrote a pid and hasn't exited).
    static func isRunning(_ id: String) -> Bool {
        guard let text = try? String(contentsOf: url(id, "pid"), encoding: .utf8),
              let pid = pid_t(text.trimmingCharacters(in: .whitespacesAndNewlines)) else { return false }
        if kill(pid, 0) == 0 { return true }
        try? FileManager.default.removeItem(at: url(id, "pid"))   // stale
        return false
    }

    /// The reason the post-sign-in check failed, once the script has given up.
    static func failure(_ id: String) -> String? {
        (try? String(contentsOf: url(id, "failed"), encoding: .utf8))?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "✗ ", with: "")
    }

    /// Providers with a sign-in started in the last 15 minutes; Phosphor polls them quickly.
    static var pending: [String] {
        let fm = FileManager.default
        let files = (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        return files.filter { $0.pathExtension == "started" }.compactMap { url in
            let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
            if Date().timeIntervalSince(date) > 900 { try? fm.removeItem(at: url); return nil }
            return url.deletingPathExtension().lastPathComponent
        }
    }

    static func finish(_ id: String) {
        try? FileManager.default.removeItem(at: url(id, "started"))
        try? FileManager.default.removeItem(at: url(id, "failed"))
    }

    /// Opens the official key page and a secure field. The key is stored only after one
    /// documented call accepts it, and it is never drawn.
    @MainActor
    static func editKey(_ id: String, saved: @escaping () -> Void) {
        guard let spec = ProviderCatalog.spec(id) else { return }
        if case .apiKey(let raw, _) = ServiceConnect.kind(for: id), let page = URL(string: raw) {
            NSWorkspace.shared.open(page)
        }
        let alert = NSAlert()
        alert.messageText = spec.name
        alert.informativeText = id == "higgsfield" ? T.t("menu.higgsfieldHelp") : T.t("menu.keyHelp")
        alert.addButton(withTitle: T.t("menu.githubSave"))
        alert.addButton(withTitle: T.t("menu.githubCancel"))
        let field = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 320, height: 24))
        alert.accessoryView = field
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let secret = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        field.stringValue = ""
        guard !secret.isEmpty else { return }
        Task { @MainActor in
            do {
                try await APIKeys.store(spec, secret: secret)
            } catch {
                noteFailure("Could not save the key.")
                return
            }
            if let why = await KeyCheck.validate(id: id, token: secret) {
                await APIKeys.delete(spec)
                noteFailure(why)
                return
            }
            Prefs.shared.setDisplay(id, .always)
            saved()
        }
    }

    @MainActor
    static func editSubscription(_ id: String, saved: @escaping () -> Void) {
        guard let spec = ProviderCatalog.spec(id) else { return }
        let alert = NSAlert()
        alert.messageText = spec.name
        alert.informativeText = T.t("menu.planHelp")
        alert.addButton(withTitle: T.t("menu.githubSave"))
        alert.addButton(withTitle: T.t("menu.githubCancel"))
        let note = Prefs.shared.subscription(for: id)
        let plan = NSTextField(frame: NSRect(x: 0, y: 28, width: 320, height: 24))
        plan.placeholderString = T.t("menu.planName")
        plan.stringValue = note.plan
        let renewal = NSTextField(frame: NSRect(x: 0, y: 0, width: 320, height: 24))
        renewal.placeholderString = T.t("menu.renewalDate")
        renewal.stringValue = note.renewal
        let box = NSView(frame: NSRect(x: 0, y: 0, width: 320, height: 52))
        box.addSubview(plan)
        box.addSubview(renewal)
        alert.accessoryView = box
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        Prefs.shared.setSubscription(id: id, plan: plan.stringValue, renewal: renewal.stringValue)
        Prefs.shared.setDisplay(id, .always)
        saved()
    }

    @MainActor
    private static func noteFailure(_ message: String) {
        let alert = NSAlert()
        alert.messageText = message
        alert.informativeText = T.t("connect.keyRejected")
        alert.addButton(withTitle: T.t("menu.githubCancel"))
        alert.runModal()
    }
}

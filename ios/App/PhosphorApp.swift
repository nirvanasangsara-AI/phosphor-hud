import SwiftUI
import WidgetKit

@main
struct PhosphorApp: App {
    var body: some Scene {
        WindowGroup { PhoneUsageView() }
    }
}

private struct PhoneUsageView: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var model = PhoneUsageModel()
    @State private var host = ""
    @State private var port = String(PhoneSyncProtocol.defaultPort)
    @State private var code = ""
    @State private var presentingScanner = false
    @State private var scannedPairing: PairingRequest?

    var body: some View {
        NavigationStack {
            List {
                if let pairing = model.pairing {
                    Section("Desktop") {
                        LabeledContent("Connected to", value: model.snapshot?.hostName ?? pairing.endpoint.host)
                        if let date = model.snapshot?.generationDate {
                            HStack {
                                Text("Snapshot age")
                                Spacer()
                                Text(date, style: .relative).foregroundStyle(.secondary)
                            }
                        }
                    }
                    Section("Usage") {
                        if let rows = model.snapshot?.rows, !rows.isEmpty {
                            ForEach(rows, id: \.id) { row in
                                UsageRowView(row: row)
                            }
                        } else {
                            Text(model.snapshot == nil ? "No snapshot yet." : "The desktop has no usage rows yet.")
                                .foregroundStyle(.secondary)
                        }
                    }
                    Section {
                        Button("Refresh") { Task { await model.refresh() } }
                        Button("Forget Desktop", role: .destructive) { model.forget() }
                    }
                    .disabled(model.busy)
                } else {
                    Section {
                        TextField("IPv4 address", text: $host)
                            .keyboardType(.numbersAndPunctuation)
                            .textContentType(.URL)
                            .autocorrectionDisabled()
                        TextField("Port", text: $port)
                            .keyboardType(.numberPad)
                        TextField("6-digit code", text: $code)
                            .keyboardType(.numberPad)
                        Button("Pair") {
                            Task {
                                if await model.pair(host: host, port: port, code: code) { code = "" }
                            }
                        }
                        Button("Scan QR Code", systemImage: "qrcode.viewfinder") {
                            presentingScanner = true
                        }
                    } header: {
                        Text("Pair a Desktop")
                    } footer: {
                        Text("Enable Phone sync in Phosphor on your Mac or Windows PC, join the same trusted Wi-Fi, and use the address, port, and code shown there.")
                    }
                    .disabled(model.busy)
                }

                if let error = model.error {
                    Text(error).foregroundStyle(.red)
                }
                if model.busy { ProgressView() }
                if let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String {
                    Section {
                        EmptyView()
                    } footer: {
                        Text("Phosphor \(version)")
                    }
                }
            }
            .navigationTitle("Phosphor")
            .refreshable { await model.refresh() }
        }
        .task(id: scenePhase) {
            if scenePhase == .active { await model.refresh() }
        }
        .onOpenURL(perform: reviewPairingLink)
        .sheet(isPresented: $presentingScanner, onDismiss: showScannedPairing) {
            PairingScanner { result in
                if let url = URL(string: result) {
                    do { scannedPairing = try PairingRequest(link: url) }
                    catch { model.error = error.localizedDescription }
                } else {
                    model.error = SyncError.invalidLink.localizedDescription
                }
                presentingScanner = false
            }
        }
    }

    private func reviewPairingLink(_ url: URL) {
        guard !model.busy, model.pairing == nil else { return }
        do {
            scannedPairing = try PairingRequest(link: url)
            showScannedPairing()
        } catch {
            model.error = error.localizedDescription
        }
    }

    private func showScannedPairing() {
        guard let input = scannedPairing else { return }
        host = input.endpoint.host
        port = String(input.endpoint.port)
        code = input.code
        scannedPairing = nil
        model.error = nil
    }
}

@MainActor
@Observable
private final class PhoneUsageModel {
    private let store = SyncStore()
    private let client = SyncClient()
    var pairing: DesktopPairing?
    var snapshot: PhoneSnapshot?
    var error: String?
    var busy = false

    func pair(host: String, port: String, code: String) async -> Bool {
        guard !busy, pairing == nil else { return false }
        busy = true
        error = nil
        defer { busy = false }
        do {
            guard let port = UInt16(port.trimmingCharacters(in: .whitespacesAndNewlines)) else {
                throw SyncError.invalidAddress
            }
            let endpoint = try DesktopEndpoint(host: host, port: port)
            let input = try PairingRequest(endpoint: endpoint, code: code)
            let pairing = try await client.pair(input)
            try store.setPairing(pairing)
            self.pairing = pairing
        } catch {
            self.error = error.localizedDescription
            return false
        }
        await fetch()
        return true
    }

    func refresh() async {
        guard !busy else { return }
        busy = true
        error = nil
        defer { busy = false }
        do {
            pairing = try store.pairing()
            snapshot = pairing.flatMap { store.snapshot(for: $0) }
        } catch {
            self.error = error.localizedDescription
            return
        }
        if pairing != nil { await fetch() }
    }

    func forget() {
        do {
            try store.forget()
            pairing = nil
            snapshot = nil
            error = nil
            WidgetCenter.shared.reloadAllTimelines()
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func fetch() async {
        guard let pairing else { return }
        do {
            let snapshot = try await client.snapshot(for: pairing)
            self.snapshot = snapshot
            try store.save(snapshot, for: pairing)
        } catch {
            self.error = error.localizedDescription
        }
        WidgetCenter.shared.reloadAllTimelines()
    }
}

private struct UsageRowView: View {
    let row: PhoneRow

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text([row.name, row.plan].compactMap { $0 }.joined(separator: " · "))
                .font(.headline)
            ForEach(Array(row.windows.enumerated()), id: \.offset) { _, window in
                VStack(alignment: .leading, spacing: 4) {
                    LabeledContent {
                        Text(window.usageText)
                        if window.warns {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(.orange)
                                .accessibilityLabel("Usage warning")
                        }
                    } label: {
                        Text(window.label)
                    }
                    if let progress = window.progress {
                        ProgressView(value: progress).tint(row.tint)
                    }
                    if let reset = window.resetsIn { Text("Resets in \(reset)") }
                    if let forecast = window.forecastText { Text(forecast) }
                    if window.progress != nil, let amount = window.amount { Text(amount) }
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }
}

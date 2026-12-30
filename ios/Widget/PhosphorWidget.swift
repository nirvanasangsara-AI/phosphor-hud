import SwiftUI
import WidgetKit

private struct UsageEntry: TimelineEntry {
    let date: Date
    let isPaired: Bool
    let snapshot: PhoneSnapshot?
}

private struct UsageProvider: TimelineProvider {
    private let store = SyncStore()
    private let client = SyncClient()
    private let refreshInterval: TimeInterval = 15 * 60

    func placeholder(in context: Context) -> UsageEntry { sample }

    func getSnapshot(in context: Context, completion: @escaping (UsageEntry) -> Void) {
        if context.isPreview {
            completion(sample)
        } else {
            let pairing = try? store.pairing()
            completion(UsageEntry(date: .now, isPaired: pairing != nil, snapshot: pairing.flatMap { store.snapshot(for: $0) }))
        }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<UsageEntry>) -> Void) {
        Task {
            if let pairing = try? store.pairing(),
               let snapshot = try? await client.snapshot(for: pairing) {
                try? store.save(snapshot, for: pairing)
            }
            let pairing = try? store.pairing()
            let now = Date()
            let entry = UsageEntry(date: now, isPaired: pairing != nil, snapshot: pairing.flatMap { store.snapshot(for: $0) })
            completion(Timeline(entries: [entry], policy: .after(now.addingTimeInterval(refreshInterval))))
        }
    }

    private var sample: UsageEntry {
        let now = Date()
        let rows = [
            PhoneRow(id: "claude", name: "Claude Code", monogram: "C", color: "#D97757", plan: "Max", status: "ok",
                     windows: [PhoneWindow(label: "5H", usedPercent: 62, kind: "quota")])
        ]
        return UsageEntry(date: now, isPaired: true,
                          snapshot: PhoneSnapshot(generatedAt: ISO8601DateFormatter().string(from: now),
                                                  hostName: "Preview", rows: rows))
    }
}

private struct UsageWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: UsageEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("Phosphor", systemImage: "chart.bar.fill")
                .font(.headline)
                .lineLimit(1)

            if let rows = entry.snapshot?.rows, !rows.isEmpty {
                ForEach(rows.prefix(family == .systemSmall ? 2 : 3), id: \.id) { row in
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(row.name).lineLimit(1)
                        Spacer(minLength: 2)
                        if let window = row.windows.first {
                            Text("\(window.label) \(window.usageText)")
                                .monospacedDigit()
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                                .foregroundStyle(window.warns ? .orange : Color.secondary)
                        }
                    }
                    .font(.caption)
                }
            } else {
                Text(entry.isPaired ? (entry.snapshot == nil ? "Waiting for a snapshot" : "No usage rows yet") : "Open Phosphor to pair")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 0)
            if let date = entry.snapshot?.generationDate {
                HStack(spacing: 4) {
                    Image(systemName: "clock")
                    Text(date, style: .relative)
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
                .accessibilityLabel("Snapshot age")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .containerBackground(.fill.tertiary, for: .widget)
    }
}

@main
struct PhosphorWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "PhosphorUsage", provider: UsageProvider()) { entry in
            UsageWidgetView(entry: entry)
        }
        .configurationDisplayName("Phosphor Usage")
        .description("See usage from your paired Mac or Windows PC.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

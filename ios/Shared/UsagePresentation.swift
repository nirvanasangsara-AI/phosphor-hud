import SwiftUI

extension PhoneSnapshot {
    var generationDate: Date? { ISO8601DateFormatter().date(from: generatedAt) }
}

extension PhoneWindow {
    var usageText: String {
        if progress == nil, let amount { return amount }
        return (usedPercent / 100).formatted(.percent.precision(.fractionLength(0)))
    }

    var progress: Double? {
        // Snapshot v1 uses zero for balances without a total and doesn't send the total separately.
        guard kind != "meter", !(kind == "balance" && usedPercent == 0) else { return nil }
        return min(max(usedPercent, 0), 100) / 100
    }
}

extension PhoneRow {
    var tint: Color {
        guard color.count == 7, color.hasPrefix("#"), let value = UInt32(color.dropFirst(), radix: 16) else {
            return .accentColor
        }
        return Color(red: Double(value >> 16) / 255, green: Double((value >> 8) & 255) / 255,
                     blue: Double(value & 255) / 255)
    }
}

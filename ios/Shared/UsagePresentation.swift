import SwiftUI

extension PhoneSnapshot {
    var generationDate: Date? { ISO8601DateFormatter().date(from: generatedAt) }
}

extension PhoneWindow {
    var usageText: String {
        let percent = (usedPercent / 100).formatted(.percent.precision(.fractionLength(0)))
        if kind == "meter", let amount { return amount }
        return percent
    }

    var progress: Double { min(max(usedPercent, 0), 100) / 100 }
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

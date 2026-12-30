import Foundation

/// Official plan names. Services still send the old ids after a rename.
public enum PlanNames {
    /// `default_claude_max_20x` is Ultra. `default_claude_max_5x` is Max.
    /// A bare `max` without a tier stays Max.
    public static func claude(subscriptionType: String?, rateLimitTier: String?) -> String? {
        let tier = normalize(rateLimitTier)
        if tier.contains("max_20x") || tier.contains("max20x") { return "Ultra" }
        if tier.contains("max_5x") || tier.contains("max5x") { return "Max" }
        let kind = normalize(subscriptionType).replacingOccurrences(of: "claude_", with: "")
        switch kind {
        case "ultra": return "Ultra"
        case "max": return "Max"
        case "pro": return "Pro"
        case "team": return "Team"
        case "enterprise": return "Enterprise"
        case "": return nil
        default: return title(kind)
        }
    }

    /// GitHub still sends `individual` for Copilot Pro.
    public static func copilot(plan: String?, sku: String?) -> String? {
        if sku?.lowercased().hasPrefix("free") == true { return "Free" }
        switch normalize(plan) {
        case "individual", "pro": return "Pro"
        case "pro_plus", "proplus", "pro+": return "Pro+"
        case "business": return "Business"
        case "enterprise": return "Enterprise"
        case "free": return "Free"
        case "": return nil
        default: return plan.map(title)
        }
    }

    /// Keep SuperGrok as written. `capitalized` turns it into "Supergrok".
    public static func grok(_ tier: String?) -> String? {
        let raw = tier?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if raw.isEmpty { return nil }
        switch normalize(raw).replacingOccurrences(of: "_", with: "") {
        case "supergrok": return "SuperGrok"
        case "supergrokheavy": return "SuperGrok Heavy"
        default: return raw
        }
    }

    private static func normalize(_ raw: String?) -> String {
        (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            .replacingOccurrences(of: "-", with: "_")
    }

    private static func title(_ raw: String) -> String {
        guard let first = raw.first else { return raw }
        return first.uppercased() + raw.dropFirst()
    }
}

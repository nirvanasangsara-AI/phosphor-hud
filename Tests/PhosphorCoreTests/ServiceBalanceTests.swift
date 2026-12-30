import Foundation
import Testing
@testable import PhosphorCore

@Suite struct ServiceBalanceTests {
    @Test func elevenLabsUsesCharactersAndResetAndDropsNothingIdentifying() {
        let reading = ServiceBalances.elevenLabs([
            "tier": "starter",
            "character_count": 1000,
            "character_limit": 10000,
            "next_character_count_reset_unix": 1_738_356_858,
            "workspace_id": "ws-secret",
        ])
        #expect(reading.plan == "starter")
        let chars = reading.windows.first { $0.label == "CHARS" }
        #expect(chars?.left == 9000)
        #expect(chars?.total == 10000)
        #expect(chars?.resetsAt != nil)
        let dump = reading.windows.map(\.note).joined(separator: " ")
        #expect(!dump.contains("ws-secret"))
        #expect(!ServiceBalances.containsAccountIdentifier(dump))
    }

    @Test func manusTreatsTotalCreditsAsTheBalance() {
        let reading = ServiceBalances.manus([
            "ok": true,
            "request_id": "req-secret",
            "total_credits": 1500,
            "next_refresh_time": "1767225600",
            "current_period_end": "0",
        ])
        #expect(reading.windows.first { $0.label == "CREDITS" }?.left == 1500)
        #expect(reading.windows.contains { $0.label == "REFRESH" && $0.resetsAt != nil })
        #expect(!reading.windows.contains { $0.label == "PERIOD" })
        #expect(!reading.windows.map(\.note).joined().contains("req-secret"))
    }

    @Test func deepSeekReadsStringBalancesAndHasNoReset() {
        let reading = ServiceBalances.deepSeek([
            "is_available": true,
            "balance_infos": [["currency": "USD", "total_balance": "110.00"]],
        ])
        #expect(reading.windows.first { $0.label == "USD" }?.left == 110)
        #expect(reading.windows.contains { $0.note == "reset unavailable" })
    }

    @Test func heyGenWalletIgnoresTheEmail() {
        let reading = ServiceBalances.heyGen([
            "data": [
                "email": "person@example.com",
                "username": "user_abc",
                "billing_type": "wallet",
                "wallet": ["currency": "usd", "remaining_balance": 12.5],
            ],
        ])
        #expect(reading.windows.first?.left == 12.5)
        #expect(reading.windows.first?.unit == "usd")
        let dump = "\(reading.plan ?? "") " + reading.windows.map(\.note).joined(separator: " ")
        #expect(!dump.contains("person@example.com"))
        #expect(!dump.contains("user_abc"))
    }

    @Test func liveAvatarReadsCreditsLeft() {
        let reading = ServiceBalances.liveAvatar(["data": ["credits_left": "42.5"]])
        #expect(reading.windows.first?.left == 42.5)
    }

    @Test func higgsfieldSumsCostAndDoesNotShowTheKeyIdOrACreditBalance() {
        let reading = ServiceBalances.higgsfield([
            "time_series": [[
                "results": [[
                    "model": "soul",
                    "cost": "1.50",
                    "auth_method": "3f0c8a2e-5b7d-4e19-9a61-2c4d8e7f1a90",
                ]],
            ]],
        ])
        #expect(reading.windows.first { $0.label == "USAGE" }?.used == 1.5)
        #expect(reading.windows.contains { $0.note == "credit balance unavailable" })
        let dump = reading.windows.map(\.note).joined(separator: " ")
        #expect(!dump.contains("3f0c8a2e"))
    }

    @Test func aSubscriptionNoteHasNoLiveNumbers() {
        let reading = ServiceBalances.subscription(plan: "Pro", renewal: "2026-12-15")
        #expect(reading.plan == "Pro")
        #expect(reading.windows.contains { $0.note == "live numbers unavailable" })
        #expect(reading.windows.contains { $0.note == "2026-12-15" })
        #expect(reading.windows.first { $0.label == "RENEW" }?.resetsAt != nil)
        let leaked = ServiceBalances.subscription(plan: "a@b.co", renewal: "org-1")
        #expect(leaked.plan == nil)
        #expect(leaked.windows.contains { $0.note == "renewal date not set" })
    }
}

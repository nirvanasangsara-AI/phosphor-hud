import Testing
@testable import PhosphorCore

@Suite struct PlanNameTests {
    @Test func claudeMax20xIsUltraAndMax5xIsMax() {
        #expect(PlanNames.claude(subscriptionType: "max", rateLimitTier: "default_claude_max_20x") == "Ultra")
        #expect(PlanNames.claude(subscriptionType: "claude_max", rateLimitTier: "default_claude_max_5x") == "Max")
        #expect(PlanNames.claude(subscriptionType: "max", rateLimitTier: "claude-max-20x") == "Ultra")
        #expect(PlanNames.claude(subscriptionType: "max", rateLimitTier: nil) == "Max")
        #expect(PlanNames.claude(subscriptionType: "pro", rateLimitTier: nil) == "Pro")
    }

    @Test func copilotIndividualIsProAndGrokKeepsItsName() {
        #expect(PlanNames.copilot(plan: "individual", sku: nil) == "Pro")
        #expect(PlanNames.copilot(plan: "business", sku: nil) == "Business")
        #expect(PlanNames.copilot(plan: "pro", sku: "free_limited_copilot") == "Free")
        #expect(PlanNames.grok("SuperGrok") == "SuperGrok")
        #expect(PlanNames.grok("supergrok_heavy") == "SuperGrok Heavy")
    }
}

import Foundation
import Testing
@testable import PhosphorCore

@Suite struct DevinUsageTests {
    private var calendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        return cal
    }

    private var now: Date { Date(timeIntervalSince1970: 1_764_547_200) } // 2025-12-01 00:00 UTC

    @Test func v3SessionsSumACUAndDropIdentifiers() {
        let today = now.timeIntervalSince1970 - 3600
        let older = now.timeIntervalSince1970 - 5 * 86_400
        let ancient = now.timeIntervalSince1970 - 40 * 86_400
        let sessions: [[String: Any]] = [
            ["session_id": "devin-aaa", "org_id": "org-secret", "requesting_user_email": "person@example.com",
             "created_at": today, "acus_consumed": 3.5],
            ["session_id": "devin-bbb", "created_at": older, "acus_consumed": 1],
            ["session_id": "devin-ccc", "created_at": ancient, "acus_consumed": 99],
        ]
        let reading = DevinUsage.reading(sessions: sessions, now: now, calendar: calendar, reportsACU: true, planLimit: 500)
        #expect(reading.sessionsToday == 1)
        #expect(reading.sessions14Days == 2)
        #expect(reading.acuToday == 3.5)
        #expect(reading.acu14Days == 4.5)
        #expect(reading.planLimit == 500)
        #expect(reading.planRemaining == nil)
        #expect(reading.resetsAt == nil)
        let lines = DevinUsage.publicLines(reading).joined(separator: "\n")
        #expect(lines.contains("sessions today 1"))
        #expect(lines.contains("acu today 3.50"))
        #expect(lines.contains("plan remaining unavailable"))
        #expect(lines.contains("billing reset unavailable"))
        #expect(!DevinUsage.containsAccountIdentifier(lines))
        #expect(!lines.contains("person@example.com"))
        #expect(!lines.contains("org-secret"))
        #expect(!lines.contains("devin-aaa"))
    }

    @Test func v1ListHasSessionsButNotACU() {
        let object: [String: Any] = [
            "sessions": [
                ["session_id": "devin-1", "requesting_user_email": "a@b.co",
                 "created_at": "2025-12-01T00:30:00Z", "status": "working"],
            ]
        ]
        let items = DevinUsage.sessionItems(object)
        let reading = DevinUsage.reading(sessions: items, now: Date(timeIntervalSince1970: 1_764_550_000),
                                         calendar: calendar, reportsACU: false)
        #expect(reading.sessionsToday == 1)
        #expect(reading.acuToday == nil)
        let lines = DevinUsage.publicLines(reading).joined(separator: " ")
        #expect(lines.contains("acu today unavailable"))
        #expect(!DevinUsage.containsAccountIdentifier(lines))
    }

    @Test func selfPayloadYieldsAnOrgIDThatDisplayTextNeverIncludes() {
        let object = ["principal_type": "pat_user", "devin_sessions_org_id": "org-hidden", "api_key_name": "laptop"]
        #expect(DevinUsage.sessionsOrgID(object) == "org-hidden")
        let reading = DevinUsage.reading(sessions: [], now: now, calendar: calendar, reportsACU: true)
        #expect(reading.sessionsToday == 0)
        #expect(reading.acuToday == 0)
        #expect(!DevinUsage.publicLines(reading).joined().contains("org-hidden"))
        #expect(DevinUsage.planLimit(from: ["items": [["cycle_acu_limit": 80], ["cycle_acu_limit": 20]]]) == 80)
    }
}

import Foundation
import Testing
@testable import PhosphorCore

@Suite struct PRRankTests {
    @Test func elevenIsFifteenPercentAndTwentyIsEightPointFive() {
        let table = PRRankTable.bundled
        #expect(table.builtAt == "2026-11-28")
        #expect(PRRankTable.asOf(table.builtAt) == "11/28")
        #expect(PRRankTable.fetchURL(pref: "  ") == PRRankTable.publishedURL)
        #expect(PRRankTable.publishedURL == "https://github.com/nirvanasangsara-AI/phosphor-hud/releases/download/rank-data/rank.json")
        #expect(table.period == "2026-11-21..27 UTC")
        let eleven = table.line(publicCount: 11)!
        #expect(eleven.label == .percent("15"))
        #expect(eleven.nextPercent == 10)
        #expect(eleven.nextPerWeek == 17)
        #expect(eleven.more == 6)

        let twenty = table.line(publicCount: 20)!
        #expect(twenty.label == .percent("8.5"))
        #expect(twenty.nextPercent == 5)
        #expect(twenty.nextPerWeek == 35)
        #expect(twenty.more == 15)
    }

    @Test func edgesHideOrUseTheFixedPhrases() {
        let table = PRRankTable.bundled
        #expect(table.line(publicCount: 0) == nil)
        #expect(table.line(publicCount: 100)?.label == .percent("1.3"))
        #expect(table.line(publicCount: 101)?.label == .aroundOne)
        #expect(table.line(publicCount: 117)?.label == .aroundOne)
        #expect(table.line(publicCount: 117)?.more == 1)
        #expect(table.line(publicCount: 118)?.label == .withinOne)
        #expect(table.line(publicCount: 118)?.nextPercent == nil)
        #expect(table.shares.count == 100)
        #expect(table.shares[0].topShare == 1)
        #expect(table.milestones.map(\.perWeek) == [17, 35, 72, 118])
        #expect(table.korea == nil)
        #expect(table.worldAuthors == nil)
    }

    @Test func aKoreaSliceWithoutCoverageDoesNotSupplyShares() throws {
        let json = """
        {"window":"7d","builtAt":"2026-12-01","period":"2026-11-24..30 UTC","bundled":false,"source":"test","shares":[{"n":1,"topShare":1}],"milestones":[{"topPercent":1,"perWeek":118}],"worldAuthors":1000,"korea":{"authors":4,"lookedUp":40,"coverage":0.04,"ready":false,"shares":null,"milestones":null}}
        """.data(using: .utf8)!
        let table = try #require(PRRankTable.decode(json))
        #expect(table.worldAuthors == 1000)
        #expect(table.korea?.ready == false)
        #expect(table.korea?.authors == 4)
        #expect(table.korea?.shares == nil)
        #expect(table.line(publicCount: 1)?.label == .percent("100"))
    }

    @Test func workerSnapshotMatchesTheBundledTable() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("workers/pr-rank/snapshot/rank.json")
        let data = try Data(contentsOf: url)
        let file = try #require(try PRRankTable.decode(data))
        #expect(file == .bundled)
    }
}

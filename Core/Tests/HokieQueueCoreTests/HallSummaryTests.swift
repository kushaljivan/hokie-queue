import Testing
import Foundation
@testable import HokieQueueCore

private func hallSnapshot() -> Snapshot {
    let spots = [
        Spot(id: "squires", name: "Squires", category: .dining, display: .minutes, isHall: true),
        Spot(id: "a", name: "A", category: .dining, display: .minutes, parentId: "squires", sortOrder: 3),
        Spot(id: "b", name: "B", category: .dining, display: .minutes, parentId: "squires", sortOrder: 1),
        Spot(id: "c", name: "C", category: .dining, display: .minutes, parentId: "squires", sortOrder: 2),
        Spot(id: "closed", name: "Closed", category: .dining, display: .minutes, parentId: "squires", sortOrder: 4),
        Spot(id: "off", name: "Off", category: .dining, display: .minutes, parentId: "squires", sortOrder: 0, active: false),
        Spot(id: "tie", name: "Tie", category: .dining, display: .minutes, parentId: "squires", sortOrder: 5),
    ]
    let open = ["a", "b", "c", "tie"].map { OpenPeriod(spotId: $0, weekday: 3, opensMin: 600, closesMin: 1200) }
    let ests = [est("a", 3, 720, 14), est("b", 3, 720, 3), est("c", 3, 720, 8), est("tie", 3, 720, 3)]
    return Snapshot(spots: spots, periods: open, estimates: ests, gameDays: [], gym: [], fetchedAt: et(2027, 3, 9, 12, 0))
}

@Test func test_hall_summary_range_and_shortest() {
    let e = EstimateEngine(snapshot: hallSnapshot())
    let s = e.hallSummary("squires", at: et(2027, 3, 9, 12, 0))
    #expect(s.openCount == 4)
    #expect(s.minMinutes == 3)
    #expect(s.maxMinutes == 14)
    #expect(s.shortest?.id == "b")  // earliest sortOrder on tie
    #expect(e.venues(of: "squires").map(\.id) == ["b", "c", "a", "closed", "tie"])
}

@Test func test_hall_all_closed() {
    let e = EstimateEngine(snapshot: hallSnapshot())
    let s = e.hallSummary("squires", at: et(2027, 3, 9, 23, 0))
    #expect(s.openCount == 0)
    #expect(s.minMinutes == nil && s.maxMinutes == nil && s.shortest == nil)
}

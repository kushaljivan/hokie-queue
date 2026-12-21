import Testing
import Foundation
@testable import HokieQueueCore

private let now = et(2027, 3, 9, 12, 10)

private func live(_ id: String, _ minutes: Int, samples: Int = 3, ago: TimeInterval) -> LiveTiming {
    LiveTiming(spotId: id, waitMinutes: minutes, sampleCount: samples, lastAt: now.addingTimeInterval(-ago * 60))
}

private func engine(_ timings: [LiveTiming], estimates: [Estimate] = [est("burger-37", 3, 720, 8), est("d2", 3, 720, 1)]) -> EstimateEngine {
    var s = fixture(estimates: estimates)
    s.liveTimings = Dictionary(uniqueKeysWithValues: timings.map { ($0.spotId, $0) })
    return EstimateEngine(snapshot: s)
}

@Test func test_live_within_30_min_wins() {
    let e = engine([live("burger-37", 15, ago: 6)])
    #expect(e.displayReading(for: "burger-37", at: now) == DisplayReading(reading: .minutes(15), source: .live(minutesAgo: 6)))
    #expect(e.reading(for: "burger-37", at: now) == .minutes(15))
    // Exactly 30 minutes still counts.
    #expect(engine([live("burger-37", 15, ago: 30)]).displayReading(for: "burger-37", at: now).source == .live(minutesAgo: 30))
}

@Test func test_live_31_min_old_falls_back_to_estimate() {
    let e = engine([live("burger-37", 15, ago: 31)])
    #expect(e.displayReading(for: "burger-37", at: now) == DisplayReading(reading: .minutes(8), source: .estimate))
}

@Test func test_live_far_in_future_is_ignored() {
    let e = engine([live("burger-37", 15, ago: -60)])
    #expect(e.displayReading(for: "burger-37", at: now).source == .estimate)
    // Small clock skew is tolerated (shown as just now).
    #expect(engine([live("burger-37", 15, ago: -2)]).displayReading(for: "burger-37", at: now).source == .live(minutesAgo: 0))
}

@Test func test_single_sample_outlier_ignored() {
    // Estimate 8: limit is max(24, 28) = 28.
    #expect(engine([live("burger-37", 29, samples: 1, ago: 5)]).displayReading(for: "burger-37", at: now).source == .estimate)
    #expect(engine([live("burger-37", 28, samples: 1, ago: 5)]).displayReading(for: "burger-37", at: now).reading == .minutes(28))
}

@Test func test_two_sample_outlier_accepted() {
    let e = engine([live("burger-37", 45, samples: 2, ago: 5)])
    #expect(e.displayReading(for: "burger-37", at: now) == DisplayReading(reading: .minutes(45), source: .live(minutesAgo: 5)))
}

@Test func test_live_without_estimate_is_used() {
    let e = engine([live("burger-37", 40, samples: 1, ago: 5)], estimates: [])
    #expect(e.displayReading(for: "burger-37", at: now) == DisplayReading(reading: .minutes(40), source: .live(minutesAgo: 5)))
}

@Test func test_closed_spot_ignores_live() {
    let late = et(2027, 3, 9, 21, 0)
    var s = fixture(estimates: [est("burger-37", 3, 720, 8)])
    s.liveTimings = ["burger-37": LiveTiming(spotId: "burger-37", waitMinutes: 5, sampleCount: 3, lastAt: late.addingTimeInterval(-60))]
    #expect(EstimateEngine(snapshot: s).displayReading(for: "burger-37", at: late) == DisplayReading(reading: .closed, source: .estimate))
}

@Test func test_busyness_spot_ignores_live() {
    let e = engine([live("d2", 20, ago: 2)])
    #expect(e.displayReading(for: "d2", at: now) == DisplayReading(reading: .busyness(.moderate), source: .estimate))
}

@Test func test_hall_summary_uses_live_venue_reading() {
    let spots = [
        Spot(id: "squires", name: "Squires", category: .dining, display: .minutes, isHall: true),
        Spot(id: "a", name: "A", category: .dining, display: .minutes, parentId: "squires", sortOrder: 1),
        Spot(id: "b", name: "B", category: .dining, display: .minutes, parentId: "squires", sortOrder: 2),
    ]
    let open = ["a", "b"].map { OpenPeriod(spotId: $0, weekday: 3, opensMin: 600, closesMin: 1200) }
    var s = Snapshot(spots: spots, periods: open, estimates: [est("a", 3, 720, 6), est("b", 3, 720, 9)],
                     gameDays: [], gym: [], fetchedAt: now)
    s.liveTimings = ["b": LiveTiming(spotId: "b", waitMinutes: 2, sampleCount: 2, lastAt: now.addingTimeInterval(-120))]
    let sum = EstimateEngine(snapshot: s).hallSummary("squires", at: now)
    #expect(sum.minMinutes == 2)
    #expect(sum.maxMinutes == 6)
    #expect(sum.shortest?.id == "b")
}

@Test func test_snapshot_without_live_timings_decodes_empty() throws {
    let s = fixture()
    var obj = try JSONSerialization.jsonObject(with: JSONEncoder().encode(s)) as! [String: Any]
    #expect(obj["liveTimings"] != nil)
    obj["liveTimings"] = nil
    let old = try JSONDecoder().decode(Snapshot.self, from: JSONSerialization.data(withJSONObject: obj))
    #expect(old.liveTimings.isEmpty)
    #expect(old.spots.count == s.spots.count)
}

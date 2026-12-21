import Testing
import Foundation
@testable import HokieQueueCore

struct SnapshotCacheTests {
    private func tempDir() -> URL {
        let d = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try! FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    @Test func test_cache_roundtrip() throws {
        let cache = SnapshotCache(directory: tempDir())
        let t = Date(timeIntervalSince1970: 1_800_000_000)
        let s = Snapshot(spots: [Spot(id: "a", name: "A", category: .dining, display: .minutes, parentId: "h")],
                         periods: [OpenPeriod(spotId: "a", weekday: 6, opensMin: 600, closesMin: 1500)],
                         estimates: [Estimate(spotId: "a", weekday: 6, slotStart: 660, value: 7, dayType: .gameDay)],
                         gameDays: ["2027-09-04"],
                         gym: [GymReading(spotId: "g", percent: 40, fetchedAt: t)], fetchedAt: t)
        try cache.save(s)
        let l = try #require(cache.load())
        #expect(l.spots == s.spots)
        #expect(l.periods[0].closesMin == 1500)
        #expect(l.estimates[0].dayType == .gameDay)
        #expect(l.gameDays == ["2027-09-04"])
        #expect(l.gym[0].percent == 40)
        #expect(abs(l.fetchedAt.timeIntervalSince(t)) < 1)
        #expect(abs(l.gym[0].fetchedAt.timeIntervalSince(t)) < 1)
    }

    @Test func test_cache_roundtrips_live_timings() throws {
        let cache = SnapshotCache(directory: tempDir())
        let t = Date(timeIntervalSince1970: 1_800_000_000)
        var s = Snapshot(spots: [], periods: [], estimates: [], gameDays: [], gym: [], fetchedAt: t)
        s.liveTimings = ["a": LiveTiming(spotId: "a", waitMinutes: 8, sampleCount: 2, lastAt: t)]
        try cache.save(s)
        let l = try #require(cache.load())
        #expect(l.liveTimings["a"]?.waitMinutes == 8)
        #expect(l.liveTimings["a"]?.sampleCount == 2)
        #expect(abs(l.liveTimings["a"]!.lastAt.timeIntervalSince(t)) < 1)
    }

    /// Caches written before live timings existed still load (with none).
    @Test func test_cache_loads_old_snapshot_without_live_timings() throws {
        let d = tempDir()
        let old = #"{"spots":[{"id":"a","name":"A","category":"dining","display":"minutes","isHall":false,"sortOrder":0,"active":true}],"periods":[],"estimates":[],"gameDays":["2027-09-04"],"gym":[],"fetchedAt":"2027-01-15T08:00:00Z"}"#
        try Data(old.utf8).write(to: d.appendingPathComponent("snapshot.json"))
        let l = try #require(SnapshotCache(directory: d).load())
        #expect(l.spots.map(\.id) == ["a"])
        #expect(l.liveTimings.isEmpty)
    }

    @Test func test_cache_load_missing_returns_nil() {
        #expect(SnapshotCache(directory: tempDir()).load() == nil)
    }

    @Test func test_cache_load_corrupt_returns_nil() throws {
        let d = tempDir()
        try Data("{not json".utf8).write(to: d.appendingPathComponent("snapshot.json"))
        #expect(SnapshotCache(directory: d).load() == nil)
    }
}

import Testing
import Foundation
@testable import HokieQueueCore

/// Build an Eastern date. 2027-03-09 is a Tuesday; 03-12 Fri; 03-13 Sat.
func et(_ y: Int, _ mo: Int, _ d: Int, _ h: Int, _ mi: Int) -> Date {
    var c = DateComponents(); c.year = y; c.month = mo; c.day = d; c.hour = h; c.minute = mi
    return Eastern.calendar.date(from: c)!
}

func fixture(estimates: [Estimate] = [], gameDays: Set<String> = [], gym: [GymReading] = [],
             gymHours: Bool = false) -> Snapshot {
    Snapshot.fixture(estimates: estimates, gameDays: gameDays, gym: gym, gymHours: gymHours)
}

func est(_ id: String, _ wd: Int, _ slot: Int, _ v: Int, _ t: DayType = .regular) -> Estimate {
    Estimate(spotId: id, weekday: wd, slotStart: slot, value: v, dayType: t)
}

@Test func test_minutes_for_current_slot() {
    let e = EstimateEngine(snapshot: fixture(estimates: [est("burger-37", 3, 720, 14)]))
    #expect(e.reading(for: "burger-37", at: et(2027, 3, 9, 12, 10)) == .minutes(14))
}

@Test func test_closed_outside_hours() {
    let e = EstimateEngine(snapshot: fixture(estimates: [est("burger-37", 3, 720, 14)]))
    #expect(e.reading(for: "burger-37", at: et(2027, 3, 9, 21, 0)) == .closed)
    #expect(!e.isOpen("burger-37", at: et(2027, 3, 9, 21, 0)))
}

@Test func test_after_midnight_uses_previous_service_day() {
    let e = EstimateEngine(snapshot: fixture(estimates: [est("sharkeys", 6, 1500, 25)]))
    #expect(e.reading(for: "sharkeys", at: et(2027, 3, 13, 1, 0)) == .minutes(25))
}

@Test func test_open_but_missing_slot_is_noEstimate() {
    let e = EstimateEngine(snapshot: fixture(estimates: [est("burger-37", 3, 720, 14)]))
    #expect(e.reading(for: "burger-37", at: et(2027, 3, 9, 10, 5)) == .noEstimate)
    #expect(e.reading(for: "nope", at: et(2027, 3, 9, 10, 5)) == .noEstimate)
}

@Test func test_game_day_override_then_fallback() {
    let e = EstimateEngine(snapshot: fixture(
        estimates: [est("burger-37", 3, 720, 14), est("burger-37", 3, 720, 30, .gameDay),
                    est("burger-37", 3, 735, 9)],
        gameDays: ["2027-03-09"]))
    #expect(e.reading(for: "burger-37", at: et(2027, 3, 9, 12, 0)) == .minutes(30))
    #expect(e.reading(for: "burger-37", at: et(2027, 3, 9, 12, 15)) == .minutes(9))
    // Same slot on a non-game day uses regular.
    #expect(e.reading(for: "burger-37", at: et(2027, 3, 16, 12, 0)) == .minutes(14))
}

@Test func test_busyness_spot() {
    let e = EstimateEngine(snapshot: fixture(estimates: [est("d2", 3, 720, 2), est("d2", 3, 735, 9)]))
    #expect(e.reading(for: "d2", at: et(2027, 3, 9, 12, 0)) == .busyness(.busy))
    #expect(e.reading(for: "d2", at: et(2027, 3, 9, 12, 15)) == .busyness(.busy)) // clamped
}

@Test func test_gym_fresh_stale_missing() {
    let now = et(2027, 3, 9, 12, 0)
    let fresh = EstimateEngine(snapshot: fixture(gym: [GymReading(spotId: "mccomas", percent: 72, fetchedAt: now.addingTimeInterval(-300))]))
    guard case .occupancy(let p, _, let stale) = fresh.reading(for: "mccomas", at: now) else { Issue.record("not occupancy"); return }
    #expect(p == 72); #expect(stale == false)
    let old = EstimateEngine(snapshot: fixture(gym: [GymReading(spotId: "mccomas", percent: 72, fetchedAt: now.addingTimeInterval(-1500))]))
    guard case .occupancy(_, _, let stale2) = old.reading(for: "mccomas", at: now) else { Issue.record("not occupancy"); return }
    #expect(stale2 == true)
    let none = EstimateEngine(snapshot: fixture())
    #expect(none.reading(for: "mccomas", at: now) == .liveUnavailable)
    #expect(none.curve(for: "mccomas", at: now).isEmpty)
}

@Test func test_curve_and_best_upcoming() {
    let e = EstimateEngine(snapshot: fixture(estimates: [
        est("burger-37", 3, 720, 14), est("burger-37", 3, 735, 9),
        est("burger-37", 3, 780, 3), est("burger-37", 3, 795, 3)]))
    let now = et(2027, 3, 9, 12, 10)
    #expect(e.curve(for: "burger-37", at: now).map(\.time.minute) == [720, 735, 780, 795])
    #expect(e.curve(for: "burger-37", at: now).first?.date == et(2027, 3, 9, 12, 0))
    #expect(e.bestUpcoming(for: "burger-37", at: now)?.time.minute == 780)
    #expect(e.bestUpcoming(for: "burger-37", at: et(2027, 3, 9, 13, 30)) == nil)
}

@Test func test_curve_when_closed_uses_today() {
    let e = EstimateEngine(snapshot: fixture(estimates: [est("burger-37", 3, 720, 14)]))
    #expect(e.curve(for: "burger-37", at: et(2027, 3, 9, 8, 0)).count == 1)
    #expect(e.bestUpcoming(for: "burger-37", at: et(2027, 3, 9, 8, 0))?.time.minute == 720)
}

@Test func test_gym_closed_outside_hours() {
    let now = et(2027, 3, 9, 3, 0)
    let r = GymReading(spotId: "mccomas", percent: 50, fetchedAt: now.addingTimeInterval(-60))
    let e = EstimateEngine(snapshot: fixture(gym: [r], gymHours: true))
    #expect(e.reading(for: "mccomas", at: now) == .closed)
    guard case .occupancy = e.reading(for: "mccomas", at: et(2027, 3, 9, 12, 0)) else { Issue.record("not occupancy"); return }
}

@Test func test_gym_without_hours_uses_reading() {
    let now = et(2027, 3, 9, 3, 0)
    let r = GymReading(spotId: "mccomas", percent: 50, fetchedAt: now.addingTimeInterval(-60))
    let e = EstimateEngine(snapshot: fixture(gym: [r]))
    guard case .occupancy(let p, _, _) = e.reading(for: "mccomas", at: now) else { Issue.record("not occupancy"); return }
    #expect(p == 50)
}

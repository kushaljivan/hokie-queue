import Testing
import Foundation
@testable import HokieQueueCore

private func freshDefaults() -> (UserDefaults, String) {
    let name = "test-\(UUID())"
    return (UserDefaults(suiteName: name)!, name)
}

private let start = et(2027, 3, 9, 12, 7)

private func timer(_ startedAt: Date = start, shown: Int? = 9) -> LineTimer {
    LineTimer(spotId: "burger-37", startedAt: startedAt, shownValue: shown, weekday: 3, slotStart: 720)
}

@Test func test_timer_elapsed() {
    let t = timer()
    #expect(t.elapsed(at: start) == 0)
    #expect(t.elapsed(at: start.addingTimeInterval(372)) == 372)
}

@Test func test_timer_expiry_after_3h() {
    let t = timer()
    #expect(LineTimer.maxAge == 3 * 3600)
    #expect(!t.isExpired(at: start.addingTimeInterval(3 * 3600)))
    #expect(t.isExpired(at: start.addingTimeInterval(3 * 3600 + 1)))
}

@Test func test_submission_bounds() {
    let t = timer()
    let id = UUID()
    #expect(t.submission(at: start.addingTimeInterval(19), installID: id) == nil)
    #expect(t.submission(at: start.addingTimeInterval(20), installID: id)?.waitSeconds == 20)
    #expect(t.submission(at: start.addingTimeInterval(3 * 3600), installID: id)?.waitSeconds == 10800)
    #expect(t.submission(at: start.addingTimeInterval(3 * 3600 + 1), installID: id) == nil)
    #expect(t.submission(at: start.addingTimeInterval(-60), installID: id) == nil)
}

@Test func test_submission_fields() throws {
    let id = UUID()
    let s = try #require(timer().submission(at: start.addingTimeInterval(480.4), installID: id))
    #expect(s == TimingSubmission(spotId: "burger-37", installId: id, startedAt: start, waitSeconds: 480,
                                  shownValue: 9, weekday: 3, slotStart: 720))
}

@Test func test_store_roundtrip_and_clear() {
    let (d, name) = freshDefaults(); defer { d.removePersistentDomain(forName: name) }
    let store = LineTimerStore(defaults: d)
    #expect(store.load(at: start) == nil)
    store.save(timer())
    #expect(LineTimerStore(defaults: d).load(at: start.addingTimeInterval(60)) == timer())
    store.clear()
    #expect(store.load(at: start) == nil)
}

@Test func test_store_drops_expired() {
    let (d, name) = freshDefaults(); defer { d.removePersistentDomain(forName: name) }
    let store = LineTimerStore(defaults: d)
    store.save(timer())
    #expect(store.load(at: start.addingTimeInterval(3 * 3600 + 1)) == nil)
    // Dropped for good: an earlier clock does not bring it back.
    #expect(store.load(at: start) == nil)
}

@Test func test_store_nil_shown_value_roundtrips() {
    let (d, name) = freshDefaults(); defer { d.removePersistentDomain(forName: name) }
    let store = LineTimerStore(defaults: d)
    store.save(timer(shown: nil))
    #expect(store.load(at: start)?.shownValue == nil)
    #expect(store.load(at: start)?.spotId == "burger-37")
}

@Test func test_engine_timer_weekday_slot_lunch() throws {
    let e = EstimateEngine(snapshot: fixture(estimates: [est("burger-37", 3, 720, 14)]))
    let t = try #require(e.lineTimer(for: "burger-37", at: start))
    #expect(t == LineTimer(spotId: "burger-37", startedAt: start, shownValue: 14, weekday: 3, slotStart: 720))
}

@Test func test_engine_timer_after_midnight_uses_service_day() throws {
    let e = EstimateEngine(snapshot: fixture(estimates: [est("sharkeys", 6, 1470, 25)]))
    let now = et(2027, 3, 13, 0, 30)   // Saturday 12:30 AM, Friday's service day
    let t = try #require(e.lineTimer(for: "sharkeys", at: now))
    #expect(t.weekday == 6)
    #expect(t.slotStart == 1470)
    #expect(t.shownValue == 25)
    // Same derivation as feedback.
    #expect(e.lastView(for: "sharkeys", at: now)?.weekday == t.weekday)
    #expect(e.lastView(for: "sharkeys", at: now)?.slotStart == t.slotStart)
}

@Test func test_engine_timer_no_estimate_has_nil_shown_value() throws {
    let e = EstimateEngine(snapshot: fixture())
    let t = try #require(e.lineTimer(for: "burger-37", at: start))
    #expect(t.shownValue == nil)
}

@Test func test_can_time_only_open_minutes_non_halls() {
    let e = EstimateEngine(snapshot: fixture(gymHours: true))
    #expect(e.canTime("burger-37", at: start))
    #expect(!e.canTime("burger-37", at: et(2027, 3, 9, 21, 0)))   // closed
    #expect(!e.canTime("d2", at: start))                           // busyness
    #expect(!e.canTime("mccomas", at: start))                      // gym
    #expect(!e.canTime("nope", at: start))
    #expect(e.lineTimer(for: "d2", at: start) == nil)
    let p = EstimateEngine(snapshot: .preview)
    #expect(!p.canTime("squires", at: Snapshot.previewNow))         // hall
    #expect(p.canTime("burger-37", at: Snapshot.previewNow))
}

@Test func test_timing_encodes_snake_case_keys() throws {
    let id = UUID()
    let started = Date(timeIntervalSince1970: 1_800_000_000.25)
    let s = TimingSubmission(spotId: "burger-37", installId: id, startedAt: started, waitSeconds: 372,
                             shownValue: 9, weekday: 3, slotStart: 720)
    let json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(s)) as! [String: Any]
    #expect(Set(json.keys) == ["spot_id", "install_id", "started_at", "wait_seconds", "shown_value", "weekday", "slot_start"])
    #expect(json["spot_id"] as? String == "burger-37")
    #expect(json["install_id"] as? String == id.uuidString)
    #expect(json["started_at"] as? String == "2027-01-15T08:00:00.250Z")
    #expect(json["wait_seconds"] as? Int == 372)
    #expect(json["shown_value"] as? Int == 9)
    #expect(json["weekday"] as? Int == 3)
    #expect(json["slot_start"] as? Int == 720)
}

@Test func test_timing_omits_nil_shown_value() throws {
    let s = TimingSubmission(spotId: "burger-37", installId: UUID(), startedAt: start, waitSeconds: 60,
                             shownValue: nil, weekday: 3, slotStart: 720)
    let json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(s)) as! [String: Any]
    #expect(json["shown_value"] == nil)
    #expect(json.count == 6)
}

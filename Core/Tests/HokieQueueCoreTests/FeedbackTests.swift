import Testing
import Foundation
@testable import HokieQueueCore

private func freshDefaults() -> (UserDefaults, String) {
    let name = "test-\(UUID())"
    return (UserDefaults(suiteName: name)!, name)
}

private func view(at viewed: Date, display: DisplayMode = .minutes, resolved: Bool = false, spot: String = "burger-37") -> LastView {
    LastView(spotId: spot, spotName: "Burger 37", display: display, shownValue: 14,
             weekday: 3, slotStart: 720, viewedAt: viewed, resolved: resolved)
}

@Test func test_prompt_within_12h_unresolved() {
    let now = et(2027, 3, 9, 20, 0)
    #expect(FeedbackPolicy.shouldPrompt(view(at: now.addingTimeInterval(-(11 * 3600 + 59 * 60))), now: now))
    #expect(!FeedbackPolicy.shouldPrompt(view(at: now.addingTimeInterval(-(12 * 3600 + 60))), now: now))
    #expect(!FeedbackPolicy.shouldPrompt(view(at: now.addingTimeInterval(-60), resolved: true), now: now))
    #expect(!FeedbackPolicy.shouldPrompt(view(at: now.addingTimeInterval(-60), display: .occupancy), now: now))
    #expect(!FeedbackPolicy.shouldPrompt(view(at: now.addingTimeInterval(60)), now: now))
    #expect(!FeedbackPolicy.shouldPrompt(nil, now: now))
}

@Test func test_record_new_view_replaces_and_unresolves() {
    let (d, name) = freshDefaults(); defer { d.removePersistentDomain(forName: name) }
    let store = LastViewStore(defaults: d)
    #expect(store.current == nil)
    let now = et(2027, 3, 9, 12, 0)
    store.record(view(at: now))
    #expect(store.current?.spotId == "burger-37")
    store.markResolved()
    #expect(store.current?.resolved == true)
    store.record(view(at: now, spot: "d2"))
    #expect(store.current?.spotId == "d2")
    #expect(store.current?.resolved == false)
    #expect(LastViewStore(defaults: d).current?.spotId == "d2")
}

@Test func test_button_titles() {
    #expect(FeedbackPolicy.buttonTitles(for: .minutes).map(\.1) == ["Shorter", "About right", "Longer"])
    #expect(FeedbackPolicy.buttonTitles(for: .minutes).map(\.0) == [.lower, .right, .higher])
    #expect(FeedbackPolicy.buttonTitles(for: .busyness).map(\.1) == ["Less busy", "About right", "Busier"])
    #expect(FeedbackPolicy.buttonTitles(for: .occupancy).isEmpty)
}

@Test func test_install_id_stable() {
    let (d, name) = freshDefaults(); defer { d.removePersistentDomain(forName: name) }
    #expect(InstallID.get(d) == InstallID.get(d))
}

@Test func test_submission_encodes_snake_case() throws {
    let id = UUID()
    let s = FeedbackSubmission(spotId: "burger-37", installId: id, shownValue: 14, weekday: 3, slotStart: 720, answer: .lower)
    let json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(s)) as! [String: Any]
    #expect(json["spot_id"] as? String == "burger-37")
    #expect(json["install_id"] as? String == id.uuidString)
    #expect(json["shown_value"] as? Int == 14)
    #expect(json["slot_start"] as? Int == 720)
    #expect(json["weekday"] as? Int == 3)
    #expect(json["answer"] as? String == "lower")
}

@Test func test_lastView_factory() {
    let e = EstimateEngine(snapshot: fixture(estimates: [
        est("burger-37", 3, 720, 14), est("d2", 3, 720, 2), est("sharkeys", 6, 1500, 25)], gymHours: true))
    let now = et(2027, 3, 9, 12, 10)
    let v = e.lastView(for: "burger-37", at: now)
    #expect(v == LastView(spotId: "burger-37", spotName: "Burger 37", display: .minutes, shownValue: 14,
                          weekday: 3, slotStart: 720, viewedAt: now, resolved: false))
    #expect(e.lastView(for: "d2", at: now)?.shownValue == 2)
    #expect(e.lastView(for: "d2", at: now)?.display == .busyness)
    #expect(e.lastView(for: "burger-37", at: et(2027, 3, 9, 21, 0)) == nil)
    #expect(e.lastView(for: "mccomas", at: now) == nil)
    #expect(e.lastView(for: "nope", at: now) == nil)
    let late = e.lastView(for: "sharkeys", at: et(2027, 3, 13, 1, 0))
    #expect(late?.weekday == 6)
    #expect(late?.slotStart == 1500)
    #expect(late?.shownValue == 25)
}

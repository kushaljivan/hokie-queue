import Testing
import Foundation
@testable import HokieQueueCore

private let now = Date(timeIntervalSince1970: 1_800_000_000)

private func pick(timer: Bool = false, status: LocationStatus = .authorized, snoozed: Date = .distantPast,
                  shortcut: Bool = false, feedback: Bool = false) -> Prompt? {
    PromptPicker.pick(timerRunning: timer, locationStatus: status, snoozedUntil: snoozed,
                      shortcut: shortcut, feedbackDue: feedback, now: now)
}

@Test func test_prompt_location_first_when_not_determined() {
    #expect(pick(status: .notDetermined, shortcut: true, feedback: true) == .locationPermission)
    #expect(pick(timer: true, status: .notDetermined, feedback: true) == .locationPermission)
}

@Test func test_prompt_location_snoozed_falls_through() {
    #expect(pick(status: .notDetermined, snoozed: now.addingTimeInterval(60), feedback: true) == .feedback)
    #expect(pick(status: .notDetermined, snoozed: now) == .locationPermission)   // snooze over
    #expect(PromptPicker.locationSnooze == 3 * 24 * 3600)
}

@Test func test_prompt_shortcut_before_feedback() {
    #expect(pick(shortcut: true, feedback: true) == .shortcut)
}

@Test func test_prompt_shortcut_hidden_while_timer_runs() {
    #expect(pick(timer: true, shortcut: true, feedback: true) == .feedback)
    #expect(pick(timer: true, shortcut: true) == nil)
}

@Test func test_prompt_feedback_alone_and_none() {
    #expect(pick(feedback: true) == .feedback)
    #expect(pick(status: .denied, feedback: true) == .feedback)
    #expect(pick() == nil)
    #expect(pick(status: .denied) == nil)
}

@Test func test_location_off_hint_only_when_denied_and_not_dismissed() {
    #expect(PromptPicker.showsLocationOffHint(locationStatus: .denied, dismissed: false))
    #expect(!PromptPicker.showsLocationOffHint(locationStatus: .denied, dismissed: true))
    #expect(!PromptPicker.showsLocationOffHint(locationStatus: .notDetermined, dismissed: false))
    #expect(!PromptPicker.showsLocationOffHint(locationStatus: .authorized, dismissed: false))
}

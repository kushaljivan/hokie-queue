import Foundation

/// Location permission as the prompt logic sees it (restricted counts as denied).
public enum LocationStatus: Sendable { case notDetermined, denied, authorized }

/// The one prompt card at the top of the Now tab.
public enum Prompt: Equatable, Sendable { case locationPermission, shortcut, feedback }

public enum PromptPicker {
    /// "Not now" on the location card hides it this long.
    public static let locationSnooze: TimeInterval = 3 * 24 * 3600

    /// Exactly one card, by priority: location permission (never asked, not snoozed), then "You're at…"
    /// (not while a timer runs), then the feedback question. Lower ones wait until higher ones are gone.
    public static func pick(timerRunning: Bool, locationStatus: LocationStatus, snoozedUntil: Date,
                            shortcut: Bool, feedbackDue: Bool, now: Date) -> Prompt? {
        if locationStatus == .notDetermined, now >= snoozedUntil { return .locationPermission }
        if shortcut, !timerRunning { return .shortcut }
        if feedbackDue { return .feedback }
        return nil
    }

    /// The one-line "Location is off" hint at the bottom of the Now list.
    public static func showsLocationOffHint(locationStatus: LocationStatus, dismissed: Bool) -> Bool {
        locationStatus == .denied && !dismissed
    }
}

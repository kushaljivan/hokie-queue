import ActivityKit
import Foundation

/// Live Activity for the running line timer (Lock Screen + Dynamic Island). Compiled into the app and the widget extension.
struct LineTimerAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        /// Real wall-clock start (drives `Text(timerInterval:)`).
        var startedAt: Date
        /// Set only on the final "Logged 8 min" state shown for a few seconds after finishing.
        var loggedMinutes: Int?

        init(startedAt: Date, loggedMinutes: Int? = nil) {
            self.startedAt = startedAt; self.loggedMinutes = loggedMinutes
        }
    }

    var spotId: String
    var spotName: String
    var hallName: String?
    /// Minutes shown when the timer started ("We showed ~15 min").
    var shownValue: Int?
    /// Bars: the timer ends when you are inside, not when you have food.
    var isBar: Bool = false
}

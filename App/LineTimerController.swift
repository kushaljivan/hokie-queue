import ActivityKit
import Foundation
import os
import HokieQueueCore

/// Start / finish / cancel for the one line timer, shared by AppModel (in-app buttons) and the Live
/// Activity intents (which run in the app process but can't reach the SwiftUI AppModel). State lives in
/// UserDefaults (LineTimerStore), so both paths see the same timer.
@MainActor
final class LineTimerController {
    static let shared = LineTimerController(defaults: .standard)
    /// Posted after an intent finished or cancelled the timer; AppModel reloads from the store.
    static let didChange = Notification.Name("HokieQueue.lineTimerDidChange")

    let store: LineTimerStore
    private let lastViewStore: LastViewStore
    private let defaults: UserDefaults
    private let api: QueueAPI?

    init(defaults: UserDefaults) {
        self.defaults = defaults
        store = LineTimerStore(defaults: defaults)
        lastViewStore = LastViewStore(defaults: defaults)
        api = AppConfig.makeAPI()
    }

    func current(at now: Date) -> LineTimer? { store.load(at: now) }

    func start(_ t: LineTimer, attributes: LineTimerAttributes, realStart: Date) {
        store.save(t)
        LineTimerActivity.replace(with: attributes, startedAt: realStart)
    }

    func cancel() {
        store.clear()
        LineTimerActivity.endAll(loggedMinutes: nil)
    }

    /// "I have my food" / "I'm inside". Returns the logged minutes, or nil if nothing was logged (no timer, or the wait
    /// was outside 20 s ... 3 h). Submits in the background.
    @discardableResult
    func finish(at now: Date) -> (spotId: String, minutes: Int)? {
        guard let t = store.load(at: now) else { cancel(); return nil }
        store.clear()
        guard let sub = t.submission(at: now, installID: InstallID.get(defaults)) else {
            LineTimerActivity.endAll(loggedMinutes: nil)
            return nil
        }
        // They gave better data than a feedback card could: don't ask about this spot.
        if let c = lastViewStore.current, c.spotId == t.spotId { lastViewStore.markPrompted() }
        let minutes = max(1, Int((Double(sub.waitSeconds) / 60).rounded()))
        LineTimerActivity.endAll(loggedMinutes: minutes)
        if let api {
            Task {
                do { try await api.submit(sub) } catch {
                    #if DEBUG
                    Logger(subsystem: "HokieQueue", category: "timer").error("timing submit failed: \(String(describing: error))")
                    #endif
                }
            }
        }
        return (t.spotId, minutes)
    }
}

/// ActivityKit calls for the line timer's Live Activity.
@MainActor
enum LineTimerActivity {
    static var running: [Activity<LineTimerAttributes>] {
        Activity<LineTimerAttributes>.activities.filter { $0.activityState == .active || $0.activityState == .stale }
    }

    /// Ends any running timer activity and starts one for `attributes`.
    static func replace(with attributes: LineTimerAttributes, startedAt: Date) {
        endAll(loggedMinutes: nil)
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let content = ActivityContent(state: LineTimerAttributes.ContentState(startedAt: startedAt),
                                      staleDate: startedAt.addingTimeInterval(LineTimer.maxAge))
        do {
            _ = try Activity.request(attributes: attributes, content: content, pushType: nil)
        } catch {
            #if DEBUG
            Logger(subsystem: "HokieQueue", category: "timer").error("Live Activity request failed: \(String(describing: error))")
            #endif
        }
    }

    /// Ends every timer activity: immediately, or after a ~4 s "Logged 8 min" state.
    static func endAll(loggedMinutes: Int?) {
        // Capture now: a new activity requested right after this call must not be ended by the Task.
        let ids = Set(Activity<LineTimerAttributes>.activities.map(\.id))
        guard !ids.isEmpty else { return }
        Task {
            for activity in Activity<LineTimerAttributes>.activities where ids.contains(activity.id) {
                if let loggedMinutes {
                    let state = LineTimerAttributes.ContentState(startedAt: activity.content.state.startedAt,
                                                                 loggedMinutes: loggedMinutes)
                    await activity.end(ActivityContent(state: state, staleDate: nil),
                                       dismissalPolicy: .after(.now.addingTimeInterval(4)))
                } else {
                    await activity.end(nil, dismissalPolicy: .immediate)
                }
            }
        }
    }

    /// On launch/foreground: a stored timer without an activity gets one; an activity without a timer ends.
    static func sync(timer: LineTimer?, attributes: LineTimerAttributes?, realStart: Date?, force: Bool = false) {
        guard let timer, let attributes, let realStart else {
            if timer == nil, !running.isEmpty { endAll(loggedMinutes: nil) }
            return
        }
        let matching = running.filter { $0.attributes.spotId == timer.spotId }
        if force || matching.isEmpty || running.count > 1 {
            replace(with: attributes, startedAt: realStart)
        }
    }
}

/// Real work behind the Live Activity buttons (FinishLineTimerIntent / CancelLineTimerIntent).
enum LineTimerIntentHandler {
    @MainActor static func finish() async {
        let result = LineTimerController.shared.finish(at: AppModel.liveNow())
        NotificationCenter.default.post(name: LineTimerController.didChange, object: nil,
                                        userInfo: result.map { ["minutes": $0.minutes, "spotId": $0.spotId] })
    }

    @MainActor static func cancel() async {
        LineTimerController.shared.cancel()
        NotificationCenter.default.post(name: LineTimerController.didChange, object: nil)
    }
}

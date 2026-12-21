import Foundation
import Observation
import os
import HokieQueueCore

@MainActor @Observable
final class AppModel {
    var snapshot: Snapshot?
    var engine: EstimateEngine?
    var isOffline = false
    var isLoading = false
    var now = Date()
    var pendingFeedback: LastView?
    /// The one running line timer (persisted; survives relaunch).
    private(set) var activeTimer: LineTimer?
    /// "Thanks! Logged 8 min", shown for ~2 s after finishing a timer.
    private(set) var timerThanks: String?
    /// Bumped on each logged timing (drives the success haptic).
    private(set) var timingsLogged = 0

    private let api: QueueAPI?
    private let cache: SnapshotCache
    private let lastViewStore: LastViewStore
    private let timerController: LineTimerController
    private let defaults: UserDefaults
    private var feedbackChecked = false

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        cache = SnapshotCache(directory: caches.appendingPathComponent("HokieQueue", isDirectory: true))
        lastViewStore = LastViewStore(defaults: defaults)
        timerController = defaults === UserDefaults.standard ? .shared : LineTimerController(defaults: defaults)
        api = AppConfig.makeAPI()
        activeTimer = timerController.current(at: liveNow())
        // A Live Activity button finished/cancelled the timer (the intent runs in this process).
        NotificationCenter.default.addObserver(forName: LineTimerController.didChange, object: nil, queue: .main) { [weak self] note in
            let minutes = note.userInfo?["minutes"] as? Int
            let spotId = note.userInfo?["spotId"] as? String
            MainActor.assumeIsolated { self?.timerChangedElsewhere(minutes: minutes, spotId: spotId) }
        }
    }

    #if DEBUG
    nonisolated private static let fakeNow: Date? = ProcessInfo.processInfo.environment["HQ_FAKE_NOW"]
        .flatMap { ISO8601DateFormatter().date(from: $0) }
    nonisolated private static let launchedAt = Date()
    #endif

    /// Running wall-clock time for line timers. With DEBUG HQ_FAKE_NOW it ticks forward from the fake
    /// moment (the `now` clock stays pinned), so a seeded timer counts up in screenshots.
    func liveNow(_ real: Date = Date()) -> Date { Self.liveNow(real) }

    nonisolated static func liveNow(_ real: Date = Date()) -> Date {
        #if DEBUG
        if let f = fakeNow { return f.addingTimeInterval(real.timeIntervalSince(launchedAt)) }
        #endif
        return real
    }

    /// Current time; DEBUG builds can pin it with HQ_FAKE_NOW (ISO 8601) to exercise open states.
    private var clock: Date {
        #if DEBUG
        if let s = ProcessInfo.processInfo.environment["HQ_FAKE_NOW"],
           let d = ISO8601DateFormatter().date(from: s) { return d }
        #endif
        return Date()
    }

    var installId: UUID { InstallID.get(defaults) }

    func onForeground() async {
        guard !isLoading else { return }   // a load is already in flight
        #if DEBUG
        Logger(subsystem: "HokieQueue", category: "lifecycle").notice("onForeground ran")
        #endif
        now = clock
        if snapshot == nil, let cached = cache.load() { apply(cached) }
        #if DEBUG
        seedDebugLastView()
        seedDebugTimer()
        #endif
        refreshTimer()
        if let t = activeTimer, t.isExpired(at: liveNow()) { cancelTimer() }   // forgotten while backgrounded
        syncLiveActivity()
        evaluateFeedbackOncePerForeground()
        let ok = await fetch()
        #if DEBUG
        if ok { seedDebugTimer() }
        #endif
        if ok { syncLiveActivity() }
        #if DEBUG
        if ok, pendingFeedback == nil, seedDebugLastView() { feedbackChecked = false; evaluateFeedbackOncePerForeground() }
        #else
        _ = ok
        #endif
    }

    /// Loads a fresh snapshot (falls back to whatever is shown). Never touches the feedback prompt.
    @discardableResult
    private func fetch() async -> Bool {
        guard !isLoading else { return false }
        isLoading = true
        defer { isLoading = false; now = clock }
        do {
            #if DEBUG
            if ProcessInfo.processInfo.environment["HQ_FORCE_OFFLINE"] == "1" { throw QueueAPIError.badResponse }
            #endif
            guard let api else { throw QueueAPIError.badResponse }
            let fresh = try await api.fetchSnapshot(now: Date())
            try? cache.save(fresh)
            apply(fresh)
            isOffline = false
            return true
        } catch {
            // Keep whatever we have (cached or nothing); the UI shows the offline label / empty state.
            isOffline = true
            return false
        }
    }

    /// Spot id of the last viewed spot, if any (used as the Later today default).
    var lastViewedSpotId: String? { lastViewStore.current?.spotId }

    /// Snapshots older than this are refetched while the app stays open.
    private static let refreshAfter: TimeInterval = 5 * 60

    func tick() {
        now = clock
        // fetchedAt is real wall-clock time (not HQ_FAKE_NOW), so compare with Date().
        if !isLoading, let s = snapshot, Date().timeIntervalSince(s.fetchedAt) > Self.refreshAfter {
            Task { await fetch() }
        }
    }

    func markBackgrounded() {
        feedbackChecked = false
        pendingFeedback = nil   // an ignored card is not shown again (it was marked prompted)
    }

    /// The card for `v` is on screen: never show it again, even if it is ignored.
    func markFeedbackShown(_ v: LastView) {
        guard let c = lastViewStore.current, c.spotId == v.spotId, c.viewedAt == v.viewedAt else { return }
        lastViewStore.markPrompted()
    }

    /// Parent hall name for a dining venue (for the feedback question), else nil.
    func hallName(forSpot id: String) -> String? {
        guard let spots = snapshot?.spots, let parent = spots.first(where: { $0.id == id })?.parentId else { return nil }
        return spots.first { $0.id == parent }?.name
    }

    func recordView(of spot: Spot) {
        guard let engine, let v = engine.lastView(for: spot.id, at: now) else { return }
        lastViewStore.record(v)
    }

    func answerFeedback(_ a: FeedbackAnswer?) async {
        guard let v = pendingFeedback else { return }
        pendingFeedback = nil
        if let c = lastViewStore.current, c.spotId == v.spotId, c.viewedAt == v.viewedAt { lastViewStore.markResolved() }
        guard let a, let api else { return }
        let sub = FeedbackSubmission(spotId: v.spotId, installId: installId, shownValue: v.shownValue,
                                     weekday: v.weekday, slotStart: v.slotStart, answer: a)
        try? await api.submit(sub)
    }

    // MARK: Line timer

    func canTime(_ spot: Spot) -> Bool { engine?.canTime(spot.id, at: liveNow()) ?? false }

    func spot(id: String) -> Spot? { snapshot?.spots.first { $0.id == id } }

    /// Starts timing `spot`, replacing any running timer (the view confirms that first), with a Live Activity.
    func startTimer(spot: Spot) {
        guard let engine, let t = engine.lineTimer(for: spot.id, at: liveNow()) else { return }
        timerController.start(t, attributes: activityAttributes(for: t), realStart: realStart(of: t))
        activeTimer = t
        timerThanks = nil
    }

    func cancelTimer() {
        timerController.cancel()
        activeTimer = nil
    }

    /// "I'm at the front": submit in the background if the wait is plausible (20 s ... 3 h), else drop silently.
    func finishTimer() {
        guard activeTimer != nil else { return }
        activeTimer = nil
        guard let logged = timerController.finish(at: liveNow()) else { return }
        showLogged(minutes: logged.minutes, spotId: logged.spotId)
    }

    /// Reloads the timer from the store (a Live Activity button may have changed it).
    func refreshTimer() {
        let stored = timerController.current(at: liveNow())
        if stored != activeTimer { activeTimer = stored }
    }

    private func timerChangedElsewhere(minutes: Int?, spotId: String?) {
        refreshTimer()
        if let minutes, let spotId { showLogged(minutes: minutes, spotId: spotId) }
    }

    private func showLogged(minutes: Int, spotId: String) {
        if pendingFeedback?.spotId == spotId { pendingFeedback = nil }
        timerThanks = "Thanks! Logged \(minutes) min"
        timingsLogged += 1
        let n = timingsLogged
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            if let self, self.timingsLogged == n { self.timerThanks = nil }
        }
    }

    /// Wall-clock start for the Live Activity's count-up (differs from `startedAt` only under DEBUG HQ_FAKE_NOW).
    private func realStart(of t: LineTimer) -> Date { Date().addingTimeInterval(-t.elapsed(at: liveNow())) }

    private func activityAttributes(for t: LineTimer) -> LineTimerAttributes {
        LineTimerAttributes(spotId: t.spotId, spotName: spot(id: t.spotId)?.name ?? "your line",
                            hallName: hallName(forSpot: t.spotId), shownValue: t.shownValue)
    }

    /// Stored timer without a Live Activity: start one; activity without a timer: end it.
    /// Needs a snapshot for the spot name, so it waits for the cache or the first fetch.
    private func syncLiveActivity() {
        guard let t = activeTimer else { LineTimerActivity.sync(timer: nil, attributes: nil, realStart: nil); return }
        guard snapshot != nil else { return }
        var force = false
        #if DEBUG
        // HQ_START_ACTIVITY=1: (re)start the activity for the seeded timer once per launch, for screenshots.
        if ProcessInfo.processInfo.environment["HQ_START_ACTIVITY"] == "1", !Self.activityForced {
            Self.activityForced = true
            force = true
        }
        #endif
        LineTimerActivity.sync(timer: t, attributes: activityAttributes(for: t), realStart: realStart(of: t), force: force)
    }

    #if DEBUG
    private static var activityForced = false
    #endif

    /// Spot requested by a `hokiequeue://spot/<id>` link; NowView opens it and clears this.
    var openSpotRequest: String?

    #if DEBUG
    /// HQ_TIMER_SPOT=<spot id> [HQ_TIMER_AGO=<seconds>]: a timer started that long ago (default 0), once per launch.
    private static var timerSeeded = false
    private func seedDebugTimer() {
        let env = ProcessInfo.processInfo.environment
        guard !Self.timerSeeded, let id = env["HQ_TIMER_SPOT"], let engine else { return }
        let ago = env["HQ_TIMER_AGO"].flatMap(TimeInterval.init) ?? 0
        let start = liveNow().addingTimeInterval(-ago)
        guard let t = engine.lineTimer(for: id, at: start) else { return }
        Self.timerSeeded = true
        timerController.store.save(t)
        activeTimer = t
    }

    /// HQ_SEED_LASTVIEW=<spot id>: record a view of that spot 20 min before the current (fake) time,
    /// so it is past FeedbackPolicy.minimumAge. Needs an engine.
    @discardableResult
    private func seedDebugLastView() -> Bool {
        guard let id = ProcessInfo.processInfo.environment["HQ_SEED_LASTVIEW"], let engine,
              let v = engine.lastView(for: id, at: now.addingTimeInterval(-20 * 60)) else { return false }
        lastViewStore.record(v)
        return true
    }
    #endif

    private func apply(_ s: Snapshot) {
        snapshot = s
        engine = EstimateEngine(snapshot: s)
    }

    private func evaluateFeedbackOncePerForeground() {
        guard !feedbackChecked else { return }
        feedbackChecked = true
        let v = lastViewStore.current
        pendingFeedback = FeedbackPolicy.shouldPrompt(v, now: now) ? v : nil
    }
}

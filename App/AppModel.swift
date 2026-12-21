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
    private let timerStore: LineTimerStore
    private let defaults: UserDefaults
    private var feedbackChecked = false

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        cache = SnapshotCache(directory: caches.appendingPathComponent("HokieQueue", isDirectory: true))
        lastViewStore = LastViewStore(defaults: defaults)
        timerStore = LineTimerStore(defaults: defaults)
        let info = Bundle.main.infoDictionary
        if let urlString = info?["SUPABASE_URL"] as? String, let url = URL(string: urlString),
           let key = info?["SUPABASE_ANON_KEY"] as? String, !key.isEmpty {
            api = QueueAPI(config: SupabaseConfig(url: url, anonKey: key))
        } else {
            api = nil
        }
        activeTimer = timerStore.load(at: liveNow())
    }

    #if DEBUG
    private static let fakeNow: Date? = ProcessInfo.processInfo.environment["HQ_FAKE_NOW"]
        .flatMap { ISO8601DateFormatter().date(from: $0) }
    private static let launchedAt = Date()
    #endif

    /// Running wall-clock time for line timers. With DEBUG HQ_FAKE_NOW it ticks forward from the fake
    /// moment (the `now` clock stays pinned), so a seeded timer counts up in screenshots.
    func liveNow(_ real: Date = Date()) -> Date {
        #if DEBUG
        if let f = Self.fakeNow { return f.addingTimeInterval(real.timeIntervalSince(Self.launchedAt)) }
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
        if let t = activeTimer, t.isExpired(at: liveNow()) { cancelTimer() }   // forgotten while backgrounded
        evaluateFeedbackOncePerForeground()
        let ok = await fetch()
        #if DEBUG
        if ok { seedDebugTimer() }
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

    /// Starts timing `spot`, replacing any running timer (the view confirms that first).
    func startTimer(spot: Spot) {
        guard let engine, let t = engine.lineTimer(for: spot.id, at: liveNow()) else { return }
        timerStore.save(t)
        activeTimer = t
        timerThanks = nil
    }

    func cancelTimer() {
        timerStore.clear()
        activeTimer = nil
    }

    /// "I'm at the front": submit in the background if the wait is plausible (20 s ... 3 h), else drop silently.
    func finishTimer() {
        guard let t = activeTimer else { return }
        cancelTimer()
        guard let sub = t.submission(at: liveNow(), installID: installId) else { return }
        // They gave better data than a feedback card could: don't ask about this spot.
        if let c = lastViewStore.current, c.spotId == t.spotId { lastViewStore.markPrompted() }
        if pendingFeedback?.spotId == t.spotId { pendingFeedback = nil }
        let minutes = max(1, Int((Double(sub.waitSeconds) / 60).rounded()))
        timerThanks = "Thanks! Logged \(minutes) min"
        timingsLogged += 1
        let n = timingsLogged
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            if let self, self.timingsLogged == n { self.timerThanks = nil }
        }
        guard let api else { return }
        Task {
            do { try await api.submit(sub) } catch {
                #if DEBUG
                Logger(subsystem: "HokieQueue", category: "timer").error("timing submit failed: \(String(describing: error))")
                #endif
            }
        }
    }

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
        timerStore.save(t)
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

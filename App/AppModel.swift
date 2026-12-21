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

    private let api: QueueAPI?
    private let cache: SnapshotCache
    private let lastViewStore: LastViewStore
    private let defaults: UserDefaults
    private var feedbackChecked = false

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        cache = SnapshotCache(directory: caches.appendingPathComponent("HokieQueue", isDirectory: true))
        lastViewStore = LastViewStore(defaults: defaults)
        let info = Bundle.main.infoDictionary
        if let urlString = info?["SUPABASE_URL"] as? String, let url = URL(string: urlString),
           let key = info?["SUPABASE_ANON_KEY"] as? String, !key.isEmpty {
            api = QueueAPI(config: SupabaseConfig(url: url, anonKey: key))
        } else {
            api = nil
        }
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
        #endif
        evaluateFeedbackOncePerForeground()
        let ok = await fetch()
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

    #if DEBUG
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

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

    /// When-In-Use location while the app is active (memory only; never saved or sent).
    let location = LocationService()
    /// "You're at" cards closed with "×" (spot ids + time in UserDefaults): hidden until >150 m away or 2 h.
    private var shortcutDismissals: ShortcutDismissals
    private let favoritesStore: FavoritesStore
    /// Favorite spot ids in the user's order (mirrors FavoritesStore for observation).
    private(set) var favoriteIds: [String] = []
    private let sectionOrderStore: SectionOrderStore
    /// Custom section orders by SectionKey raw value (mirrors SectionOrderStore for observation).
    private(set) var sectionOrders: [String: [String]] = [:]

    /// "See what's near you first" card: "Not now" hides it until this date.
    private var locationCardSnoozedUntil: Date

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        cache = SnapshotCache(directory: caches.appendingPathComponent("HokieQueue", isDirectory: true))
        lastViewStore = LastViewStore(defaults: defaults)
        favoritesStore = FavoritesStore(defaults: defaults)
        sectionOrderStore = SectionOrderStore(defaults: defaults)
        timerController = defaults === UserDefaults.standard ? .shared : LineTimerController(defaults: defaults)
        api = AppConfig.makeAPI()
        locationCardSnoozedUntil = defaults.object(forKey: Self.locationCardKey) as? Date ?? .distantPast
        shortcutDismissals = defaults.data(forKey: Self.shortcutDismissalsKey)
            .flatMap { try? JSONDecoder().decode(ShortcutDismissals.self, from: $0) } ?? ShortcutDismissals()
        activeTimer = timerController.current(at: liveNow())
        #if DEBUG
        // HQ_FAVORITES=id1,id2: seed favorites (screenshots / checks).
        if let raw = ProcessInfo.processInfo.environment["HQ_FAVORITES"] {
            favoritesStore.set(raw.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) })
        }
        // HQ_SECTION_ORDER=all-you-can-eat:owens,d2[;gyms:mccomas,...]: seed custom section orders.
        if let raw = ProcessInfo.processInfo.environment["HQ_SECTION_ORDER"] {
            for part in raw.split(separator: ";") {
                let kv = part.split(separator: ":", maxSplits: 1).map(String.init)
                guard kv.count == 2, let key = SectionKey(rawValue: kv[0]) else { continue }
                let ids = kv[1].split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
                if key == .favorites { favoritesStore.set(ids) } else { sectionOrderStore.set(ids, for: key) }
            }
        }
        #endif
        favoriteIds = favoritesStore.ids
        sectionOrders = sectionOrderStore.all
        locationHintDismissed = defaults.bool(forKey: Self.locationHintKey)
        // A Live Activity button finished/cancelled the timer (the intent runs in this process).
        NotificationCenter.default.addObserver(forName: LineTimerController.didChange, object: nil, queue: .main) { [weak self] note in
            let minutes = note.userInfo?["minutes"] as? Int
            let spotId = note.userInfo?["spotId"] as? String
            MainActor.assumeIsolated { self?.timerChangedElsewhere(minutes: minutes, spotId: spotId) }
        }
        location.onUpdate = { [weak self] in self?.expireShortcutDismissals() }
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
        startLocationWait()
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

    // MARK: Favorites

    func isFavorite(_ spot: Spot) -> Bool { favoriteIds.contains(spot.id) }

    func toggleFavorite(_ spot: Spot) {
        favoritesStore.toggle(spot.id)
        favoriteIds = favoritesStore.ids
    }

    /// Favorited spots that still exist and are active, in the user's order.
    var favoriteSpots: [Spot] {
        guard let spots = snapshot?.spots else { return [] }
        return favoriteIds.compactMap { id in spots.first { $0.id == id && $0.active } }
    }

    // MARK: Section order (drag to reorder within a Now section)

    func savedOrder(_ section: SectionKey) -> [String]? { sectionOrders[section.rawValue] }

    /// Payload of the card being dragged (set when a drag starts, cleared on drop), so only cards of the
    /// same section show the drop indicator. Memory only.
    var draggingPayload: String?

    /// Applies `transform` to `visible` (the section's ids as shown) and saves the complete result. Favorites
    /// reorder FavoritesStore (favorites not shown, e.g. inactive spots, go after). Drag-and-drop and the
    /// VoiceOver "Move up/down" actions both go through here.
    func reorder(_ section: SectionKey, visible: [String], _ transform: ([String]) -> [String]) {
        let new = transform(visible)
        guard new != visible else { return }   // a no-op move doesn't create a custom order
        if section == .favorites {
            favoritesStore.set(new + favoriteIds.filter { !visible.contains($0) })
            favoriteIds = favoritesStore.ids
        } else {
            sectionOrderStore.set(new, for: section)
            sectionOrders = sectionOrderStore.all
        }
    }

    /// Back to the default (nearby / sort order).
    func resetOrder(_ section: SectionKey) {
        sectionOrderStore.reset(section)
        sectionOrders = sectionOrderStore.all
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

    /// "I have my food" / "I'm inside": submit in the background if the wait is plausible (20 s ... 3 h), else drop silently.
    func finishTimer() {
        guard activeTimer != nil else { return }
        activeTimer = nil
        guard let logged = timerController.finish(at: liveNow()) else { return }
        showLogged(minutes: logged.minutes, spotId: logged.spotId)
    }

    /// Re-fetches only the live timings (e.g. ~2 s after a timing was logged, so it shows up on cards).
    func refreshLiveTimings() async {
        guard let api, var s = snapshot, let rows = try? await api.fetchRecentTimings() else { return }
        s.liveTimings = Dictionary(rows.map { ($0.spotId, $0) }, uniquingKeysWith: { a, _ in a })
        try? cache.save(s)
        apply(s)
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
            // The upload runs in the background; by now it has usually landed.
            await self?.refreshLiveTimings()
        }
    }

    /// Wall-clock start for the Live Activity's count-up (differs from `startedAt` only under DEBUG HQ_FAKE_NOW).
    private func realStart(of t: LineTimer) -> Date { Date().addingTimeInterval(-t.elapsed(at: liveNow())) }

    private func activityAttributes(for t: LineTimer) -> LineTimerAttributes {
        LineTimerAttributes(spotId: t.spotId, spotName: spot(id: t.spotId)?.name ?? "your line",
                            hallName: hallName(forSpot: t.spotId), shownValue: t.shownValue,
                            isBar: spot(id: t.spotId)?.category == .nightlife)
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

    // MARK: Location

    private static let locationCardKey = "locationCardSnoozedUntil"
    static let locationCardSnooze: TimeInterval = PromptPicker.locationSnooze
    private static let shortcutDismissalsKey = "shortcutDismissals"
    private static let locationHintKey = "locationOffHintDismissed"

    /// The one prompt card under the timer banner: location permission, else "You're at…", else feedback.
    var prompt: Prompt? {
        PromptPicker.pick(timerRunning: activeTimer != nil, locationStatus: location.status,
                          snoozedUntil: locationCardSnoozedUntil, shortcut: shortcut != nil,
                          feedbackDue: pendingFeedback != nil && locationSettled, now: Date())
    }

    /// With location allowed, the feedback card waits for the first fix (at most 3 s after foregrounding),
    /// so a "You're at…" card that is about to appear isn't pre-empted by it.
    var locationSettled: Bool {
        location.status != .authorized || location.location != nil || locationWaitOver
    }
    private var locationWaitOver = false
    private var locationWaitToken = 0

    private func startLocationWait() {
        locationWaitOver = false
        locationWaitToken += 1
        let token = locationWaitToken
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            if let self, self.locationWaitToken == token { self.locationWaitOver = true }
        }
    }

    /// "Location is off" one-liner at the bottom of the Now list (until dismissed for good).
    private var locationHintDismissed = false
    var showLocationOffHint: Bool {
        PromptPicker.showsLocationOffHint(locationStatus: location.status, dismissed: locationHintDismissed)
    }

    func dismissLocationOffHint() {
        locationHintDismissed = true
        defaults.set(true, forKey: Self.locationHintKey)
    }

    func snoozeLocationCard() {
        locationCardSnoozedUntil = Date().addingTimeInterval(Self.locationCardSnooze)
        defaults.set(locationCardSnoozedUntil, forKey: Self.locationCardKey)
    }

    /// Current location when it can be used (nil without permission, or while backgrounded).
    var userLocation: GeoPoint? { location.isAuthorized ? location.location : nil }

    /// "You're at Squires": only when no timer runs and the card wasn't dismissed for the nearest spot.
    var shortcut: Shortcut? {
        guard activeTimer == nil, let loc = userLocation, let snapshot, let engine,
              let s = Nearby.shortcutOptions(snapshot: snapshot, location: loc, at: now, engine: engine) else { return nil }
        if shortcutDismissals.isDismissed(s.nearest.id, at: Date()) { return nil }
        return s
    }

    /// "×": hide the card for every spot it named.
    func dismissShortcut(_ s: Shortcut) {
        shortcutDismissals.dismiss(s.titleSpots.map(\.id), at: Date())
        saveShortcutDismissals()
    }

    private func expireShortcutDismissals() {
        guard !shortcutDismissals.ids.isEmpty, let spots = snapshot?.spots else { return }
        let before = shortcutDismissals
        shortcutDismissals.expire(location: location.location, spots: spots, at: Date())
        if shortcutDismissals != before { saveShortcutDismissals() }
    }

    private func saveShortcutDismissals() {
        defaults.set(try? JSONEncoder().encode(shortcutDismissals), forKey: Self.shortcutDismissalsKey)
    }

    /// Walk caption for a Now card, when location is known and the spot is within 2 km.
    func walkCaption(for spot: Spot) -> String? {
        guard let loc = userLocation, let spots = snapshot?.spots,
              let d = Nearby.distance(from: loc, to: spot, spots: spots) else { return nil }
        return Nearby.walkCaption(meters: d)
    }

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

    /// DEBUG/FAKE: HQ_PREVIEW_COORDS=1 fills in coordinates (in memory only) for top-level spots that have
    /// none: the seed's OpenStreetMap positions by id (supabase/seed/spots.csv), else approximate filler
    /// positions for the first few, so the Map pins and nearby features can be exercised before real
    /// coordinates are live.
    static func withDebugCoordinates(_ spots: [Spot]) -> [Spot] {
        guard ProcessInfo.processInfo.environment["HQ_PREVIEW_COORDS"] == "1" else { return spots }
        let seed: [String: (Double, Double)] = [
            "turner-place": (37.23116, -80.42276), "squires": (37.22959, -80.41796),
            "west-end": (37.22325, -80.42201), "perry-place": (37.22945, -80.42606),
            "hokie-grill": (37.22682, -80.41854), "dietrick-first-floor": (37.22454, -80.42111),
            "d2": (37.22454, -80.42111), "owens": (37.22671, -80.41879),
            "tots": (37.22965, -80.41645), "centros": (37.23006, -80.41485),
            "sharkeys": (37.23063, -80.41514), "the-coop": (37.23041, -80.41524),
            "tiger-den": (37.23003, -80.41483), "hokie-house": (37.23134, -80.41557),
        ]
        let filler: [(Double, Double)] = [
            (37.2290, -80.4190), (37.2270, -80.4245), (37.2310, -80.4225), (37.2252, -80.4210),
            (37.2335, -80.4260), (37.2262, -80.4172), (37.2300, -80.4290), (37.2240, -80.4270),
        ]
        var out = spots
        var nextFiller = 0
        for i in out.indices where out[i].parentId == nil && out[i].latitude == nil {
            if let c = seed[out[i].id] {
                out[i].latitude = c.0; out[i].longitude = c.1
            } else if out[i].category != .gym, nextFiller < filler.count {
                out[i].latitude = filler[nextFiller].0; out[i].longitude = filler[nextFiller].1
                nextFiller += 1
            }
        }
        return out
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
        var s = s
        #if DEBUG
        s.spots = Self.withDebugCoordinates(s.spots)
        // HQ_FAKE_LIVE=<spot id>:<minutes>:<minutes ago>: a live timing (3 samples) for screenshots.
        if let raw = ProcessInfo.processInfo.environment["HQ_FAKE_LIVE"] {
            let p = raw.split(separator: ":").map(String.init)
            if p.count == 3, let m = Int(p[1]), let ago = Double(p[2]) {
                s.liveTimings[p[0]] = LiveTiming(spotId: p[0], waitMinutes: m, sampleCount: 3,
                                                 lastAt: clock.addingTimeInterval(-ago * 60))
            }
        }
        #endif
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

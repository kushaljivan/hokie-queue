import Foundation

/// A student timing their own wait ("Start timer" ... "I have my food" / "I'm inside" for bars).
/// `weekday`/`slotStart` are the service-day slot of `startedAt`, derived like feedback's `LastView`
/// (after-midnight bar time belongs to the previous day), so they are captured by the engine at start.
public struct LineTimer: Codable, Equatable, Sendable {
    public var spotId: String
    public var startedAt: Date
    /// Minutes shown when the timer started; nil if there was no estimate.
    public var shownValue: Int?
    public var weekday: Int
    public var slotStart: Int

    /// A timer older than this was forgotten: it is dropped, never submitted.
    public static let maxAge: TimeInterval = 3 * 3600
    /// Shorter waits are taps by mistake.
    public static let minWait: TimeInterval = 20

    public init(spotId: String, startedAt: Date, shownValue: Int?, weekday: Int, slotStart: Int) {
        self.spotId = spotId; self.startedAt = startedAt; self.shownValue = shownValue
        self.weekday = weekday; self.slotStart = slotStart
    }

    public func elapsed(at now: Date) -> TimeInterval { now.timeIntervalSince(startedAt) }

    public func isExpired(at now: Date) -> Bool { elapsed(at: now) > Self.maxAge }

    /// The row to upload, or nil if the wait is outside 20 s ... 3 h.
    public func submission(at now: Date, installID: UUID) -> TimingSubmission? {
        let e = elapsed(at: now)
        guard e >= Self.minWait, e <= Self.maxAge else { return nil }
        return TimingSubmission(spotId: spotId, installId: installID, startedAt: startedAt,
                                waitSeconds: Int(e.rounded()), shownValue: shownValue,
                                weekday: weekday, slotStart: slotStart)
    }
}

extension EstimateEngine {
    /// Timing is offered for open, non-hall spots that show minutes (dining venues, bars).
    public func canTime(_ spotId: String, at now: Date) -> Bool {
        guard let spot = spots[spotId], spot.display == .minutes, !spot.isHall else { return false }
        return isOpen(spotId, at: now)
    }

    /// A timer started now, or nil if the spot can't be timed.
    public func lineTimer(for spotId: String, at now: Date) -> LineTimer? {
        guard canTime(spotId, at: now), let t = openCandidate(spotId, Eastern.candidates(for: now)) else { return nil }
        var shown: Int?
        if case .minutes(let n) = reading(for: spotId, at: now) { shown = n }
        return LineTimer(spotId: spotId, startedAt: now, shownValue: shown,
                         weekday: t.weekday, slotStart: Eastern.slot(t.minute))
    }
}

/// Persists the one running timer so it survives relaunch.
public final class LineTimerStore {
    static let key = "lineTimer"
    private let defaults: UserDefaults
    public init(defaults: UserDefaults) { self.defaults = defaults }

    public func save(_ t: LineTimer) {
        if let data = try? JSONEncoder().encode(t) { defaults.set(data, forKey: Self.key) }
    }

    /// The running timer, or nil. An expired (forgotten) timer is cleared silently.
    public func load(at now: Date) -> LineTimer? {
        guard let data = defaults.data(forKey: Self.key),
              let t = try? JSONDecoder().decode(LineTimer.self, from: data) else { return nil }
        if t.isExpired(at: now) { clear(); return nil }
        return t
    }

    public func clear() { defaults.removeObject(forKey: Self.key) }
}

/// One row of `public.timings`.
public struct TimingSubmission: Encodable, Equatable, Sendable {
    public var spotId: String
    public var installId: UUID
    public var startedAt: Date
    public var waitSeconds: Int
    public var shownValue: Int?
    public var weekday: Int
    public var slotStart: Int

    public init(spotId: String, installId: UUID, startedAt: Date, waitSeconds: Int,
                shownValue: Int?, weekday: Int, slotStart: Int) {
        self.spotId = spotId; self.installId = installId; self.startedAt = startedAt
        self.waitSeconds = waitSeconds; self.shownValue = shownValue
        self.weekday = weekday; self.slotStart = slotStart
    }

    enum CodingKeys: String, CodingKey {
        case spotId = "spot_id", installId = "install_id", startedAt = "started_at"
        case waitSeconds = "wait_seconds", shownValue = "shown_value", weekday, slotStart = "slot_start"
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(spotId, forKey: .spotId)
        try c.encode(installId, forKey: .installId)
        try c.encode(Self.timestamp(startedAt), forKey: .startedAt)
        try c.encode(waitSeconds, forKey: .waitSeconds)
        try c.encodeIfPresent(shownValue, forKey: .shownValue)
        try c.encode(weekday, forKey: .weekday)
        try c.encode(slotStart, forKey: .slotStart)
    }

    /// ISO 8601 UTC with milliseconds, e.g. `2027-01-15T08:00:00.250Z` (PostgREST timestamptz).
    static func timestamp(_ d: Date) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        f.timeZone = TimeZone(identifier: "UTC")
        return f.string(from: d)
    }
}

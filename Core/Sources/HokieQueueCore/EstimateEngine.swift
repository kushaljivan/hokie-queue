import Foundation

public enum BusynessLevel: Int, Sendable { case notBusy = 0, moderate, busy }

public enum WaitReading: Equatable, Sendable {
    case minutes(Int)
    case busyness(BusynessLevel)
    case occupancy(percent: Int, updatedAt: Date, isStale: Bool)
    case closed
    case noEstimate
    case liveUnavailable
}

/// Where a displayed reading came from: students' recent timings, or the typical-traffic estimate.
public enum ReadingSource: Equatable, Sendable {
    case estimate
    case live(minutesAgo: Int)
}

public struct DisplayReading: Equatable, Sendable {
    public let reading: WaitReading
    public let source: ReadingSource
    public init(reading: WaitReading, source: ReadingSource) { self.reading = reading; self.source = source }
}

public struct CurvePoint: Equatable, Sendable {
    public let time: ServiceTime
    public let date: Date
    public let value: Int
}

public struct EstimateEngine: Sendable {
    static let staleAfter: TimeInterval = 20 * 60
    /// A live timing is shown while its last line reached the front within this long.
    public static let liveMaxAge: TimeInterval = 30 * 60
    /// Live timings this far "in the future" (clock skew) still count, as "just now".
    static let liveSkew: TimeInterval = 5 * 60

    private struct Key: Hashable { let spotId: String; let weekday: Int; let slot: Int; let dayType: DayType }

    let spots: [String: Spot]
    private let periods: [String: [OpenPeriod]]
    private let estimates: [Key: Int]
    private let gameDays: Set<String>
    private let latestGym: [String: GymReading]
    private let live: [String: LiveTiming]

    public init(snapshot: Snapshot) {
        spots = Dictionary(snapshot.spots.map { ($0.id, $0) }, uniquingKeysWith: { _, b in b })
        periods = Dictionary(grouping: snapshot.periods, by: \.spotId)
        var est: [Key: Int] = [:]
        for e in snapshot.estimates {
            est[Key(spotId: e.spotId, weekday: e.weekday, slot: e.slotStart, dayType: e.dayType)] = e.value
        }
        estimates = est
        gameDays = snapshot.gameDays
        var gym: [String: GymReading] = [:]
        for r in snapshot.gym where r.fetchedAt > (gym[r.spotId]?.fetchedAt ?? .distantPast) { gym[r.spotId] = r }
        latestGym = gym
        live = snapshot.liveTimings
    }

    func openCandidate(_ spotId: String, _ candidates: [ServiceTime]) -> ServiceTime? {
        let ps = periods[spotId] ?? []
        return candidates.first { t in
            ps.contains { $0.weekday == t.weekday && t.minute >= $0.opensMin && t.minute < $0.closesMin }
        }
    }

    public func isOpen(_ spotId: String, at now: Date) -> Bool {
        openCandidate(spotId, Eastern.candidates(for: now)) != nil
    }

    private func value(_ spotId: String, weekday: Int, slot: Int, serviceDate: String) -> Int? {
        if gameDays.contains(serviceDate),
           let v = estimates[Key(spotId: spotId, weekday: weekday, slot: slot, dayType: .gameDay)] { return v }
        return estimates[Key(spotId: spotId, weekday: weekday, slot: slot, dayType: .regular)]
    }

    /// What the app shows: the estimate, replaced by a recent live timing when one is trustworthy.
    public func reading(for spotId: String, at now: Date) -> WaitReading {
        displayReading(for: spotId, at: now).reading
    }

    /// A live timing wins for open `.minutes` spots when its last timer reached the front within 30 min.
    /// A lone sample far above the estimate (> max(3x, +20 min)) is ignored as an outlier.
    public func displayReading(for spotId: String, at now: Date) -> DisplayReading {
        let est = estimateReading(for: spotId, at: now)
        let fallback = DisplayReading(reading: est, source: .estimate)
        guard spots[spotId]?.display == .minutes, let lt = live[spotId] else { return fallback }
        switch est {
        case .minutes(let e):
            if lt.sampleCount <= 1, lt.waitMinutes > max(3 * e, e + 20) { return fallback }
        case .noEstimate:
            break
        default:
            return fallback   // closed
        }
        let age = now.timeIntervalSince(lt.lastAt)
        guard age >= -Self.liveSkew, age <= Self.liveMaxAge else { return fallback }
        return DisplayReading(reading: .minutes(max(0, lt.waitMinutes)), source: .live(minutesAgo: max(0, Int(age / 60))))
    }

    /// The typical-traffic estimate (or gym reading), ignoring live timings.
    public func estimateReading(for spotId: String, at now: Date) -> WaitReading {
        guard let spot = spots[spotId] else { return .noEstimate }
        if spot.display == .occupancy {
            if !(periods[spotId] ?? []).isEmpty, !isOpen(spotId, at: now) { return .closed }
            guard let r = latestGym[spotId] else { return .liveUnavailable }
            let stale = now.timeIntervalSince(r.fetchedAt) > Self.staleAfter
            return .occupancy(percent: r.percent, updatedAt: r.fetchedAt, isStale: stale)
        }
        guard let t = openCandidate(spotId, Eastern.candidates(for: now)) else { return .closed }
        guard let v = value(spotId, weekday: t.weekday, slot: Eastern.slot(t.minute), serviceDate: t.serviceDate) else {
            return .noEstimate
        }
        switch spot.display {
        case .busyness: return .busyness(BusynessLevel(rawValue: min(max(v, 0), 2)) ?? .notBusy)
        default: return .minutes(max(v, 0))
        }
    }

    /// Service time whose day drives the curve: the open candidate, else today's.
    private func anchor(_ spotId: String, _ now: Date) -> ServiceTime {
        let c = Eastern.candidates(for: now)
        return openCandidate(spotId, c) ?? c[0]
    }

    private func points(_ spotId: String, day: ServiceTime) -> [CurvePoint] {
        guard let spot = spots[spotId], spot.display != .occupancy else { return [] }
        var slots = Set<Int>()
        for p in periods[spotId] ?? [] where p.weekday == day.weekday {
            var s = (p.opensMin + 14) / 15 * 15
            while s < p.closesMin { slots.insert(s); s += 15 }
        }
        return slots.sorted().compactMap { s in
            guard let v = value(spotId, weekday: day.weekday, slot: s, serviceDate: day.serviceDate) else { return nil }
            let t = ServiceTime(weekday: day.weekday, minute: s, serviceDate: day.serviceDate)
            return CurvePoint(time: t, date: Eastern.date(for: t), value: v)
        }
    }

    public func curve(for spotId: String, at now: Date) -> [CurvePoint] {
        points(spotId, day: anchor(spotId, now))
    }

    public func bestUpcoming(for spotId: String, at now: Date) -> CurvePoint? {
        let a = anchor(spotId, now)
        let current = Eastern.slot(a.minute)
        var best: CurvePoint?
        for p in points(spotId, day: a) where p.time.minute >= current {
            if best == nil || p.value < best!.value { best = p }
        }
        return best
    }
}

import Foundation

/// A latitude/longitude pair in degrees. Used only in memory on the device.
public struct GeoPoint: Hashable, Sendable {
    public var latitude: Double
    public var longitude: Double
    public init(latitude: Double, longitude: Double) { self.latitude = latitude; self.longitude = longitude }
}

/// "You're at Squires": the spots you're standing at and the lines you can start timing there.
public struct Shortcut: Equatable, Sendable {
    public struct Option: Equatable, Sendable {
        public let spot: Spot
        /// Current estimate, if any.
        public let minutes: Int?
    }
    /// Open spots within the radius, nearest first.
    public let titleSpots: [Spot]
    /// Timer-eligible open lines among `titleSpots` (venues or standalone minutes spots), at most 4.
    public let options: [Option]
    /// Timeable lines left out by the cap ("+N more").
    public let moreCount: Int
    /// Nearest hall among `titleSpots` ("+N more" opens it).
    public var moreHall: Spot? { titleSpots.first(where: \.isHall) }

    public var nearest: Spot { titleSpots[0] }

    /// "You're at Squires Food Court" or "You're near Owens Food Court & Hokie Grill & Co.".
    public var title: String {
        titleSpots.count == 1 ? "You're at \(nearest.name)"
            : "You're near " + titleSpots.map(\.name).joined(separator: " & ")
    }

    /// A lone standalone spot (a bar): shown as one "Start timer" button instead of chips.
    public var isSingleStandalone: Bool { options.count == 1 && options[0].spot.parentId == nil }
}

/// Pure distance helpers for nearby-first sorting and the "You're at" shortcut.
public enum Nearby {
    public static let shortcutRadius: Double = 60
    public static let maxOptions = 4
    /// Walking pace for captions.
    public static let walkMetersPerMinute: Double = 80
    /// Walk captions are shown up to this distance.
    public static let captionMaxMeters: Double = 2000

    /// Great-circle distance in meters (haversine).
    public static func meters(_ a: GeoPoint, _ b: GeoPoint) -> Double {
        let r = 6_371_000.0
        let φ1 = a.latitude * .pi / 180, φ2 = b.latitude * .pi / 180
        let dφ = φ2 - φ1, dλ = (b.longitude - a.longitude) * .pi / 180
        let h = sin(dφ / 2) * sin(dφ / 2) + cos(φ1) * cos(φ2) * sin(dλ / 2) * sin(dλ / 2)
        return 2 * r * asin(min(1, sqrt(h)))
    }

    /// The spot's own coordinates, or its parent hall's for a venue.
    public static func coordinate(of spot: Spot, spots: [Spot]) -> GeoPoint? {
        if let lat = spot.latitude, let lon = spot.longitude { return GeoPoint(latitude: lat, longitude: lon) }
        guard let pid = spot.parentId, let parent = spots.first(where: { $0.id == pid }),
              let lat = parent.latitude, let lon = parent.longitude else { return nil }
        return GeoPoint(latitude: lat, longitude: lon)
    }

    /// Meters from `location` to `spot` (venues use their hall's coordinates); nil without coordinates.
    public static func distance(from location: GeoPoint, to spot: Spot, spots: [Spot]) -> Double? {
        coordinate(of: spot, spots: spots).map { meters(location, $0) }
    }

    /// Active top-level spots with coordinates within `radius` meters, nearest first.
    public static func nearbySpots(spots: [Spot], location: GeoPoint, radius: Double) -> [(spot: Spot, meters: Double)] {
        var out: [(spot: Spot, meters: Double)] = []
        for s in spots where s.active && s.parentId == nil {
            if let d = distance(from: location, to: s, spots: spots), d <= radius { out.append((s, d)) }
        }
        return out.sorted { ($0.meters, $0.spot.sortOrder, $0.spot.id) < ($1.meters, $1.spot.sortOrder, $1.spot.id) }
    }

    /// Minutes on foot at 80 m/min, rounded up; 0 under 80 m ("<1 min").
    public static func walkMinutes(meters: Double) -> Int {
        meters < walkMetersPerMinute ? 0 : Int((meters / walkMetersPerMinute).rounded(.up))
    }

    /// "3 min walk", "<1 min walk", or nil beyond 2 km.
    public static func walkCaption(meters: Double) -> String? {
        guard meters <= captionMaxMeters else { return nil }
        let m = walkMinutes(meters: meters)
        return m == 0 ? "<1 min walk" : "\(m) min walk"
    }

    /// `items` nearest first; those without coordinates keep their relative order, after the rest.
    public static func sortedByDistance(_ items: [Spot], from location: GeoPoint, spots: [Spot]) -> [Spot] {
        let keyed = items.enumerated().map { (i, s) in (i, s, distance(from: location, to: s, spots: spots)) }
        let located = keyed.filter { $0.2 != nil }.sorted { ($0.2!, $0.0) < ($1.2!, $1.0) }
        return (located + keyed.filter { $0.2 == nil }).map(\.1)
    }

    /// Open spots first, then closed ones; each group nearest first (no coordinates last, original order).
    public static func sortedOpenFirst(_ items: [Spot], from location: GeoPoint, spots: [Spot],
                                       isOpen: (Spot) -> Bool) -> [Spot] {
        let sorted = sortedByDistance(items, from: location, spots: spots)
        return sorted.filter(isOpen) + sorted.filter { !isOpen($0) }
    }

    /// The "You're at" card: open (non-gym) top-level spots within 60 m and the open lines there that can be
    /// timed. Nil when none of them has a timeable line (busyness spots, closed halls, too far away).
    public static func shortcutOptions(snapshot: Snapshot, location: GeoPoint, at now: Date,
                                       engine: EstimateEngine) -> Shortcut? {
        let near = nearbySpots(spots: snapshot.spots, location: location, radius: shortcutRadius)
            .map(\.spot)
            .filter { $0.category != .gym && isOpen($0, engine: engine, at: now) }
        guard !near.isEmpty else { return nil }
        var options: [Shortcut.Option] = []
        for s in near {
            let lines = s.isHall ? engine.venues(of: s.id) : [s]
            for v in lines where engine.canTime(v.id, at: now) {
                var minutes: Int?
                if case .minutes(let m) = engine.reading(for: v.id, at: now) { minutes = m }
                options.append(.init(spot: v, minutes: minutes))
            }
        }
        guard !options.isEmpty else { return nil }
        return Shortcut(titleSpots: near, options: Array(options.prefix(maxOptions)),
                        moreCount: max(0, options.count - maxOptions))
    }

    /// A hall counts as open when it or any of its venues is.
    private static func isOpen(_ s: Spot, engine: EstimateEngine, at now: Date) -> Bool {
        if engine.isOpen(s.id, at: now) { return true }
        return s.isHall && engine.venues(of: s.id).contains { engine.isOpen($0.id, at: now) }
    }
}

/// Spots whose "You're at" card was closed with "×" (stored in UserDefaults as ids + time; no location).
/// A dismissal ends after 2 hours, or once the user has been more than 150 m from that spot.
public struct ShortcutDismissals: Codable, Equatable, Sendable {
    public static let duration: TimeInterval = 2 * 3600
    public static let clearMeters: Double = 150

    private var dismissedAt: [String: Date] = [:]
    public init() {}

    public var ids: [String] { dismissedAt.keys.sorted() }

    public mutating func dismiss(_ spotIds: [String], at now: Date) {
        for id in spotIds { dismissedAt[id] = now }
    }

    public func isDismissed(_ spotId: String, at now: Date) -> Bool {
        guard let at = dismissedAt[spotId] else { return false }
        return now.timeIntervalSince(at) < Self.duration
    }

    /// Drops expired entries and those more than 150 m from `location` (or missing from `spots`).
    public mutating func expire(location: GeoPoint?, spots: [Spot], at now: Date) {
        for (id, at) in dismissedAt {
            var far = false
            if let location {
                far = spots.first(where: { $0.id == id })
                    .flatMap { Nearby.distance(from: location, to: $0, spots: spots) }
                    .map { $0 > Self.clearMeters } ?? true
            }
            if far || now.timeIntervalSince(at) >= Self.duration { dismissedAt[id] = nil }
        }
    }
}

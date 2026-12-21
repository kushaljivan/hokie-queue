import Foundation

public enum Category: String, Codable, Sendable { case dining, gym, nightlife }
public enum DisplayMode: String, Codable, Sendable { case minutes, busyness, occupancy }
public enum DayType: String, Codable, Sendable { case regular, gameDay = "game_day" }

public struct Spot: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var category: Category
    public var display: DisplayMode
    public var parentId: String?
    public var isHall: Bool
    public var subtitle: String?
    public var latitude: Double?
    public var longitude: Double?
    public var sortOrder: Int
    public var active: Bool

    public init(id: String, name: String, category: Category, display: DisplayMode,
                parentId: String? = nil, isHall: Bool = false, subtitle: String? = nil,
                latitude: Double? = nil, longitude: Double? = nil,
                sortOrder: Int = 0, active: Bool = true) {
        self.id = id; self.name = name; self.category = category; self.display = display
        self.parentId = parentId; self.isHall = isHall; self.subtitle = subtitle
        self.latitude = latitude; self.longitude = longitude
        self.sortOrder = sortOrder; self.active = active
    }
}

/// `closesMin` may exceed 1440 (after midnight, same service day).
public struct OpenPeriod: Codable, Sendable {
    public var spotId: String
    public var weekday: Int
    public var opensMin: Int
    public var closesMin: Int
    public init(spotId: String, weekday: Int, opensMin: Int, closesMin: Int) {
        self.spotId = spotId; self.weekday = weekday; self.opensMin = opensMin; self.closesMin = closesMin
    }
}

public struct Estimate: Codable, Sendable {
    public var spotId: String
    public var weekday: Int
    public var slotStart: Int
    public var value: Int
    public var dayType: DayType
    public init(spotId: String, weekday: Int, slotStart: Int, value: Int, dayType: DayType) {
        self.spotId = spotId; self.weekday = weekday; self.slotStart = slotStart
        self.value = value; self.dayType = dayType
    }
}

public struct GymReading: Codable, Sendable {
    public var spotId: String
    public var percent: Int
    public var fetchedAt: Date
    public init(spotId: String, percent: Int, fetchedAt: Date) {
        self.spotId = spotId; self.percent = percent; self.fetchedAt = fetchedAt
    }
}

/// Students' own timings from the last 45 minutes, aggregated per spot by `recent_timings()` (no raw rows).
public struct LiveTiming: Codable, Equatable, Sendable {
    public var spotId: String
    /// Median wait of the recent timings, in minutes.
    public var waitMinutes: Int
    public var sampleCount: Int
    /// When the most recent timer was finished (food in hand, or inside for bars).
    public var lastAt: Date
    public init(spotId: String, waitMinutes: Int, sampleCount: Int, lastAt: Date) {
        self.spotId = spotId; self.waitMinutes = waitMinutes; self.sampleCount = sampleCount; self.lastAt = lastAt
    }
}

public struct Snapshot: Codable, Sendable {
    public var spots: [Spot]
    public var periods: [OpenPeriod]
    public var estimates: [Estimate]
    /// "yyyy-MM-dd" Eastern dates.
    public var gameDays: Set<String>
    public var gym: [GymReading]
    public var fetchedAt: Date
    /// Recent student timings by spot id (empty when unavailable).
    public var liveTimings: [String: LiveTiming]
    public init(spots: [Spot], periods: [OpenPeriod], estimates: [Estimate],
                gameDays: Set<String>, gym: [GymReading], fetchedAt: Date, liveTimings: [String: LiveTiming] = [:]) {
        self.spots = spots; self.periods = periods; self.estimates = estimates
        self.gameDays = gameDays; self.gym = gym; self.fetchedAt = fetchedAt; self.liveTimings = liveTimings
    }

    enum CodingKeys: String, CodingKey { case spots, periods, estimates, gameDays, gym, fetchedAt, liveTimings }

    /// Snapshots cached before live timings existed decode with none.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        spots = try c.decode([Spot].self, forKey: .spots)
        periods = try c.decode([OpenPeriod].self, forKey: .periods)
        estimates = try c.decode([Estimate].self, forKey: .estimates)
        gameDays = try c.decode(Set<String>.self, forKey: .gameDays)
        gym = try c.decode([GymReading].self, forKey: .gym)
        fetchedAt = try c.decode(Date.self, forKey: .fetchedAt)
        liveTimings = try c.decodeIfPresent([String: LiveTiming].self, forKey: .liveTimings) ?? [:]
    }
}

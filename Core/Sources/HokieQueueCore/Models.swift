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

public struct Snapshot: Codable, Sendable {
    public var spots: [Spot]
    public var periods: [OpenPeriod]
    public var estimates: [Estimate]
    /// "yyyy-MM-dd" Eastern dates.
    public var gameDays: Set<String>
    public var gym: [GymReading]
    public var fetchedAt: Date
    public init(spots: [Spot], periods: [OpenPeriod], estimates: [Estimate],
                gameDays: Set<String>, gym: [GymReading], fetchedAt: Date) {
        self.spots = spots; self.periods = periods; self.estimates = estimates
        self.gameDays = gameDays; self.gym = gym; self.fetchedAt = fetchedAt
    }
}

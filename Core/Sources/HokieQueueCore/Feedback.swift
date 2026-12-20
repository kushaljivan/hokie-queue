import Foundation

public enum FeedbackAnswer: String, Codable, Sendable { case lower, right, higher }

public struct LastView: Codable, Equatable, Sendable {
    public var spotId: String
    public var spotName: String
    public var display: DisplayMode
    public var shownValue: Int
    public var weekday: Int
    public var slotStart: Int
    public var viewedAt: Date
    public var resolved: Bool

    public init(spotId: String, spotName: String, display: DisplayMode, shownValue: Int,
                weekday: Int, slotStart: Int, viewedAt: Date, resolved: Bool = false) {
        self.spotId = spotId; self.spotName = spotName; self.display = display
        self.shownValue = shownValue; self.weekday = weekday; self.slotStart = slotStart
        self.viewedAt = viewedAt; self.resolved = resolved
    }
}

extension EstimateEngine {
    /// A view worth asking about: only `.minutes` or `.busyness` readings.
    public func lastView(for spotId: String, at now: Date) -> LastView? {
        guard let spot = spots[spotId], let t = openCandidate(spotId, Eastern.candidates(for: now)) else { return nil }
        let shown: Int
        switch reading(for: spotId, at: now) {
        case .minutes(let n): shown = n
        case .busyness(let level): shown = level.rawValue
        default: return nil
        }
        return LastView(spotId: spotId, spotName: spot.name, display: spot.display, shownValue: shown,
                        weekday: t.weekday, slotStart: Eastern.slot(t.minute), viewedAt: now, resolved: false)
    }
}

public enum FeedbackPolicy {
    static let window: TimeInterval = 12 * 3600

    public static func shouldPrompt(_ v: LastView?, now: Date) -> Bool {
        guard let v, !v.resolved, v.display != .occupancy else { return false }
        let age = now.timeIntervalSince(v.viewedAt)
        return age >= 0 && age <= window
    }

    public static func buttonTitles(for d: DisplayMode) -> [(FeedbackAnswer, String)] {
        switch d {
        case .minutes: return [(.lower, "Shorter"), (.right, "About right"), (.higher, "Longer")]
        case .busyness: return [(.lower, "Less busy"), (.right, "About right"), (.higher, "Busier")]
        case .occupancy: return []
        }
    }
}

public final class LastViewStore {
    static let key = "lastView"
    private let defaults: UserDefaults
    public init(defaults: UserDefaults) { self.defaults = defaults }

    public func record(_ v: LastView) {
        if let data = try? JSONEncoder().encode(v) { defaults.set(data, forKey: Self.key) }
    }

    public var current: LastView? {
        guard let data = defaults.data(forKey: Self.key) else { return nil }
        return try? JSONDecoder().decode(LastView.self, from: data)
    }

    public func markResolved() {
        guard var v = current else { return }
        v.resolved = true
        record(v)
    }
}

public struct FeedbackSubmission: Encodable, Sendable {
    public var spotId: String
    public var installId: UUID
    public var shownValue: Int
    public var weekday: Int
    public var slotStart: Int
    public var answer: FeedbackAnswer

    public init(spotId: String, installId: UUID, shownValue: Int, weekday: Int, slotStart: Int, answer: FeedbackAnswer) {
        self.spotId = spotId; self.installId = installId; self.shownValue = shownValue
        self.weekday = weekday; self.slotStart = slotStart; self.answer = answer
    }

    enum CodingKeys: String, CodingKey {
        case spotId = "spot_id", installId = "install_id", shownValue = "shown_value"
        case weekday, slotStart = "slot_start", answer
    }
}

public enum InstallID {
    static let key = "installID"
    public static func get(_ defaults: UserDefaults) -> UUID {
        if let s = defaults.string(forKey: key), let id = UUID(uuidString: s) { return id }
        let id = UUID()
        defaults.set(id.uuidString, forKey: key)
        return id
    }
}

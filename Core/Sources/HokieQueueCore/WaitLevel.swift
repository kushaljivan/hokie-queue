import Foundation

public enum WaitLevel: Sendable {
    case short, medium, long

    public static func of(_ r: WaitReading, category: Category) -> WaitLevel? {
        switch r {
        case .minutes(let m):
            switch category {
            case .nightlife: return m <= 5 ? .short : (m >= 20 ? .long : .medium)
            default: return m <= 5 ? .short : (m >= 12 ? .long : .medium)
            }
        case .busyness(let b):
            switch b { case .notBusy: return .short; case .moderate: return .medium; case .busy: return .long }
        case .occupancy(let p, _, _):
            return p < 40 ? .short : (p >= 75 ? .long : .medium)
        case .closed, .noEstimate, .liveUnavailable:
            return nil
        }
    }
}

public extension WaitReading {
    var primaryText: String {
        switch self {
        case .minutes(let m): return m == 0 ? "No line" : "~\(m)"
        case .busyness(let b):
            switch b { case .notBusy: return "Not busy"; case .moderate: return "Moderate"; case .busy: return "Busy" }
        case .occupancy(let p, _, _): return "\(p)"
        case .closed: return "Closed"
        case .noEstimate: return "No estimate yet"
        case .liveUnavailable: return "Live data unavailable"
        }
    }

    var unitText: String? {
        switch self {
        case .minutes(let m): return m == 0 ? nil : "min"
        case .occupancy: return "%"
        default: return nil
        }
    }
}

import Foundation

public struct HallSummary: Equatable, Sendable {
    public let openCount: Int
    public let minMinutes: Int?
    public let maxMinutes: Int?
    public let shortest: Spot?
}

extension EstimateEngine {
    /// Active venues of a hall, sorted by `sortOrder`.
    public func venues(of hallId: String) -> [Spot] {
        spots.values
            .filter { $0.parentId == hallId && $0.active }
            .sorted { ($0.sortOrder, $0.id) < ($1.sortOrder, $1.id) }
    }

    /// Counts only open venues with a `.minutes` reading.
    public func hallSummary(_ hallId: String, at now: Date) -> HallSummary {
        var vals: [(Spot, Int)] = []
        for v in venues(of: hallId) {
            if case .minutes(let n) = reading(for: v.id, at: now) { vals.append((v, n)) }
        }
        var best: (Spot, Int)?
        for p in vals where best == nil || p.1 < best!.1 { best = p }  // strict: earliest sortOrder wins ties
        return HallSummary(openCount: vals.count,
                           minMinutes: vals.map(\.1).min(),
                           maxMinutes: vals.map(\.1).max(),
                           shortest: best?.0)
    }
}

import Foundation

/// Pure helpers for the Home Screen widget.
public enum WidgetPicker {
    /// The unconfigured widget's spots: open dining lines (not halls) that show minutes and have an
    /// estimate at `date`, shortest wait first (ties: `sortOrder`, then id).
    public static func defaultSpots(snapshot: Snapshot, at date: Date, limit: Int) -> [Spot] {
        let engine = EstimateEngine(snapshot: snapshot)
        var rows: [(Spot, Int)] = []
        for s in snapshot.spots where s.active && s.category == .dining && !s.isHall && s.display == .minutes {
            if case .minutes(let m) = engine.reading(for: s.id, at: date) { rows.append((s, m)) }
        }
        rows.sort { ($0.1, $0.0.sortOrder, $0.0.id) < ($1.1, $1.0.sortOrder, $1.0.id) }
        return rows.prefix(max(0, limit)).map(\.0)
    }

    /// Timeline entry dates: `start`, then every 15-minute slot boundary after it, for `hours` hours.
    public static func entryDates(from start: Date, hours: Double) -> [Date] {
        let step: TimeInterval = 15 * 60
        let end = start.addingTimeInterval(hours * 3600)
        var dates = [start]
        var next = (start.timeIntervalSince1970 / step).rounded(.down) * step + step
        while next < end.timeIntervalSince1970 {
            dates.append(Date(timeIntervalSince1970: next))
            next += step
        }
        return dates
    }
}

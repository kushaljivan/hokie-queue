import Foundation

/// Sample data shared by unit tests and SwiftUI previews.
public extension Snapshot {
    /// Small fixture used by the engine tests. 2027-03-09 is a Tuesday.
    static func fixture(estimates: [Estimate] = [], gameDays: Set<String> = [], gym: [GymReading] = [],
                        gymHours: Bool = false) -> Snapshot {
        let spots = [
            Spot(id: "burger-37", name: "Burger 37", category: .dining, display: .minutes, parentId: "squires"),
            Spot(id: "d2", name: "D2", category: .dining, display: .busyness),
            Spot(id: "sharkeys", name: "Sharkey's", category: .nightlife, display: .minutes),
            Spot(id: "mccomas", name: "McComas", category: .gym, display: .occupancy),
        ]
        var periods = (2...6).map { OpenPeriod(spotId: "burger-37", weekday: $0, opensMin: 600, closesMin: 1200) }
        periods += (2...6).map { OpenPeriod(spotId: "d2", weekday: $0, opensMin: 600, closesMin: 1200) }
        if gymHours { periods += (1...7).map { OpenPeriod(spotId: "mccomas", weekday: $0, opensMin: 360, closesMin: 1380) } }
        periods.append(OpenPeriod(spotId: "sharkeys", weekday: 6, opensMin: 1260, closesMin: 1560))
        return Snapshot(spots: spots, periods: periods, estimates: estimates, gameDays: gameDays,
                        gym: gym, fetchedAt: previewDate(3, 9, 12, 0))
    }

    /// Tuesday 2027-03-09 12:10 PM Eastern: the moment `preview` is built for.
    static var previewNow: Date { previewDate(3, 9, 12, 10) }

    /// A realistic campus: Squires hall (3 venues, one closed), Turner hall, single spots, a busyness hall,
    /// nightlife and gyms. Estimates exist for the 12:00 slot every day.
    static var preview: Snapshot {
        var spots: [Spot] = []
        var periods: [OpenPeriod] = []
        var estimates: [Estimate] = []

        func add(_ s: Spot, open: Int = 420, close: Int = 1320, days: ClosedRange<Int> = 1...7, value: Int? = nil) {
            spots.append(s)
            for d in days { periods.append(OpenPeriod(spotId: s.id, weekday: d, opensMin: open, closesMin: close)) }
            if let value {
                for d in days { estimates.append(Estimate(spotId: s.id, weekday: d, slotStart: 720, value: value, dayType: .regular)) }
            }
        }

        add(Spot(id: "squires", name: "Squires Food Court", category: .dining, display: .minutes, isHall: true, sortOrder: 1))
        add(Spot(id: "burger-37", name: "Burger 37", category: .dining, display: .minutes, parentId: "squires", sortOrder: 1), value: 9)
        add(Spot(id: "chick", name: "Chicken Express", category: .dining, display: .minutes, parentId: "squires", sortOrder: 2), value: 3)
        add(Spot(id: "pizza", name: "Pizza Corner", category: .dining, display: .minutes, parentId: "squires", sortOrder: 3), days: 1...1, value: 5)
        add(Spot(id: "turner", name: "Turner Place", category: .dining, display: .minutes, isHall: true, sortOrder: 2))
        add(Spot(id: "t-grill", name: "Turner Grill", category: .dining, display: .minutes, parentId: "turner", sortOrder: 1), value: 14)
        add(Spot(id: "west-end", name: "West End", category: .dining, display: .minutes, subtitle: "Steady", sortOrder: 3), value: 8)
        add(Spot(id: "d2", name: "D2", category: .dining, display: .busyness, subtitle: "Dietrick", sortOrder: 4), value: 2)
        add(Spot(id: "owens", name: "Owens", category: .dining, display: .busyness, subtitle: "Owens Food Court", sortOrder: 5), value: 1)
        add(Spot(id: "au-bon", name: "Au Bon Pain", category: .dining, display: .minutes, subtitle: "Newman Library", sortOrder: 6), days: 1...1, value: 4)
        add(Spot(id: "newman", name: "Newman Cafe", category: .dining, display: .minutes, subtitle: "Needs data", sortOrder: 7))
        add(Spot(id: "sharkeys", name: "Sharkey's", category: .nightlife, display: .minutes, subtitle: "Peaks around 11:30", sortOrder: 1),
            open: 1260, close: 1560, value: 25)
        add(Spot(id: "burg", name: "The Burg", category: .nightlife, display: .minutes, subtitle: "Filling up", sortOrder: 2),
            open: 1260, close: 1560, value: 15)
        add(Spot(id: "mccomas", name: "McComas", category: .gym, display: .occupancy, sortOrder: 1), open: 360, close: 1380)
        add(Spot(id: "war", name: "War Memorial", category: .gym, display: .occupancy, sortOrder: 2), open: 360, close: 1380)

        let now = previewNow
        let gym = [GymReading(spotId: "mccomas", percent: 22, fetchedAt: now.addingTimeInterval(-2 * 60)),
                   GymReading(spotId: "war", percent: 61, fetchedAt: now.addingTimeInterval(-35 * 60))]
        return Snapshot(spots: spots, periods: periods, estimates: estimates, gameDays: [], gym: gym,
                        fetchedAt: now.addingTimeInterval(-3 * 60))
    }

    private static func previewDate(_ mo: Int, _ d: Int, _ h: Int, _ mi: Int) -> Date {
        var c = DateComponents(); c.year = 2027; c.month = mo; c.day = d; c.hour = h; c.minute = mi
        return Eastern.calendar.date(from: c)!
    }
}

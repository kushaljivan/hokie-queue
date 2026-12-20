import Foundation

public struct ServiceTime: Hashable, Sendable {
    /// 1 = Sunday ... 7 = Saturday
    public var weekday: Int
    /// Minutes after midnight of the service day (may be >= 1440).
    public var minute: Int
    /// "yyyy-MM-dd" of the service day, Eastern.
    public var serviceDate: String
    public init(weekday: Int, minute: Int, serviceDate: String) {
        self.weekday = weekday; self.minute = minute; self.serviceDate = serviceDate
    }
}

public enum Eastern {
    public static let timeZone = TimeZone(identifier: "America/New_York")!

    public static var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = timeZone
        return c
    }

    private static func dateString(_ c: DateComponents) -> String {
        String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }

    /// [today @ m, yesterday @ m + 1440], today first.
    public static func candidates(for date: Date) -> [ServiceTime] {
        let cal = calendar
        let c = cal.dateComponents([.year, .month, .day, .weekday, .hour, .minute], from: date)
        let minute = c.hour! * 60 + c.minute!
        let today = ServiceTime(weekday: c.weekday!, minute: minute, serviceDate: dateString(c))
        let startOfToday = cal.startOfDay(for: date)
        let yesterdayDate = cal.date(byAdding: .day, value: -1, to: startOfToday)!
        let y = cal.dateComponents([.year, .month, .day, .weekday], from: yesterdayDate)
        let yesterday = ServiceTime(weekday: y.weekday!, minute: minute + 1440, serviceDate: dateString(y))
        return [today, yesterday]
    }

    /// Floor to a 15-minute slot.
    public static func slot(_ minute: Int) -> Int { minute / 15 * 15 }

    /// Midnight Eastern of the service date plus `minute` minutes (wall-clock arithmetic via Calendar).
    public static func date(for t: ServiceTime) -> Date {
        let parts = t.serviceDate.split(separator: "-").compactMap { Int($0) }
        precondition(parts.count == 3, "serviceDate must be yyyy-MM-dd")
        let cal = calendar
        var c = DateComponents()
        c.year = parts[0]; c.month = parts[1]; c.day = parts[2]
        let midnight = cal.date(from: c)!
        return cal.date(byAdding: .minute, value: t.minute, to: midnight)!
    }
}

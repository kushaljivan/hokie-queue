import Testing
import Foundation
@testable import HokieQueueCore

@Suite(.serialized)
struct ServiceTimeTests {
    static func et(_ y: Int, _ mo: Int, _ d: Int, _ h: Int, _ mi: Int) -> Date {
        var c = DateComponents(); c.year = y; c.month = mo; c.day = d; c.hour = h; c.minute = mi
        return Eastern.calendar.date(from: c)!
    }

    @Test func test_candidates_at_1am_saturday_include_friday_1500() {
        let c = Eastern.candidates(for: Self.et(2027, 1, 23, 1, 0))
        #expect(c.count == 2)
        #expect(c.contains(ServiceTime(weekday: 6, minute: 1500, serviceDate: "2027-01-22")))
        #expect(c.contains(ServiceTime(weekday: 7, minute: 60, serviceDate: "2027-01-23")))
        #expect(c.first == ServiceTime(weekday: 7, minute: 60, serviceDate: "2027-01-23"))
    }

    @Test func test_uses_eastern_not_device_zone() {
        let saved = NSTimeZone.default
        NSTimeZone.default = TimeZone(identifier: "America/Los_Angeles")!
        defer { NSTimeZone.default = saved }
        var c = DateComponents(); c.year = 2027; c.month = 1; c.day = 20; c.hour = 17; c.minute = 10
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
        let d = cal.date(from: c)!
        #expect(Eastern.candidates(for: d).first == ServiceTime(weekday: 4, minute: 730, serviceDate: "2027-01-20"))
    }

    @Test func test_dst_spring_forward() {
        // 02:00 EST jumps to 03:00 EDT; minute-of-day is wall clock, so 03:30 -> 210.
        let c = Eastern.candidates(for: Self.et(2027, 3, 14, 3, 30))
        #expect(c.first?.minute == 210)
        #expect(c.first?.serviceDate == "2027-03-14")
    }

    @Test func test_slot_floors_to_15() {
        #expect(Eastern.slot(734) == 720)
        #expect(Eastern.slot(1514) == 1500)
    }

    @Test func test_date_roundtrip() {
        let d = Eastern.date(for: ServiceTime(weekday: 6, minute: 1500, serviceDate: "2027-01-22"))
        #expect(d == Self.et(2027, 1, 23, 1, 0))
    }

    @Test func test_date_roundtrip_dst() {
        for d in [Self.et(2027, 3, 14, 3, 30), Self.et(2027, 11, 7, 12, 0)] {
            #expect(Eastern.date(for: Eastern.candidates(for: d)[0]) == d)
        }
        let d = Self.et(2027, 3, 15, 1, 0)
        #expect(Eastern.date(for: Eastern.candidates(for: d)[1]) == d)
    }
}

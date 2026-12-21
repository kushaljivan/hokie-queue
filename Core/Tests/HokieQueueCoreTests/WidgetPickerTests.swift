import Testing
import Foundation
@testable import HokieQueueCore

@Test func test_default_spots_shortest_open_minutes_first() {
    let snap = Snapshot.preview
    let ids = WidgetPicker.defaultSpots(snapshot: snap, at: Snapshot.previewNow, limit: 3).map(\.id)
    // chick 3, west-end 8, burger-37 9 (t-grill 14 next); halls, busyness, closed and no-estimate spots excluded.
    #expect(ids == ["chick", "west-end", "burger-37"])
    let four = WidgetPicker.defaultSpots(snapshot: snap, at: Snapshot.previewNow, limit: 4).map(\.id)
    #expect(four == ["chick", "west-end", "burger-37", "t-grill"])
}

@Test func test_default_spots_none_open() {
    // 3 AM Wednesday: nothing in the preview campus is open.
    let ids = WidgetPicker.defaultSpots(snapshot: .preview, at: et(2027, 3, 10, 3, 0), limit: 4)
    #expect(ids.isEmpty)
}

@Test func test_default_spots_ties_use_sort_order() {
    let snap = Snapshot.fixture(estimates: [est("burger-37", 3, 720, 5), est("sharkeys", 3, 720, 5)])
    // Sharkey's is nightlife (and closed): only dining counts.
    #expect(WidgetPicker.defaultSpots(snapshot: snap, at: et(2027, 3, 9, 12, 10), limit: 4).map(\.id) == ["burger-37"])
}

@Test func test_entry_dates_every_15_min_for_3h() {
    let now = et(2027, 3, 9, 12, 10)
    let dates = WidgetPicker.entryDates(from: now, hours: 3)
    #expect(dates.first == now)
    #expect(dates[1] == et(2027, 3, 9, 12, 15))
    #expect(dates[2] == et(2027, 3, 9, 12, 30))
    #expect(dates.last == et(2027, 3, 9, 15, 0))
    #expect(dates.count == 13)
}

@Test func test_entry_dates_on_boundary() {
    let now = et(2027, 3, 9, 12, 0)
    let dates = WidgetPicker.entryDates(from: now, hours: 1)
    #expect(dates == [et(2027, 3, 9, 12, 0), et(2027, 3, 9, 12, 15), et(2027, 3, 9, 12, 30), et(2027, 3, 9, 12, 45)])
}

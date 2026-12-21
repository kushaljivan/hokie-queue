import Testing
import Foundation
@testable import HokieQueueCore

/// Real campus coordinates (supabase/seed/spots.csv). Tuesday 2027-03-09 12:10 PM Eastern.
private enum Campus {
    static let now = et(2027, 3, 9, 12, 10)
    static let squires = GeoPoint(latitude: 37.22959, longitude: -80.41796)
    static let hokieGrill = GeoPoint(latitude: 37.22682, longitude: -80.41854)
    static let owens = GeoPoint(latitude: 37.22671, longitude: -80.41879)
    static let tots = GeoPoint(latitude: 37.22965, longitude: -80.41645)
    static let d2 = GeoPoint(latitude: 37.22454, longitude: -80.42111)

    /// `meters` due north of `p`.
    static func north(of p: GeoPoint, _ meters: Double) -> GeoPoint {
        GeoPoint(latitude: p.latitude + meters / 111_195, longitude: p.longitude)
    }

    static func snapshot(closed: Set<String> = []) -> Snapshot {
        var spots: [Spot] = []
        var periods: [OpenPeriod] = []
        var estimates: [Estimate] = []
        func add(_ id: String, _ name: String, _ cat: HokieQueueCore.Category = .dining, _ display: DisplayMode = .minutes,
                 parent: String? = nil, hall: Bool = false, at p: GeoPoint? = nil, order: Int, value: Int? = nil) {
            spots.append(Spot(id: id, name: name, category: cat, display: display, parentId: parent, isHall: hall,
                              latitude: p?.latitude, longitude: p?.longitude, sortOrder: order))
            if !closed.contains(id) && !(parent.map(closed.contains) ?? false) {
                periods += (1...7).map { OpenPeriod(spotId: id, weekday: $0, opensMin: 0, closesMin: 1440) }
            }
            if let value { estimates += (1...7).map { Estimate(spotId: id, weekday: $0, slotStart: 720, value: value, dayType: .regular) } }
        }
        add("squires", "Squires Food Court", hall: true, at: squires, order: 10)
        add("squires-burger-37", "Burger '37", parent: "squires", order: 11, value: 15)
        add("squires-corner-24", "Corner '24", parent: "squires", order: 12, value: 4)
        add("hokie-grill", "Hokie Grill & Co.", hall: true, at: hokieGrill, order: 30)
        add("hokie-grill-chick-fil-a", "Chick-fil-A", parent: "hokie-grill", order: 31, value: 12)
        add("hokie-grill-dunkin", "Dunkin'", parent: "hokie-grill", order: 33)   // open, no estimate
        add("d2", "D2", .dining, .busyness, at: d2, order: 38, value: 1)
        add("owens", "Owens Food Court", .dining, .busyness, at: owens, order: 39, value: 1)
        add("mccomas", "McComas Hall", .gym, .occupancy, order: 41)
        add("the-burg", "The Burg", .nightlife, order: 101)
        add("tots", "TOTS", .nightlife, at: tots, order: 102, value: 20)
        return Snapshot(spots: spots, periods: periods, estimates: estimates, gameDays: [], gym: [], fetchedAt: now)
    }

    static func shortcut(_ loc: GeoPoint, closed: Set<String> = []) -> Shortcut? {
        let snap = snapshot(closed: closed)
        return Nearby.shortcutOptions(snapshot: snap, location: loc, at: now, engine: EstimateEngine(snapshot: snap))
    }
}

@Test func test_distance_haversine_and_venue_uses_parent() {
    let snap = Campus.snapshot()
    let loc = Campus.north(of: Campus.squires, 30)
    let squires = snap.spots.first { $0.id == "squires" }!
    let burger = snap.spots.first { $0.id == "squires-burger-37" }!
    let d = Nearby.distance(from: loc, to: squires, spots: snap.spots)!
    #expect(abs(d - 30) < 0.5)
    #expect(Nearby.distance(from: loc, to: burger, spots: snap.spots) == d)
    let burg = snap.spots.first { $0.id == "the-burg" }!
    #expect(Nearby.distance(from: loc, to: burg, spots: snap.spots) == nil)
    // Owens and Hokie Grill are ~25 m apart.
    let og = Nearby.meters(Campus.owens, Campus.hokieGrill)
    #expect(og > 20 && og < 30)
}

@Test func test_nearby_spots_sorted_top_level_within_radius() {
    let snap = Campus.snapshot()
    let near = Nearby.nearbySpots(spots: snap.spots, location: Campus.owens, radius: 60)
    #expect(near.map(\.spot.id) == ["owens", "hokie-grill"])
    #expect(near[0].meters < 1)
}

@Test func test_walk_minutes_and_caption() {
    #expect(Nearby.walkMinutes(meters: 0) == 0)
    #expect(Nearby.walkMinutes(meters: 79) == 0)
    #expect(Nearby.walkMinutes(meters: 80) == 1)
    #expect(Nearby.walkMinutes(meters: 81) == 2)
    #expect(Nearby.walkMinutes(meters: 230) == 3)
    #expect(Nearby.walkCaption(meters: 50) == "<1 min walk")
    #expect(Nearby.walkCaption(meters: 230) == "3 min walk")
    #expect(Nearby.walkCaption(meters: 2000) == "25 min walk")
    #expect(Nearby.walkCaption(meters: 2001) == nil)
}

@Test func test_shortcut_squires_at_30m() {
    let s = Campus.shortcut(Campus.north(of: Campus.squires, 30))
    #expect(s?.title == "You're at Squires Food Court")
    #expect(s?.titleSpots.map(\.id) == ["squires"])
    #expect(s?.options.map(\.spot.id) == ["squires-burger-37", "squires-corner-24"])
    #expect(s?.options.map(\.minutes) == [15, 4])
    #expect(s?.isSingleStandalone == false)
}

@Test func test_shortcut_80m_away_is_nil() {
    #expect(Campus.shortcut(Campus.north(of: Campus.squires, 80)) == nil)
}

@Test func test_shortcut_owens_hokie_grill_combined() {
    // Standing at Owens: Owens (busyness, nearest) titles it; Hokie Grill's open venues are the chips.
    let s = Campus.shortcut(Campus.owens)
    #expect(s?.title == "You're near Owens Food Court & Hokie Grill & Co.")
    #expect(s?.nearest.id == "owens")
    #expect(s?.options.map(\.spot.id) == ["hokie-grill-chick-fil-a", "hokie-grill-dunkin"])
    #expect(s?.options.map(\.minutes) == [12, nil])
    #expect(s?.moreCount == 0)
    #expect(s?.moreHall?.id == "hokie-grill")   // nearest hall (Owens itself is not a hall)
}

@Test func test_shortcut_closed_spots_not_in_title() {
    let s = Campus.shortcut(Campus.owens, closed: ["owens"])
    #expect(s?.title == "You're at Hokie Grill & Co.")
}

@Test func test_shortcut_closed_hall_is_nil() {
    #expect(Campus.shortcut(Campus.north(of: Campus.squires, 10), closed: ["squires"]) == nil)
}

@Test func test_shortcut_busyness_only_is_nil() {
    #expect(Campus.shortcut(Campus.d2) == nil)
}

@Test func test_shortcut_bar_single_option() {
    let s = Campus.shortcut(Campus.north(of: Campus.tots, 20))
    #expect(s?.title == "You're at TOTS")
    #expect(s?.options.map(\.spot.id) == ["tots"])
    #expect(s?.isSingleStandalone == true)
}

@Test func test_shortcut_caps_options_at_4_with_more() {
    var snap = Campus.snapshot()
    for i in 0..<5 {
        snap.spots.append(Spot(id: "squires-x\(i)", name: "X\(i)", category: .dining, display: .minutes,
                               parentId: "squires", sortOrder: 20 + i))
        snap.periods += (1...7).map { OpenPeriod(spotId: "squires-x\(i)", weekday: $0, opensMin: 0, closesMin: 1440) }
    }
    let s = Nearby.shortcutOptions(snapshot: snap, location: Campus.squires, at: Campus.now,
                                   engine: EstimateEngine(snapshot: snap))
    // 7 timeable venues: 4 chips, "+3 more" opens the hall.
    #expect(s?.options.count == 4)
    #expect(s?.moreCount == 3)
    #expect(s?.moreHall?.id == "squires")
    #expect(s?.options.first?.spot.id == "squires-burger-37")
}

@Test func test_sort_by_distance_mixed_coords() {
    let snap = Campus.snapshot()
    let top = snap.spots.filter { $0.parentId == nil }
    // the-burg and mccomas have no coordinates: they keep their relative order, after the rest.
    let ids = Nearby.sortedByDistance(top, from: Campus.tots, spots: snap.spots).map(\.id)
    #expect(ids == ["tots", "squires", "hokie-grill", "owens", "d2", "mccomas", "the-burg"])
}

@Test func test_sort_open_first_then_distance() {
    let snap = Campus.snapshot(closed: ["squires"])
    let top = snap.spots.filter { $0.parentId == nil && $0.category == .dining }
    let engine = EstimateEngine(snapshot: snap)
    let ids = Nearby.sortedOpenFirst(top, from: Campus.tots, spots: snap.spots) { engine.isOpen($0.id, at: Campus.now) }
        .map(\.id)
    // Squires is nearest but closed: open spots by distance, then closed ones by distance.
    #expect(ids == ["hokie-grill", "owens", "d2", "squires"])
}

@Test func test_dismissals_expire_after_2h_or_150m() {
    let snap = Campus.snapshot()
    let t0 = Campus.now
    var d = ShortcutDismissals()
    d.dismiss(["owens", "hokie-grill"], at: t0)
    #expect(d.isDismissed("owens", at: t0.addingTimeInterval(60)))
    #expect(!d.isDismissed("squires", at: t0))
    #expect(!d.isDismissed("owens", at: t0.addingTimeInterval(2 * 3600)))

    // Still nearby (100 m): kept. More than 150 m from Owens but not Hokie Grill: only Owens clears.
    d.expire(location: Campus.north(of: Campus.owens, 100), spots: snap.spots, at: t0.addingTimeInterval(60))
    #expect(d.ids == ["hokie-grill", "owens"])
    d.expire(location: Campus.north(of: Campus.owens, 160), spots: snap.spots, at: t0.addingTimeInterval(60))
    #expect(d.ids == ["hokie-grill"])
    d.expire(location: nil, spots: snap.spots, at: t0.addingTimeInterval(2 * 3600))
    #expect(d.ids.isEmpty)

    // Round-trips through JSON (UserDefaults).
    var e = ShortcutDismissals(); e.dismiss(["tots"], at: t0)
    let back = try? JSONDecoder().decode(ShortcutDismissals.self, from: JSONEncoder().encode(e))
    #expect(back == e)
}

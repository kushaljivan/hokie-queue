import Testing
import Foundation
@testable import HokieQueueCore

private func freshDefaults() -> UserDefaults {
    let name = "order-" + UUID().uuidString
    let d = UserDefaults(suiteName: name)!
    d.removePersistentDomain(forName: name)
    return d
}

private func spot(_ id: String, _ order: Int, _ cat: HokieQueueCore.Category = .dining,
                  at p: GeoPoint? = nil) -> Spot {
    Spot(id: id, name: id, category: cat, display: .busyness, latitude: p?.latitude, longitude: p?.longitude,
         sortOrder: order)
}

private let d2 = spot("d2", 38, at: GeoPoint(latitude: 37.22454, longitude: -80.42111))
private let owens = spot("owens", 39, at: GeoPoint(latitude: 37.22671, longitude: -80.41879))
private let westEnd = spot("west-end", 20, at: GeoPoint(latitude: 37.22325, longitude: -80.42201))
private let byOrder = SectionOrder.bySortOrder

// MARK: apply

@Test func test_apply_without_saved_order_uses_fallback() {
    let out = SectionOrder.apply(saved: nil, spots: [owens, d2, westEnd], fallback: byOrder)
    #expect(out.map(\.id) == ["west-end", "d2", "owens"])
}

@Test func test_apply_saved_order_first() {
    let out = SectionOrder.apply(saved: ["owens", "d2", "west-end"], spots: [d2, westEnd, owens], fallback: byOrder)
    #expect(out.map(\.id) == ["owens", "d2", "west-end"])
}

@Test func test_apply_new_spot_appended_by_fallback() {
    let newA = spot("new-a", 50), newB = spot("new-b", 1)
    let out = SectionOrder.apply(saved: ["owens", "d2"], spots: [newA, d2, owens, newB], fallback: byOrder)
    #expect(out.map(\.id) == ["owens", "d2", "new-b", "new-a"])
}

@Test func test_apply_ignores_stale_and_duplicate_ids() {
    let out = SectionOrder.apply(saved: ["gone", "owens", "owens", "d2"], spots: [d2, owens], fallback: byOrder)
    #expect(out.map(\.id) == ["owens", "d2"])
}

@Test func test_sort_order_ties_break_by_id() {
    let out = SectionOrder.apply(saved: nil, spots: [spot("b", 1), spot("a", 1)], fallback: byOrder)
    #expect(out.map(\.id) == ["a", "b"])
}

// MARK: default orders

@Test func test_gyms_default_order_by_sort_order_regardless_of_location() {
    // As fetched (ordered by id), gyms have no coordinates; War Memorial and McComas must lead.
    let gyms = [spot("bouldering", 43, .gym), spot("esports", 42, .gym),
                spot("mccomas", 41, .gym), spot("war-memorial", 40, .gym)]
    let expected = ["war-memorial", "mccomas", "esports", "bouldering"]
    let squires = GeoPoint(latitude: 37.22959, longitude: -80.41796)
    for loc in [nil, squires] {
        let cmp = SectionOrder.defaultOrder(for: .gyms, location: loc, spots: gyms, openIds: ["bouldering"])
        #expect(SectionOrder.apply(saved: nil, spots: gyms, fallback: cmp).map(\.id) == expected)
    }
}

@Test func test_dining_default_without_location_open_first_then_sort_order() {
    let cmp = SectionOrder.defaultOrder(for: .allYouCanEat, location: nil, spots: [], openIds: ["owens", "west-end"])
    let out = SectionOrder.apply(saved: nil, spots: [d2, owens, westEnd], fallback: cmp)
    #expect(out.map(\.id) == ["west-end", "owens", "d2"])
}

@Test func test_dining_default_with_location_open_first_then_nearest() {
    let nearOwens = GeoPoint(latitude: 37.22671, longitude: -80.41879)
    let noCoords = spot("no-coords", 1)
    let all = [d2, owens, westEnd, noCoords]
    let cmp = SectionOrder.defaultOrder(for: .allYouCanEat, location: nearOwens, spots: all,
                                        openIds: ["d2", "west-end", "no-coords"])
    let out = SectionOrder.apply(saved: nil, spots: all, fallback: cmp)
    // Open: d2 (closer than west-end), west-end, then no-coords last among open; then closed owens.
    #expect(out.map(\.id) == ["d2", "west-end", "no-coords", "owens"])
}

// MARK: move

@Test func test_move_down_lands_after_target() {
    #expect(SectionOrder.moving("a", onto: "c", in: ["a", "b", "c", "d"]) == ["b", "c", "a", "d"])
}

@Test func test_move_up_lands_before_target() {
    #expect(SectionOrder.moving("d", onto: "b", in: ["a", "b", "c", "d"]) == ["a", "d", "b", "c"])
}

@Test func test_move_explicit_before_and_after() {
    let list = ["a", "b", "c"]
    #expect(SectionOrder.moving("c", before: "a", in: list) == ["c", "a", "b"])
    #expect(SectionOrder.moving("a", after: "c", in: list) == ["b", "c", "a"])
    #expect(SectionOrder.moving("a", after: "a", in: list) == list)
}

@Test func test_move_unknown_ids_leave_order_unchanged() {
    let list = ["a", "b"]
    #expect(SectionOrder.moving("x", onto: "a", in: list) == list)
    #expect(SectionOrder.moving("a", onto: "x", in: list) == list)
}

@Test func test_move_up_and_down_by_one() {
    let list = ["a", "b", "c"]
    #expect(SectionOrder.movingUp("b", in: list) == ["b", "a", "c"])
    #expect(SectionOrder.movingDown("b", in: list) == ["a", "c", "b"])
    #expect(SectionOrder.movingUp("a", in: list) == list)
    #expect(SectionOrder.movingDown("c", in: list) == list)
}

// MARK: drag payload

@Test func test_payload_round_trip_and_section_check() {
    let p = SectionOrder.payload(section: .allYouCanEat, id: "owens")
    #expect(SectionOrder.spotId(in: p, for: .allYouCanEat) == "owens")
    #expect(SectionOrder.spotId(in: p, for: .favorites) == nil)     // other section: rejected
    #expect(SectionOrder.spotId(in: "owens", for: .allYouCanEat) == nil)
}

// MARK: store

@Test func test_store_persists_per_section_independently() {
    let d = freshDefaults()
    let s = SectionOrderStore(defaults: d)
    #expect(s.order(for: .gyms) == nil)
    s.set(["owens", "d2"], for: .allYouCanEat)
    s.set(["mccomas", "war-memorial"], for: .gyms)
    #expect(s.order(for: .allYouCanEat) == ["owens", "d2"])
    #expect(s.order(for: .gyms) == ["mccomas", "war-memorial"])
    #expect(s.order(for: .grabAndGo) == nil)
    let reopened = SectionOrderStore(defaults: d)
    #expect(reopened.order(for: .allYouCanEat) == ["owens", "d2"])
    #expect((d.dictionary(forKey: "sectionOrder") as? [String: [String]])?["all-you-can-eat"] == ["owens", "d2"])
    reopened.reset(.allYouCanEat)
    #expect(reopened.order(for: .allYouCanEat) == nil)
    #expect(reopened.order(for: .gyms) == ["mccomas", "war-memorial"])
}

@Test func test_store_set_dedupes_and_empty_clears() {
    let s = SectionOrderStore(defaults: freshDefaults())
    s.set(["a", "b", "a"], for: .nightlife)
    #expect(s.order(for: .nightlife) == ["a", "b"])
    s.set([], for: .nightlife)
    #expect(s.order(for: .nightlife) == nil)
}

@Test func test_section_keys() {
    #expect(SectionKey.allCases.map(\.rawValue) == ["grab-and-go", "all-you-can-eat", "gyms", "nightlife", "favorites"])
}

@Test func test_accepted_drop_only_from_same_section_onto_another_card() {
    let order = ["owens", "d2"]
    let p = SectionOrder.payload(section: .allYouCanEat, id: "owens")
    #expect(SectionOrder.acceptedId(p, section: .allYouCanEat, target: "d2", order: order) == "owens")
    #expect(SectionOrder.acceptedId(p, section: .allYouCanEat, target: "owens", order: order) == nil)  // itself
    #expect(SectionOrder.acceptedId(p, section: .favorites, target: "d2", order: order) == nil)        // other section
    let favOwens = SectionOrder.payload(section: .favorites, id: "owens")
    #expect(SectionOrder.acceptedId(favOwens, section: .allYouCanEat, target: "d2", order: order) == nil)
    let stale = SectionOrder.payload(section: .allYouCanEat, id: "gone")
    #expect(SectionOrder.acceptedId(stale, section: .allYouCanEat, target: "d2", order: order) == nil)
    #expect(SectionOrder.acceptedId(nil, section: .allYouCanEat, target: "d2", order: order) == nil)
}

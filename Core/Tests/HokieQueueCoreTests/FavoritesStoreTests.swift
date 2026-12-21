import Testing
import Foundation
@testable import HokieQueueCore

private func freshDefaults() -> UserDefaults {
    let name = "fav-" + UUID().uuidString
    let d = UserDefaults(suiteName: name)!
    d.removePersistentDomain(forName: name)
    return d
}

@Test func test_favorites_empty_by_default() {
    let s = FavoritesStore(defaults: freshDefaults())
    #expect(s.ids.isEmpty)
    #expect(!s.contains("a"))
}

@Test func test_favorites_toggle_appends_in_order_and_removes() {
    let d = freshDefaults()
    let s = FavoritesStore(defaults: d)
    #expect(s.toggle("b") == true)
    #expect(s.toggle("a") == true)
    #expect(s.ids == ["b", "a"])
    #expect(s.contains("a"))
    #expect(s.toggle("b") == false)
    #expect(s.ids == ["a"])
    // Persisted under "favorites".
    #expect(d.stringArray(forKey: "favorites") == ["a"])
    #expect(FavoritesStore(defaults: d).ids == ["a"])
}

@Test func test_favorites_move() {
    let s = FavoritesStore(defaults: freshDefaults())
    for id in ["a", "b", "c", "d"] { s.toggle(id) }
    s.move(fromOffsets: [0], toOffset: 3)        // a after c (List-style destination)
    #expect(s.ids == ["b", "c", "a", "d"])
    s.move(fromOffsets: [2, 3], toOffset: 0)
    #expect(s.ids == ["a", "d", "b", "c"])
    s.move(fromOffsets: [9], toOffset: 0)        // out of range: ignored
    #expect(s.ids == ["a", "d", "b", "c"])
}

@Test func test_favorites_set_dedupes() {
    let s = FavoritesStore(defaults: freshDefaults())
    s.set(["x", "y", "x"])
    #expect(s.ids == ["x", "y"])
}

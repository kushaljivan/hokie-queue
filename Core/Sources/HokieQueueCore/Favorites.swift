import Foundation

/// The user's favorite spots (halls, venues, bars, gyms), in their own order. UserDefaults key "favorites".
public final class FavoritesStore {
    static let key = "favorites"
    private let defaults: UserDefaults
    public init(defaults: UserDefaults) { self.defaults = defaults }

    public var ids: [String] { defaults.stringArray(forKey: Self.key) ?? [] }

    public func contains(_ id: String) -> Bool { ids.contains(id) }

    /// Adds `id` at the end, or removes it. Returns whether it is now a favorite.
    @discardableResult
    public func toggle(_ id: String) -> Bool {
        var list = ids
        if let i = list.firstIndex(of: id) {
            list.remove(at: i)
            save(list)
            return false
        }
        list.append(id)
        save(list)
        return true
    }

    /// Replaces the list (duplicates dropped, first kept).
    public func set(_ list: [String]) {
        var seen = Set<String>()
        save(list.filter { seen.insert($0).inserted })
    }

    /// List-style reorder: moves the items at `source` before the item at `destination`.
    public func move(fromOffsets source: IndexSet, toOffset destination: Int) {
        var list = ids
        guard let last = source.last, last < list.count, destination >= 0, destination <= list.count else { return }
        let moving = source.map { list[$0] }
        let before = source.filter { $0 < destination }.count
        for i in source.reversed() { list.remove(at: i) }
        list.insert(contentsOf: moving, at: destination - before)
        save(list)
    }

    private func save(_ list: [String]) { defaults.set(list, forKey: Self.key) }
}

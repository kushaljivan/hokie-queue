import Foundation

/// A Now-tab section whose order the user can rearrange.
public enum SectionKey: String, CaseIterable, Sendable {
    case grabAndGo = "grab-and-go"
    case allYouCanEat = "all-you-can-eat"
    case gyms
    case nightlife
    case favorites
}

/// Pure ordering for Now sections: a user's saved order first, then the default order.
public enum SectionOrder {
    public typealias Comparator = (Spot, Spot) -> Bool

    /// `sortOrder`, then id.
    public static func bySortOrder(_ a: Spot, _ b: Spot) -> Bool { (a.sortOrder, a.id) < (b.sortOrder, b.id) }

    /// The section's default order. Gyms: always `sortOrder` (War Memorial, McComas, ...), never by distance.
    /// Others: open before closed; with a location, nearest first (spots without coordinates after those
    /// with); then `sortOrder`, then id.
    public static func defaultOrder(for section: SectionKey, location: GeoPoint?, spots: [Spot],
                                    openIds: Set<String>) -> Comparator {
        if section == .gyms { return bySortOrder }
        var distance: [String: Double] = [:]
        if let location {
            for s in spots { distance[s.id] = Nearby.distance(from: location, to: s, spots: spots) }
        }
        return { a, b in
            let oa = openIds.contains(a.id), ob = openIds.contains(b.id)
            if oa != ob { return oa }
            if location != nil {
                let da = distance[a.id] ?? .infinity, db = distance[b.id] ?? .infinity
                if da != db { return da < db }
            }
            return bySortOrder(a, b)
        }
    }

    /// Spots in `saved` come first, in that order; the rest (spots added since) follow by `fallback`.
    /// Saved ids that no longer exist are ignored. No saved order: all by `fallback`.
    public static func apply(saved: [String]?, spots: [Spot], fallback: Comparator) -> [Spot] {
        guard let saved, !saved.isEmpty else { return spots.sorted(by: fallback) }
        var byId: [String: Spot] = [:]
        for s in spots where byId[s.id] == nil { byId[s.id] = s }
        var placed = Set<String>()
        var out: [Spot] = []
        for id in saved {
            if let s = byId[id], placed.insert(id).inserted { out.append(s) }
        }
        return out + spots.filter { !placed.contains($0.id) }.sorted(by: fallback)
    }

    /// `id` moved to just before `target`.
    public static func moving(_ id: String, before target: String, in order: [String]) -> [String] {
        place(id, relativeTo: target, after: false, in: order)
    }

    /// `id` moved to just after `target`.
    public static func moving(_ id: String, after target: String, in order: [String]) -> [String] {
        place(id, relativeTo: target, after: true, in: order)
    }

    /// Drag-and-drop: `id` dropped on `target` takes the target's place: after it when moving down,
    /// before it when moving up.
    public static func moving(_ id: String, onto target: String, in order: [String]) -> [String] {
        guard let i = order.firstIndex(of: id), let t = order.firstIndex(of: target) else { return order }
        return place(id, relativeTo: target, after: i < t, in: order)
    }

    /// One place earlier (VoiceOver "Move up"); unchanged at the top.
    public static func movingUp(_ id: String, in order: [String]) -> [String] {
        guard let i = order.firstIndex(of: id), i > 0 else { return order }
        return moving(id, onto: order[i - 1], in: order)
    }

    /// One place later (VoiceOver "Move down"); unchanged at the bottom.
    public static func movingDown(_ id: String, in order: [String]) -> [String] {
        guard let i = order.firstIndex(of: id), i < order.count - 1 else { return order }
        return moving(id, onto: order[i + 1], in: order)
    }

    private static func place(_ id: String, relativeTo target: String, after: Bool, in order: [String]) -> [String] {
        guard id != target, order.contains(id), order.contains(target) else { return order }
        var list = order.filter { $0 != id }
        let t = list.firstIndex(of: target)!
        list.insert(id, at: after ? t + 1 : t)
        return list
    }

    // MARK: Drag payload

    /// The dragged string: "<section>|<spot id>", so a card only drops into its own section.
    public static func payload(section: SectionKey, id: String) -> String { "\(section.rawValue)|\(id)" }

    /// The spot id in `payload` if it was dragged from `section`, else nil.
    public static func spotId(in payload: String, for section: SectionKey) -> String? {
        let prefix = section.rawValue + "|"
        guard payload.hasPrefix(prefix) else { return nil }
        let id = String(payload.dropFirst(prefix.count))
        return id.isEmpty ? nil : id
    }

    /// The dragged spot id if `payload` may drop on `target`: same section, another card that is shown
    /// (`order`). Used both to accept the drop and to decide whether to show the drop indicator.
    public static func acceptedId(_ payload: String?, section: SectionKey, target: String, order: [String]) -> String? {
        guard let payload, let id = spotId(in: payload, for: section), id != target, order.contains(id) else { return nil }
        return id
    }
}

/// Saved custom orders by section (spot ids). UserDefaults key "sectionOrder" ([String: [String]]).
/// Favorites keep their order in FavoritesStore instead.
public final class SectionOrderStore {
    static let key = "sectionOrder"
    private let defaults: UserDefaults
    public init(defaults: UserDefaults) { self.defaults = defaults }

    public var all: [String: [String]] { defaults.dictionary(forKey: Self.key) as? [String: [String]] ?? [:] }

    public func order(for section: SectionKey) -> [String]? { all[section.rawValue] }

    /// Saves the complete order (duplicates dropped, first kept); an empty list clears it.
    public func set(_ ids: [String], for section: SectionKey) {
        var seen = Set<String>()
        let list = ids.filter { seen.insert($0).inserted }
        var dict = all
        dict[section.rawValue] = list.isEmpty ? nil : list
        defaults.set(dict, forKey: Self.key)
    }

    /// Back to the default order.
    public func reset(_ section: SectionKey) { set([], for: section) }
}

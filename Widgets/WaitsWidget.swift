import AppIntents
import SwiftUI
import WidgetKit
import HokieQueueCore

// MARK: Data

/// The widget fetches on its own (no App Group: the free personal team may not provision one) and keeps
/// the last snapshot in the extension's own caches directory so it still renders offline.
enum WidgetData {
    static let cache: SnapshotCache = {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        return SnapshotCache(directory: caches.appendingPathComponent("HokieQueueWidgets", isDirectory: true))
    }()

    /// Fresh snapshot (saved to the cache), else the cached one, else nil.
    static func load() async -> Snapshot? {
        if let api = AppConfig.makeAPI(), let fresh = try? await api.fetchSnapshot(now: Date()) {
            try? cache.save(fresh)
            return fresh
        }
        return cache.load()
    }

    /// Cached snapshot first (fast, for the spot picker), else a fetch.
    static func loadForPicker() async -> Snapshot? {
        if let cached = cache.load() { return cached }
        return await load()
    }
}

// MARK: Configuration

struct SpotEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Spot"
    static let defaultQuery = SpotQuery()

    var id: String
    var name: String
    var detail: String?

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", subtitle: detail.map { "\($0)" })
    }

    init(id: String, name: String, detail: String?) { self.id = id; self.name = name; self.detail = detail }

    init(_ spot: Spot, in snapshot: Snapshot) {
        let hall = spot.parentId.flatMap { pid in snapshot.spots.first { $0.id == pid }?.name }
        let kind: String
        switch spot.category {
        case .dining: kind = spot.isHall ? "Dining hall" : "Dining"
        case .gym: kind = "Gym"
        case .nightlife: kind = "Main St"
        }
        self.init(id: spot.id, name: spot.name, detail: hall ?? kind)
    }
}

struct SpotQuery: EntityQuery {
    init() {}

    private static func ordered(_ s: Snapshot) -> [Spot] {
        func rank(_ c: HokieQueueCore.Category) -> Int { c == .dining ? 0 : (c == .gym ? 1 : 2) }
        return s.spots.filter(\.active).sorted { (rank($0.category), $0.name) < (rank($1.category), $1.name) }
    }

    func entities(for identifiers: [String]) async throws -> [SpotEntity] {
        guard let s = await WidgetData.loadForPicker() else { return [] }
        return identifiers.compactMap { id in s.spots.first { $0.id == id }.map { SpotEntity($0, in: s) } }
    }

    func suggestedEntities() async throws -> [SpotEntity] {
        guard let s = await WidgetData.loadForPicker() else { return [] }
        return Self.ordered(s).map { SpotEntity($0, in: s) }
    }
}

struct SelectSpotsIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Choose spots"
    static let description = IntentDescription("Pick up to 4 spots. Leave empty to show the shortest waits right now.")

    @Parameter(title: "Spots", size: 4)
    var spots: [SpotEntity]?

    init() {}
}

// MARK: Timeline

struct WaitsProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> WaitsEntry { WaitsTimeline.placeholder }

    func snapshot(for configuration: SelectSpotsIntent, in context: Context) async -> WaitsEntry {
        let snap = context.isPreview ? (WidgetData.cache.load() ?? .preview) : await WidgetData.load()
        let ids = configuration.spots?.map(\.id)
        if context.isPreview, WidgetData.cache.load() == nil { return WaitsTimeline.placeholder }
        return WaitsTimeline.entry(snapshot: snap, ids: ids, at: Date())
    }

    /// One fetch per refresh; entries every 15 minutes (the estimate slot) for 3 hours; refresh after 1 hour.
    func timeline(for configuration: SelectSpotsIntent, in context: Context) async -> Timeline<WaitsEntry> {
        let now = Date()
        let snap = await WidgetData.load()
        let entries = WaitsTimeline.entries(snapshot: snap, ids: configuration.spots?.map(\.id), from: now)
        return Timeline(entries: entries, policy: .after(now.addingTimeInterval(60 * 60)))
    }
}

struct WaitsWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "Waits", intent: SelectSpotsIntent.self, provider: WaitsProvider()) { entry in
            WaitsEntryView(entry: entry)
        }
        .configurationDisplayName("Wait times")
        .description("Line waits at your spots, right on your Home Screen.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge,
                            .accessoryRectangular, .accessoryInline, .accessoryCircular])
    }
}

struct WaitsEntryView: View {
    @Environment(\.widgetFamily) private var family
    let entry: WaitsEntry

    var body: some View {
        switch family {
        case .accessoryCircular, .accessoryRectangular, .accessoryInline:
            WaitsWidgetView(entry: entry, family: family)
                .containerBackground(for: .widget) { Color.clear }
        default:
            WaitsWidgetView(entry: entry, family: family)
                .containerBackground(for: .widget) { Theme.background }
        }
    }
}

#if DEBUG
#Preview("Medium", as: .systemMedium) {
    WaitsWidget()
} timeline: {
    WaitsTimeline.entry(snapshot: .preview, ids: nil, at: Snapshot.previewNow)
}

#Preview("Small", as: .systemSmall) {
    WaitsWidget()
} timeline: {
    WaitsTimeline.entry(snapshot: .preview, ids: nil, at: Snapshot.previewNow)
}
#endif

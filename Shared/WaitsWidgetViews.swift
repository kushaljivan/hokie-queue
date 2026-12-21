import SwiftUI
import WidgetKit
import HokieQueueCore

// "Wait times" widget: entry model, timeline building and views. Compiled into the widget extension and
// the app (the app uses it only for the DEBUG widget gallery).

struct WaitsRow: Identifiable {
    var id: String
    var name: String
    /// Parent hall for a venue ("Squires Food Court").
    var hallName: String?
    var text: String
    var unit: String?
    var level: WaitLevel?
    var isClosed: Bool
    /// Long words ("Moderate", "Closed", "—") instead of a number.
    var isWord: Bool
    /// The wait comes from students' recent timings (tiny green dot).
    var isLive = false

    /// Inline / accessibility form: "Burger '37 ~8 min", "D2 Moderate", "Turner Place Closed".
    var summary: String { "\(name) \(text)\(unit.map { " \($0)" } ?? "")" }
}

struct WaitsEntry: TimelineEntry {
    var date: Date
    var rows: [WaitsRow]
    /// The user picked spots (else: shortest open waits right now).
    var isConfigured: Bool
    /// False when there is neither a fresh nor a cached snapshot.
    var hasData: Bool
}

enum WaitsTimeline {
    /// Rows the largest family shows.
    static let maxRows = 8

    static func row(_ spot: Spot, snapshot: Snapshot, engine: EstimateEngine, at date: Date) -> WaitsRow {
        let info = CardInfo.make(spot, engine: engine, now: date)
        let hall = spot.parentId.flatMap { pid in snapshot.spots.first { $0.id == pid }?.name }
        var row = WaitsRow(id: spot.id, name: spot.name, hallName: hall, text: info.badge.text, unit: info.badge.unit,
                           level: info.badge.level, isClosed: info.isClosed, isWord: info.badge.pill || info.badge.level == nil,
                           isLive: info.live != nil)
        switch engine.reading(for: spot.id, at: date) {
        case .noEstimate, .liveUnavailable, .occupancy(_, _, true):
            // No estimate, or a gym reading too old to trust.
            row.text = "—"; row.unit = nil; row.level = nil; row.isWord = true
        default:
            if spot.isHall, info.badge.small { row.text = "—"; row.unit = nil; row.level = nil; row.isWord = true }
        }
        return row
    }

    /// One entry at `date`. `ids` are the configured spots (nil or empty: shortest open waits).
    static func entry(snapshot: Snapshot?, ids: [String]?, at date: Date) -> WaitsEntry {
        guard let snapshot else { return WaitsEntry(date: date, rows: [], isConfigured: !(ids ?? []).isEmpty, hasData: false) }
        let engine = EstimateEngine(snapshot: snapshot)
        let spots: [Spot]
        if let ids, !ids.isEmpty {
            spots = ids.compactMap { id in snapshot.spots.first { $0.id == id } }
        } else {
            spots = WidgetPicker.defaultSpots(snapshot: snapshot, at: date, limit: maxRows)
        }
        let rows = spots.prefix(maxRows).map { row($0, snapshot: snapshot, engine: engine, at: date) }
        return WaitsEntry(date: date, rows: rows, isConfigured: !(ids ?? []).isEmpty, hasData: true)
    }

    /// One entry per 15-minute estimate slot for the next 3 hours, all from one snapshot.
    static func entries(snapshot: Snapshot?, ids: [String]?, from now: Date) -> [WaitsEntry] {
        WidgetPicker.entryDates(from: now, hours: 3).map { entry(snapshot: snapshot, ids: ids, at: $0) }
    }

    static var placeholder: WaitsEntry {
        var e = entry(snapshot: .preview, ids: nil, at: Snapshot.previewNow)
        e.date = .now
        return e
    }
}

// MARK: - Views

enum WidgetFonts {
    static func display(_ size: CGFloat) -> Font { .custom("FrauncesHQ-ExtraBold", fixedSize: size) }
    static func semibold(_ size: CGFloat) -> Font { .custom("FrauncesHQ-SemiBold", fixedSize: size) }

    static let clock: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = Eastern.timeZone
        f.dateFormat = "h:mm"
        return f
    }()
}

/// Wait number on a cream-tinted pill in the level color, like the app's WaitBadge but compact.
struct WidgetBadge: View {
    let row: WaitsRow
    var size: CGFloat = 16

    var body: some View {
        let c = Theme.colors(for: row.level)
        Group {
            if row.isWord {
                Text(row.text).font(.system(size: size * 0.75, weight: .bold))
                    .padding(.horizontal, 8).padding(.vertical, 4)
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 1.5) {
                    Text(row.text).font(WidgetFonts.display(size)).monospacedDigit()
                    if let u = row.unit { Text(u).font(.system(size: size * 0.6, weight: .bold)).opacity(0.8) }
                }
                .padding(.horizontal, 8).padding(.vertical, 2)
            }
        }
        .foregroundStyle(c.fg)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(c.bg))
        .lineLimit(1)
    }
}

struct WaitsWidgetView: View {
    let entry: WaitsEntry
    let family: WidgetFamily

    var body: some View {
        switch family {
        case .systemSmall: small
        case .systemMedium: list(maxRows: 4, large: false)
        case .systemLarge, .systemExtraLarge: list(maxRows: 8, large: true)
        case .accessoryRectangular: rectangular
        case .accessoryInline: inline
        case .accessoryCircular: circular
        default: small
        }
    }

    private var stamp: String { "Hokie Queue · \(WidgetFonts.clock.string(from: entry.date))" }

    private var emptyText: String {
        if !entry.hasData { return "Open Hokie Queue to load wait times" }
        return entry.isConfigured ? "Spots unavailable" : "No lines open right now"
    }

    private func empty() -> some View {
        Text(emptyText)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(Theme.cream.opacity(0.8))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    // MARK: Home Screen

    private var small: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let r = entry.rows.first {
                Text(r.name)
                    .font(WidgetFonts.semibold(17))
                    .foregroundStyle(Theme.cream)
                    .lineLimit(2).minimumScaleFactor(0.8)
                if let hall = r.hallName {
                    Text(hall).font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Theme.cream.opacity(0.65)).lineLimit(1)
                }
                Spacer(minLength: 4)
                bigNumber(r)
                Spacer(minLength: 4)
            } else {
                empty()
            }
            Text(stamp)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Theme.cream.opacity(0.6))
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .widgetURL(entry.rows.first.map { DeepLink.url(spotId: $0.id) })
    }

    private func bigNumber(_ r: WaitsRow) -> some View {
        let c = Theme.colors(for: r.level)
        return Group {
            if r.isWord {
                Text(r.text).font(WidgetFonts.display(24))
                    .padding(.horizontal, 12).padding(.vertical, 8)
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(r.text).font(WidgetFonts.display(40)).monospacedDigit()
                    if let u = r.unit { Text(u).font(.system(size: 15, weight: .bold)).opacity(0.8) }
                }
                .padding(.horizontal, 12).padding(.vertical, 2)
            }
        }
        .foregroundStyle(c.fg)
        .lineLimit(1).minimumScaleFactor(0.6)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(c.bg))
    }

    private func list(maxRows: Int, large: Bool) -> some View {
        let rows = Array(entry.rows.prefix(maxRows))
        return VStack(alignment: .leading, spacing: large ? 6 : 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(entry.isConfigured ? "YOUR SPOTS" : (large ? "SHORTEST WAITS NOW" : "SHORTEST WAITS"))
                    .font(.system(size: 10.5, weight: .bold)).tracking(0.6)
                    .foregroundStyle(Theme.cream.opacity(0.75))
                Spacer()
                Text(stamp)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Theme.cream.opacity(0.6))
            }
            if rows.isEmpty {
                empty()
            } else {
                ForEach(rows) { r in
                    Link(destination: DeepLink.url(spotId: r.id)) { listRow(r, large: large) }
                }
                Spacer(minLength: 0)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func listRow(_ r: WaitsRow, large: Bool) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 4) {
                    Text(r.name)
                        .font(.system(size: large ? 15 : 14, weight: .semibold))
                        .foregroundStyle(Theme.cream)
                        .lineLimit(1)
                    if r.isLive {
                        Circle().fill(Theme.colors(for: .short).bg).frame(width: 5, height: 5)
                            .accessibilityLabel("Timed by students")
                    }
                }
                if large, let hall = r.hallName {
                    Text(hall).font(.system(size: 11)).foregroundStyle(Theme.cream.opacity(0.6)).lineLimit(1)
                }
            }
            Spacer(minLength: 6)
            WidgetBadge(row: r, size: large ? 18 : 16)
        }
        .frame(minHeight: large ? 36 : 26)
        .opacity(r.isClosed ? 0.55 : 1)
        .accessibilityElement(children: .combine)
    }

    // MARK: Lock Screen

    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(entry.isConfigured ? "Hokie Queue" : "Shortest waits")
                .font(.system(size: 13, weight: .bold))
                .widgetAccentable()
            if entry.rows.isEmpty {
                Text(entry.hasData ? "No lines open" : "Open the app").font(.system(size: 13))
            }
            ForEach(entry.rows.prefix(2)) { r in
                HStack {
                    Text(r.name).lineLimit(1)
                    Spacer(minLength: 4)
                    Text(r.text + (r.unit.map { " \($0)" } ?? "")).fontWeight(.semibold).monospacedDigit()
                }
                .font(.system(size: 14))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .widgetURL(entry.rows.first.map { DeepLink.url(spotId: $0.id) })
    }

    private var inline: some View {
        Group {
            if let r = entry.rows.first {
                Text(r.summary)
            } else {
                Text("Hokie Queue")
            }
        }
        .widgetURL(entry.rows.first.map { DeepLink.url(spotId: $0.id) })
    }

    private var circular: some View {
        ZStack {
            AccessoryWidgetBackground()
            if let r = entry.rows.first {
                VStack(spacing: -2) {
                    Text(r.isWord ? (r.isClosed ? "—" : r.text) : r.text.replacingOccurrences(of: "~", with: ""))
                        .font(WidgetFonts.display(r.isWord ? 14 : 22))
                        .minimumScaleFactor(0.5).lineLimit(1)
                    Text(r.unit ?? (r.isClosed ? "closed" : ""))
                        .font(.system(size: 10, weight: .semibold))
                }
                .padding(4)
            } else {
                Image(systemName: "clock")
            }
        }
        .widgetURL(entry.rows.first.map { DeepLink.url(spotId: $0.id) })
        .accessibilityLabel(entry.rows.first?.summary ?? "Hokie Queue")
    }
}

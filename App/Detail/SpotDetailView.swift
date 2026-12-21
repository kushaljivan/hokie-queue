import SwiftUI
import Charts
import HokieQueueCore

struct SpotDetailView: View {
    @Environment(AppModel.self) private var model
    let spot: Spot
    /// Rendered share card for the current reading.
    @State private var shareImage: UIImage?

    var body: some View {
        ScreenBackground {
            ScrollView {
                if let engine = model.engine, let snap = model.snapshot {
                    content(engine, snap)
                        .padding(.horizontal, 16).padding(.top, 8)
                }
            }
            .contentMargins(.bottom, Theme.tabBarClearance, for: .scrollContent)
        }
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: Derived data

    private func content(_ engine: EstimateEngine, _ snap: Snapshot) -> some View {
        let now = model.now
        let display = engine.displayReading(for: spot.id, at: now)
        let reading = display.reading
        let level = WaitLevel.of(reading, category: spot.category)
        let isOpen = engine.isOpen(spot.id, at: now)
        let day = Self.serviceDay(spot.id, periods: snap.periods, now: now)
        let curve = engine.curve(for: spot.id, at: now)
        let hall = spot.parentId.flatMap { pid in snap.spots.first { $0.id == pid } }
        let hours = Self.hoursLine(spot.id, weekday: day.weekday, periods: snap.periods)
        let quiet = isOpen ? quietestNext(engine, now: now, reading: reading, day: day, periods: snap.periods) : nil
        return VStack(alignment: .leading, spacing: 14) {
            header(hall: hall, share: ShareCardView(spotName: spot.name, hallName: hall?.name, reading: reading,
                                                    level: level, source: display.source, now: now))
            readingCard(reading, level: level, isOpen: isOpen, source: display.source)
            LineTimerSection(spot: spot)
            if !curve.isEmpty {
                chartCard(curve, now: now, isOpen: isOpen, day: day)
            }
            if let quiet {
                Text(quiet)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.cream)
            }
            infoCard(hours: hours, isOpen: isOpen, day: day)
        }
    }

    private func header(hall: Spot?, share: ShareCardView) -> some View {
        HStack(alignment: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: 3) {
                if let hall {
                    Text(hall.name.uppercased())
                        .font(.system(size: 12, weight: .bold)).tracking(0.8)
                        .foregroundStyle(Theme.cream.opacity(0.65))
                }
                Text(spot.name)
                    .font(Theme.display(30, relativeTo: .largeTitle))
                    .foregroundStyle(Theme.cream)
            }
            Spacer(minLength: 8)
            headerButtons(share)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func headerButtons(_ card: ShareCardView) -> some View {
        let text = ShareText.message(spotName: spot.name, reading: card.reading, source: card.source, link: AppLinks.appStore)
        return HStack(spacing: 0) {
            Group {
                if let shareImage {
                    let image = Image(uiImage: shareImage)
                    ShareLink(item: image, message: Text(text), preview: SharePreview(spot.name, image: image)) { shareIcon }
                } else {
                    ShareLink(item: text) { shareIcon }
                }
            }
            .accessibilityLabel("Share wait")
            FavoriteButton(spot: spot)
        }
        .padding(.top, -6).padding(.trailing, -10)
        .task(id: "\(card.reading.primaryText)|\(String(describing: card.source))|\(Int(card.now.timeIntervalSince1970 / 60))") {
            shareImage = card.render()
            #if DEBUG
            // HQ_SHARE_PNG=1: save the card to Documents/share-card.png (checks / screenshots).
            if ProcessInfo.processInfo.environment["HQ_SHARE_PNG"] == "1", let data = shareImage?.pngData(),
               let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first {
                try? data.write(to: docs.appendingPathComponent("share-card.png"))
            }
            #endif
        }
    }

    private var shareIcon: some View {
        Image(systemName: "square.and.arrow.up")
            .font(.system(size: 18, weight: .semibold))
            .foregroundStyle(Theme.cream.opacity(0.85))
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
    }

    private func readingCard(_ r: WaitReading, level: WaitLevel?, isOpen: Bool, source: ReadingSource) -> some View {
        let c = Theme.colors(for: level)
        return VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(r.primaryText)
                    .font(Theme.display(r.unitText == nil && level == nil ? 28 : 52, relativeTo: .largeTitle))
                    .monospacedDigit()
                if let u = r.unitText { Text(u).font(.system(size: 20, weight: .bold)).opacity(0.8) }
            }
            .foregroundStyle(c.fg)
            if case .occupancy(_, let at, let stale) = r {
                Text((stale ? "Last updated " : "Updated ") + Self.timeString(at))
                    .font(.system(size: 13)).foregroundStyle(Theme.cardSecondary)
            } else if !isOpen {
                Text("Closed now").font(.system(size: 13)).foregroundStyle(Theme.cardSecondary)
            } else if case .live(let ago) = source {
                LiveLabel(text: Self.liveDetail(minutesAgo: ago), size: 13)
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(c.bg))
        .opacity({ if case .occupancy(_, _, true) = r { return 0.6 } else { return 1 } }())
    }

    private func chartCard(_ curve: [CurvePoint], now: Date, isOpen: Bool, day: ServiceTime) -> some View {
        let currentSlot = Eastern.slot(day.minute)
        let busy = spot.display == .busyness
        let first = curve.first!.date, last = curve.last!.date.addingTimeInterval(900)
        return VStack(alignment: .leading, spacing: 8) {
            Text(isOpen ? (busy ? "Today's busyness" : "Today's wait curve") : "Today")
                .font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.cream.opacity(0.8))
            Chart(curve, id: \.time) { p in
                RectangleMark(xStart: .value("Start", p.date), xEnd: .value("End", p.date.addingTimeInterval(780)),
                              yStart: .value("Base", 0), yEnd: .value(busy ? "Busyness" : "Wait", p.value))
                    .foregroundStyle(isOpen && p.time.minute == currentSlot ? Theme.orange : Theme.cream.opacity(0.4))
            }
            .chartXScale(domain: first...last)
            .chartYScale(domain: 0...(busy ? 2 : max(curve.map(\.value).max() ?? 1, 1)))
            .chartXAxis {
                AxisMarks(values: .stride(by: .hour, count: curve.count > 40 ? 3 : 2, calendar: Eastern.calendar)) { v in
                    AxisTick().foregroundStyle(Theme.cream.opacity(0.4))
                    AxisValueLabel {
                        if let d = v.as(Date.self) { Text(Self.hourLabel(d)).foregroundStyle(Theme.cream.opacity(0.75)) }
                    }
                }
            }
            .chartYAxis {
                if busy {
                    AxisMarks(values: [0, 1, 2]) { v in
                        AxisGridLine().foregroundStyle(Theme.cream.opacity(0.12))
                        AxisValueLabel {
                            if let i = v.as(Int.self) {
                                Text(["Not busy", "Moderate", "Busy"][min(max(i, 0), 2)])
                                    .foregroundStyle(Theme.cream.opacity(0.75))
                            }
                        }
                    }
                } else {
                    AxisMarks(position: .leading) { _ in
                        AxisGridLine().foregroundStyle(Theme.cream.opacity(0.12))
                        AxisValueLabel().foregroundStyle(Theme.cream.opacity(0.75))
                    }
                }
            }
            .frame(height: 180)
            if !busy {
                Text(spot.category == .nightlife ? "Minutes in line" : "Minutes until you have your food").font(.system(size: 11)).foregroundStyle(Theme.cream.opacity(0.6))
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.black.opacity(0.18)))
    }

    private func infoCard(hours: String?, isOpen: Bool, day: ServiceTime) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if let hours {
                Text("Hours today").font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.cardSecondary)
                Text(hours).font(.system(size: 16, weight: .semibold)).foregroundStyle(Color(hex: 0x2B2420))
            } else {
                Text("Closed today").font(.system(size: 16, weight: .semibold)).foregroundStyle(Color(hex: 0x2B2420))
            }
            Text(methodNote(day: day))
                .font(.system(size: 12.5)).foregroundStyle(Theme.cardSecondary)
                .padding(.top, 2)
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.cream))
    }

    /// "Timed by students 6 min ago".
    static func liveDetail(minutesAgo: Int) -> String {
        minutesAgo < 1 ? "Timed by students just now" : "Timed by students \(minutesAgo) min ago"
    }

    private func methodNote(day: ServiceTime) -> String {
        if spot.display == .occupancy { return "Live from Rec Sports swipe data" }
        let what = spot.category == .nightlife
            ? "Total wait: from joining the line until you're inside."
            : "Total wait: from joining the line (or ordering at the counter) until your food is in hand."
        if spot.display == .busyness { return "Estimated from typical \(Self.weekdayName(day)) traffic + student feedback" }
        return "Estimated from typical \(Self.weekdayName(day)) traffic + student feedback. \(what)"
    }

    private func quietestNext(_ engine: EstimateEngine, now: Date, reading: WaitReading,
                              day: ServiceTime, periods: [OpenPeriod]) -> String? {
        guard case .minutes(let cur) = reading,
              let best = engine.bestUpcoming(for: spot.id, at: now),
              best.time.minute > Eastern.slot(day.minute), best.value < cur,
              let closes = periods.filter({ $0.spotId == spot.id && $0.weekday == day.weekday
                                            && day.minute >= $0.opensMin && day.minute < $0.closesMin }).first?.closesMin,
              best.time.minute < closes else { return nil }
        let v = best.value == 0 ? "No line" : "~\(best.value) min"
        return "Quietest next: \(Self.timeString(best.date)) (\(v))"
    }

    // MARK: Eastern helpers

    /// The service day driving the curve: the open candidate, else today's.
    static func serviceDay(_ id: String, periods: [OpenPeriod], now: Date) -> ServiceTime {
        let c = Eastern.candidates(for: now)
        return c.first { t in
            periods.contains { $0.spotId == id && $0.weekday == t.weekday && t.minute >= $0.opensMin && t.minute < $0.closesMin }
        } ?? c[0]
    }

    static func hoursLine(_ id: String, weekday: Int, periods: [OpenPeriod]) -> String? {
        let ps = periods.filter { $0.spotId == id && $0.weekday == weekday }.sorted { $0.opensMin < $1.opensMin }
        guard !ps.isEmpty else { return nil }
        return ps.map { "\(clock($0.opensMin)) – \(clock($0.closesMin))" }.joined(separator: ", ")
    }

    static func clock(_ minutes: Int) -> String {
        let m = minutes % 1440
        let h = m / 60, mm = m % 60
        let h12 = h % 12 == 0 ? 12 : h % 12
        return String(format: "%d:%02d %@", h12, mm, h < 12 ? "AM" : "PM")
    }

    private static func formatter(_ f: String) -> DateFormatter {
        let d = DateFormatter()
        d.locale = Locale(identifier: "en_US_POSIX")
        d.timeZone = Eastern.timeZone
        d.dateFormat = f
        return d
    }
    static func timeString(_ d: Date) -> String { formatter("h:mm a").string(from: d) }
    static func hourLabel(_ d: Date) -> String { formatter("ha").string(from: d) }
    static func weekdayName(_ t: ServiceTime) -> String {
        let names = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
        return names[(t.weekday - 1) % 7]
    }
}

#if DEBUG
#Preview("Detail") {
    NavigationStack {
        SpotDetailView(spot: Snapshot.preview.spots.first { !$0.isHall && $0.display == .minutes } ?? Snapshot.preview.spots[0])
    }
    .environment(AppModel.preview)
    .preferredColorScheme(.dark)
}
#endif

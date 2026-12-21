import SwiftUI
import HokieQueueCore

/// Everything a card needs to draw itself.
struct CardInfo {
    struct Badge {
        var text: String
        var unit: String?
        var level: WaitLevel?
        var pill = false          // busyness shown as a words-only pill
        var small = false         // long text such as "No estimate yet"
        var dimmed = false        // stale reading
    }
    var name: String
    var subtitle: String?
    var badge: Badge
    var barPercent: Int?
    var isClosed: Bool
    var isHall: Bool
    /// "3 min walk" when location is known (Now tab only).
    var walk: String? = nil
    /// "Timed 6 min ago" when the wait comes from students' recent timings.
    var live: String? = nil
}

/// Short-wait green, used for the subtle "live" dot.
let liveGreen = Color(hex: 0x3F7A45)

extension CardInfo {
    static func make(_ spot: Spot, engine: EstimateEngine, now: Date) -> CardInfo {
        if spot.isHall { return hall(spot, engine: engine, now: now) }
        let d = engine.displayReading(for: spot.id, at: now)
        let r = d.reading
        let level = WaitLevel.of(r, category: spot.category)
        switch r {
        case .closed:
            return CardInfo(name: spot.name, subtitle: spot.subtitle, badge: .init(text: "Closed"),
                            barPercent: nil, isClosed: true, isHall: false)
        case .noEstimate:
            return CardInfo(name: spot.name, subtitle: spot.subtitle,
                            badge: .init(text: "No estimate yet", small: true),
                            barPercent: nil, isClosed: false, isHall: false)
        case .liveUnavailable:
            return CardInfo(name: spot.name, subtitle: "Live data unavailable", badge: .init(text: "—"),
                            barPercent: nil, isClosed: false, isHall: false)
        case .occupancy(let p, let at, let stale):
            return CardInfo(name: spot.name, subtitle: updatedText(at, now: now),
                            badge: .init(text: r.primaryText, unit: r.unitText, level: level, dimmed: stale),
                            barPercent: p, isClosed: false, isHall: false)
        case .busyness:
            return CardInfo(name: spot.name, subtitle: spot.subtitle,
                            badge: .init(text: r.primaryText, level: level, pill: true),
                            barPercent: nil, isClosed: false, isHall: false)
        case .minutes:
            var info = CardInfo(name: spot.name, subtitle: spot.subtitle,
                                badge: .init(text: r.primaryText, unit: r.unitText, level: level),
                                barPercent: nil, isClosed: false, isHall: false)
            if case .live(let ago) = d.source { info.live = liveText(minutesAgo: ago) }
            return info
        }
    }

    /// "Timed 6 min ago" / "Timed just now".
    static func liveText(minutesAgo: Int) -> String {
        minutesAgo < 1 ? "Timed just now" : "Timed \(minutesAgo) min ago"
    }

    private static func hall(_ spot: Spot, engine: EstimateEngine, now: Date) -> CardInfo {
        let s = engine.hallSummary(spot.id, at: now)
        if s.openCount == 0 {
            let open = engine.venues(of: spot.id).filter { engine.isOpen($0.id, at: now) }.count
            if open > 0 {   // venues are open but none has an estimate yet
                return CardInfo(name: spot.name, subtitle: "\(open) open · No estimates yet",
                                badge: .init(text: "No estimate yet", small: true),
                                barPercent: nil, isClosed: false, isHall: true)
            }
        }
        guard s.openCount > 0, let lo = s.minMinutes, let hi = s.maxMinutes, let best = s.shortest else {
            return CardInfo(name: spot.name, subtitle: "Closed now", badge: .init(text: "Closed"),
                            barPercent: nil, isClosed: true, isHall: true)
        }
        let r = WaitReading.minutes(lo)
        var sub = "\(s.openCount) open · "
        if s.openCount == 1 || lo == hi {
            sub += lo == 0 ? "No line" : "~\(lo) min"
        } else {
            sub += "\(lo)–\(hi) min"
        }
        if s.openCount > 1 { sub += " · \(best.name) shortest" }
        var info = CardInfo(name: spot.name, subtitle: sub,
                            badge: .init(text: r.primaryText, unit: r.unitText,
                                         level: WaitLevel.of(r, category: spot.category)),
                            barPercent: nil, isClosed: false, isHall: true)
        // The badge (shortest wait) came from students' timings.
        if case .live(let ago) = engine.displayReading(for: best.id, at: now).source { info.live = liveText(minutesAgo: ago) }
        return info
    }

    private static func updatedText(_ at: Date, now: Date) -> String {
        let mins = max(0, Int(now.timeIntervalSince(at) / 60))
        if mins < 1 { return "Updated just now" }
        if mins < 60 { return "Updated \(mins) min ago" }
        return "Updated " + RelativeDateTimeFormatter().localizedString(for: at, relativeTo: now)
    }
}

struct SpotCard: View {
    let info: CardInfo

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(info.name)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Color(hex: 0x2B2420))
                if let sub = info.subtitle {
                    Text(sub)
                        .font(.system(size: 12.5))
                        .foregroundStyle(Theme.cardSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let live = info.live {
                    LiveLabel(text: live).padding(.top, 1)
                }
                if let w = info.walk {
                    Label(w, systemImage: "figure.walk")
                        .font(.system(size: 11.5, weight: .semibold))
                        .labelStyle(WalkLabelStyle())
                        .foregroundStyle(Theme.cardSecondary)
                        .padding(.top, 1)
                }
                if let p = info.barPercent, !info.isClosed { OccupancyBar(percent: p, level: info.badge.dimmed ? nil : info.badge.level) .padding(.top, 5) }
            }
            Spacer(minLength: 8)
            WaitBadge(badge: info.badge)
            if info.isHall {
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Theme.cardSecondary.opacity(0.7))
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.cream))
        .opacity(info.isClosed ? 0.5 : 1)
        .accessibilityElement(children: .combine)
    }
}

/// Small green dot + "Timed 6 min ago": the wait comes from students' own recent timings.
struct LiveLabel: View {
    let text: String
    var size: CGFloat = 11.5

    var body: some View {
        HStack(spacing: 4) {
            Circle().fill(liveGreen).frame(width: size * 0.5, height: size * 0.5)
            Text(text).font(.system(size: size, weight: .semibold))
        }
        .foregroundStyle(liveGreen)
        .accessibilityElement(children: .combine)
    }
}

/// Tight icon + text for the walk caption.
private struct WalkLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 3) { configuration.icon.font(.system(size: 10, weight: .bold)); configuration.title }
    }
}

struct WaitBadge: View {
    let badge: CardInfo.Badge

    var body: some View {
        let c = Theme.colors(for: badge.level)
        Group {
            if badge.pill {
                Text(badge.text).font(Theme.display(14, relativeTo: .subheadline))
                    .padding(.horizontal, 12).padding(.vertical, 7)
                    .background(Capsule().fill(c.bg))
            } else if badge.small {
                Text(badge.text).font(.system(size: 12, weight: .bold))
                    .padding(.horizontal, 10).padding(.vertical, 7)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(c.bg))
            } else if badge.level == nil {
                Text(badge.text).font(.system(size: 13, weight: .bold))
                    .padding(.horizontal, 10).padding(.vertical, 7)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(c.bg))
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    Text(badge.text).font(Theme.display(21, relativeTo: .title3)).monospacedDigit()
                    if let u = badge.unit { Text(u).font(.system(size: 11, weight: .bold)).opacity(0.8) }
                }
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(c.bg))
            }
        }
        .foregroundStyle(c.fg)
        .opacity(badge.dimmed ? 0.45 : 1)
    }
}

struct OccupancyBar: View {
    let percent: Int
    let level: WaitLevel?
    var body: some View {
        let fg = Theme.colors(for: level).fg
        Capsule().fill(Color(hex: 0xEADFCF)).frame(width: 90, height: 6)
            .overlay(alignment: .leading) {
                Capsule().fill(fg.opacity(0.85)).frame(width: 90 * CGFloat(min(max(percent, 0), 100)) / 100, height: 6)
            }
    }
}

#if DEBUG
#Preview("Hall open, no estimates") {
    var snap = Snapshot.preview
    snap.estimates.removeAll { $0.spotId == "turner" || $0.spotId == "t-grill" }
    let engine = EstimateEngine(snapshot: snap)
    let hall = snap.spots.first { $0.id == "turner" }!
    return SpotCard(info: .make(hall, engine: engine, now: Snapshot.previewNow))
        .padding().background(Theme.deepMaroon)
}
#endif

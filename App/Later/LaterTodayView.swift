import SwiftUI
import HokieQueueCore

struct LaterTodayView: View {
    @Environment(AppModel.self) private var model
    @State private var selectedId: String?

    var body: some View {
        NavigationStack {
            ScreenBackground {
                ScrollView {
                    if let engine = model.engine, let snap = model.snapshot {
                        content(engine, snap)
                            .padding(.horizontal, 16).padding(.top, 8)
                    } else {
                        Text("Loading…").foregroundStyle(Theme.cream.opacity(0.8)).padding(.top, 40)
                    }
                }
                .contentMargins(.bottom, Theme.tabBarClearance, for: .scrollContent)
                #if DEBUG
                .defaultScrollAnchor(ProcessInfo.processInfo.environment["HQ_SCROLL_BOTTOM"] == "1" ? .bottom : .top)
                #endif
            }
            .navigationTitle("Later today")
        }
    }

    // MARK: Spot selection

    private func venues(_ engine: EstimateEngine, _ snap: Snapshot, _ cat: HokieQueueCore.Category) -> [(hall: Spot?, spots: [Spot])] {
        let top = snap.spots.filter { $0.active && $0.parentId == nil && $0.category == cat }
            .sorted { ($0.sortOrder, $0.id) < ($1.sortOrder, $1.id) }
        var out: [(Spot?, [Spot])] = []
        var loose: [Spot] = []
        for s in top {
            if s.isHall { out.append((s, engine.venues(of: s.id))) } else { loose.append(s) }
        }
        if !loose.isEmpty { out.insert((nil, loose), at: 0) }
        return out.filter { !$0.1.isEmpty }
    }

    private func selectable(_ engine: EstimateEngine, _ snap: Snapshot) -> [Spot] {
        [HokieQueueCore.Category.dining, .gym, .nightlife].flatMap { venues(engine, snap, $0).flatMap(\.spots) }
    }

    private func current(_ engine: EstimateEngine, _ snap: Snapshot) -> Spot? {
        let all = selectable(engine, snap)
        if let id = selectedId, let s = all.first(where: { $0.id == id }) { return s }
        #if DEBUG
        if let id = ProcessInfo.processInfo.environment["HQ_LATER_SPOT"], let s = all.first(where: { $0.id == id }) { return s }
        #endif
        if let id = model.lastViewedSpotId, let s = all.first(where: { $0.id == id }) { return s }
        let dining = all.filter { $0.category == .dining }
        return dining.first { engine.isOpen($0.id, at: model.now) } ?? dining.first ?? all.first
    }

    private func picker(_ engine: EstimateEngine, _ snap: Snapshot, selected: Spot?) -> some View {
        Menu {
            ForEach([HokieQueueCore.Category.dining, .gym, .nightlife], id: \.self) { cat in
                let groups = venues(engine, snap, cat)
                if !groups.isEmpty {
                    Section(Self.title(cat)) {
                        ForEach(groups, id: \.spots[0].id) { g in
                            if let hall = g.hall {
                                Menu(hall.name) { ForEach(g.spots) { item($0, selected: selected) } }
                            } else {
                                ForEach(g.spots) { item($0, selected: selected) }
                            }
                        }
                    }
                }
            }
        } label: {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("SPOT").font(.system(size: 11, weight: .bold)).tracking(0.8)
                        .foregroundStyle(Theme.cardSecondary)
                    Text(selected.map { name($0, snap) } ?? "Choose a spot")
                        .font(.system(size: 17, weight: .semibold)).foregroundStyle(Color(hex: 0x2B2420))
                }
                Spacer()
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Theme.orange)
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            .frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.cream))
        }
        .accessibilityLabel("Choose a spot")
    }

    private func item(_ s: Spot, selected: Spot?) -> some View {
        Button { selectedId = s.id } label: {
            if s.id == selected?.id { Label(s.name, systemImage: "checkmark") } else { Text(s.name) }
        }
    }

    private func name(_ s: Spot, _ snap: Snapshot) -> String {
        if let pid = s.parentId, let hall = snap.spots.first(where: { $0.id == pid }) { return "\(hall.name) · \(s.name)" }
        return s.name
    }

    private static func title(_ c: HokieQueueCore.Category) -> String {
        switch c { case .dining: return "Dining"; case .gym: return "Gyms"; case .nightlife: return "Nightlife" }
    }

    // MARK: Content

    private func content(_ engine: EstimateEngine, _ snap: Snapshot) -> some View {
        let spot = current(engine, snap)
        return VStack(alignment: .leading, spacing: 12) {
            picker(engine, snap, selected: spot)
            if let spot { slots(spot, engine, snap) }
        }
    }

    @ViewBuilder
    private func slots(_ spot: Spot, _ engine: EstimateEngine, _ snap: Snapshot) -> some View {
        if spot.display == .occupancy {
            note("Gyms show live numbers only. Check the Now tab.")
        } else {
            let now = model.now
            let day = SpotDetailView.serviceDay(spot.id, periods: snap.periods, now: now)
            let currentSlot = Eastern.slot(day.minute)
            let open = engine.isOpen(spot.id, at: now)
            let rows = engine.curve(for: spot.id, at: now).filter { $0.time.minute >= currentSlot }
            if rows.isEmpty {
                note("Closed for the rest of today")
            } else {
                // Lowest value among remaining rows, earliest on ties.
                let best = rows.reduce(rows[0]) { $1.value < $0.value ? $1 : $0 }
                VStack(spacing: 8) {
                    if !open {
                        Text("Opens \(SpotDetailView.timeString(rows[0].date))")
                            .font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.cream.opacity(0.85))
                            .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 2)
                    }
                    ForEach(rows, id: \.time.minute) { p in
                        row(p, spot: spot, isNow: open && p.time.minute == currentSlot, isBest: p == best)
                    }
                }
            }
        }
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.cream.opacity(0.85))
            .frame(maxWidth: .infinity, alignment: .center).padding(.top, 28)
    }

    private func row(_ p: CurvePoint, spot: Spot, isNow: Bool, isBest: Bool) -> some View {
        let reading: WaitReading = spot.display == .busyness
            ? .busyness(BusynessLevel(rawValue: min(max(p.value, 0), 2)) ?? .notBusy) : .minutes(max(p.value, 0))
        let level = WaitLevel.of(reading, category: spot.category)
        let c = Theme.colors(for: level)
        let value = spot.display == .busyness ? reading.primaryText : (p.value == 0 ? "No line" : "~\(p.value) min")
        let time = isNow ? "Now" : SpotDetailView.timeString(p.date)
        let fg = isBest ? Color.white : Color(hex: 0x2B2420)
        return HStack(spacing: 8) {
            Text(time).font(.system(size: 16, weight: .semibold)).foregroundStyle(fg)
            Text("·").foregroundStyle(isBest ? Color.white.opacity(0.8) : Theme.cardSecondary)
            Text(value).font(.system(size: 16, weight: .bold)).foregroundStyle(isBest ? Color.white : c.fg)
            Spacer(minLength: 8)
            if isBest {
                Text("Best time").font(.system(size: 12, weight: .heavy))
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(Capsule().fill(Color.white.opacity(0.25))).foregroundStyle(.white)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(isBest ? Theme.orange : Theme.cream))
        .accessibilityElement(children: .combine)
    }
}

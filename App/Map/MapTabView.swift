import SwiftUI
import MapKit
import HokieQueueCore

struct MapTabView: View {
    @Environment(AppModel.self) private var model
    @State private var selected: Spot?

    private static let campus = CLLocationCoordinate2D(latitude: 37.2284, longitude: -80.4234)
    @State private var position: MapCameraPosition = .region(MKCoordinateRegion(
        center: campus, latitudinalMeters: 1500, longitudinalMeters: 1500))

    struct Pin: Identifiable {
        let spot: Spot
        let coordinate: CLLocationCoordinate2D
        let level: WaitLevel?
        let waitText: String?
        var stale = false            // old gym reading: neutral colors, dimmed, never shown as live
        var accessibilityValue: String?
        var id: String { spot.id }
    }

    private func pins() -> [Pin] {
        guard let snap = model.snapshot, let engine = model.engine else { return [] }
        // DEBUG HQ_PREVIEW_COORDS coordinates are filled in by AppModel when the snapshot is applied.
        let spots = snap.spots.filter { $0.active && $0.parentId == nil }
        return spots.compactMap { spot in
            guard let lat = spot.latitude, let lon = spot.longitude else { return nil }
            let coord = CLLocationCoordinate2D(latitude: lat, longitude: lon)
            let reading: WaitReading
            if spot.isHall {
                // Longest open venue, worded "up to" so it doesn't contradict the Now card's shortest-venue badge.
                if let m = engine.hallSummary(spot.id, at: model.now).maxMinutes {
                    let r = WaitReading.minutes(m)
                    let text = m == 0 ? "No line" : "up to ~\(m)"
                    return Pin(spot: spot, coordinate: coord, level: WaitLevel.of(r, category: spot.category),
                               waitText: text, accessibilityValue: m == 0 ? "No line" : "up to about \(m) minutes")
                }
                reading = engine.isOpen(spot.id, at: model.now) ? .noEstimate : .closed
            } else {
                reading = engine.reading(for: spot.id, at: model.now)
            }
            if case .occupancy(let p, let at, true) = reading {
                let mins = max(0, Int(model.now.timeIntervalSince(at) / 60))
                let ago = mins < 60 ? "\(mins) min ago"
                    : RelativeDateTimeFormatter().localizedString(for: at, relativeTo: model.now)
                return Pin(spot: spot, coordinate: coord, level: nil, waitText: "~\(p)%?", stale: true,
                           accessibilityValue: "\(p) percent, updated \(ago), may be out of date")
            }
            let level = WaitLevel.of(reading, category: spot.category)
            var text: String?
            if level != nil {
                switch reading {
                case .minutes, .occupancy: text = reading.primaryText + (reading.unitText == "%" ? "%" : "")
                default: text = reading.primaryText
                }
            }
            return Pin(spot: spot, coordinate: coord, level: level, waitText: text)
        }
    }

    var body: some View {
        let pins = pins()
        let hasCoords = !pins.isEmpty
        ZStack(alignment: .top) {
            Map(position: $position) {
                // System blue dot; only with When-In-Use permission (MapKit stops it in the background).
                if model.location.systemAuthorized { UserAnnotation() }
                ForEach(pins) { pin in
                    Annotation(coordinate: pin.coordinate, anchor: .bottom) {
                        pinView(pin)
                    } label: { EmptyView() }
                    .annotationTitles(.hidden)
                }
            }
            .mapStyle(.standard(elevation: .realistic, pointsOfInterest: .excludingAll))
            .mapControlVisibility(.hidden)
            .ignoresSafeArea(edges: .top)
            // Keeps the Apple legal/attribution clear of the floating tab bar.
            .safeAreaPadding(.bottom, 4)

            if !hasCoords && model.snapshot != nil {
                Text("Locations coming soon")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.maroon)
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .background(Capsule().fill(Theme.cream))
                    .shadow(color: .black.opacity(0.25), radius: 6, y: 2)
                    .padding(.top, 60)
            }
        }
        .sheet(item: $selected) { spot in
            SpotSheet(spot: spot).environment(model)
        }
    }

    private func pinView(_ pin: Pin) -> some View {
        let c = pin.level == nil ? (fg: Theme.cardSecondary, bg: Theme.cream) : Theme.colors(for: pin.level)
        return Button {
            if !pin.spot.isHall { model.recordView(of: pin.spot) }
            selected = pin.spot
        } label: {
            VStack(spacing: 2) {
                VStack(spacing: 0) {
                    Text(pin.spot.name).font(.system(size: 11, weight: .bold)).lineLimit(1)
                    if let t = pin.waitText { Text(t).font(.system(size: 12, weight: .heavy)) }
                }
                .foregroundStyle(c.fg)
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background(RoundedRectangle(cornerRadius: 8).fill(c.bg))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(c.fg, lineWidth: 1.5))
                Image(systemName: "triangle.fill").font(.system(size: 8)).rotationEffect(.degrees(180))
                    .foregroundStyle(c.fg)
            }
            .opacity(pin.stale ? 0.6 : 1)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(pin.spot.name), \(pin.accessibilityValue ?? pin.waitText ?? "no estimate")")
    }
}

private struct SpotSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let spot: Spot
    @State private var path: [Spot] = []

    var body: some View {
        NavigationStack(path: $path) {
            root
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() } }
                }
                .navigationDestination(for: Spot.self) { venue in
                    SpotDetailView(spot: venue)
                }
        }
        .presentationDetents([.medium, .large])
        .presentationBackground(Theme.deepMaroon)
        .preferredColorScheme(.dark)
        .tint(Theme.orange)
    }

    @ViewBuilder private var root: some View {
        if spot.isHall {
            HallView(hall: spot, onSelect: { v in
                model.recordView(of: v)
                path.append(v)
            })
        } else {
            SpotDetailView(spot: spot)
        }
    }
}

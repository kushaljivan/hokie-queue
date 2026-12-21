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
        var id: String { spot.id }
    }

    private func pins() -> [Pin] {
        guard let snap = model.snapshot, let engine = model.engine else { return [] }
        var spots = snap.spots.filter { $0.active && $0.parentId == nil }
        #if DEBUG
        spots = Self.withDebugCoordinates(spots)
        #endif
        return spots.compactMap { spot in
            guard let lat = spot.latitude, let lon = spot.longitude else { return nil }
            let reading: WaitReading
            if spot.isHall {
                if let m = engine.hallSummary(spot.id, at: model.now).maxMinutes { reading = .minutes(m) }
                else { reading = engine.isOpen(spot.id, at: model.now) ? .noEstimate : .closed }
            } else {
                reading = engine.reading(for: spot.id, at: model.now)
            }
            let level = WaitLevel.of(reading, category: spot.category)
            var text: String?
            if level != nil {
                switch reading {
                case .minutes, .occupancy: text = reading.primaryText + (reading.unitText == "%" ? "%" : "")
                default: text = reading.primaryText
                }
            }
            return Pin(spot: spot, coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lon),
                       level: level, waitText: text)
        }
    }

    var body: some View {
        let pins = pins()
        let hasCoords = !pins.isEmpty
        ZStack(alignment: .top) {
            Map(position: $position) {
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
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(pin.spot.name), \(pin.waitText ?? "no estimate")")
    }

    #if DEBUG
    /// DEBUG/FAKE: HQ_PREVIEW_COORDS=1 injects approximate positions (in memory only) for the first
    /// few top-level spots that have none, so pins can be exercised before real coordinates exist.
    private static func withDebugCoordinates(_ spots: [Spot]) -> [Spot] {
        guard ProcessInfo.processInfo.environment["HQ_PREVIEW_COORDS"] == "1" else { return spots }
        let fake: [(Double, Double)] = [
            (37.2290, -80.4190), (37.2270, -80.4245), (37.2310, -80.4225), (37.2252, -80.4210),
            (37.2335, -80.4260), (37.2262, -80.4172), (37.2300, -80.4290), (37.2240, -80.4270),
        ]
        var out = spots
        for i in out.indices where i < fake.count && out[i].latitude == nil {
            out[i].latitude = fake[i].0; out[i].longitude = fake[i].1
        }
        return out
    }
    #endif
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

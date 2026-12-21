import CoreLocation
import Observation
import HokieQueueCore

/// When-In-Use location, only while the app is in the foreground. Fixes stay in memory: never saved or sent.
@MainActor @Observable
final class LocationService: NSObject, CLLocationManagerDelegate {
    /// Fixes worse than this, or older than `maxAge`, are ignored.
    nonisolated static let maxAccuracy: CLLocationDistance = 100
    nonisolated static let maxAge: TimeInterval = 2 * 60

    private(set) var authorization: CLAuthorizationStatus
    /// Latest usable fix while updating; nil when stopped.
    private(set) var location: GeoPoint?
    /// Called after each accepted fix.
    @ObservationIgnored var onUpdate: (() -> Void)?

    @ObservationIgnored private let manager = CLLocationManager()
    @ObservationIgnored private var wantsUpdates = false
    @ObservationIgnored private var updating = false
    @ObservationIgnored private let fake: GeoPoint?

    override init() {
        #if DEBUG
        // HQ_FAKE_LOCATION=lat,lon: bypass CoreLocation entirely (screenshots / checks).
        fake = ProcessInfo.processInfo.environment["HQ_FAKE_LOCATION"].flatMap { s -> GeoPoint? in
            let p = s.split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
            return p.count == 2 ? GeoPoint(latitude: p[0], longitude: p[1]) : nil
        }
        #else
        fake = nil
        #endif
        authorization = manager.authorizationStatus
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
        manager.distanceFilter = 10
    }

    /// Location can be used (system permission, or the DEBUG fake).
    var isAuthorized: Bool { fake != nil || Self.allows(authorization) }
    /// The system has granted When-In-Use (the Map's user dot needs the real permission).
    var systemAuthorized: Bool { Self.allows(authorization) }
    /// For the Now tab's prompt card / "Location is off" hint (the DEBUG fake counts as authorized).
    var status: LocationStatus {
        if fake != nil || Self.allows(authorization) { return .authorized }
        return authorization == .notDetermined ? .notDetermined : .denied
    }
    /// The system prompt has not been shown yet.
    var canAsk: Bool { fake == nil && authorization == .notDetermined }

    func requestPermission() {
        guard authorization == .notDetermined else { return }
        manager.requestWhenInUseAuthorization()
    }

    /// The scene became active.
    func start() {
        wantsUpdates = true
        if let fake { location = fake; onUpdate?(); return }
        startIfAllowed()
    }

    /// The scene went to the background.
    func stop() {
        wantsUpdates = false
        if fake == nil { halt() }
    }

    private func halt() {
        if updating { manager.stopUpdatingLocation(); updating = false }
        location = nil
    }

    private func startIfAllowed() {
        guard wantsUpdates, Self.allows(authorization), !updating else { return }
        updating = true
        manager.startUpdatingLocation()
    }

    private static func allows(_ s: CLAuthorizationStatus) -> Bool {
        s == .authorizedWhenInUse || s == .authorizedAlways
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        MainActor.assumeIsolated {
            authorization = status
            if Self.allows(status) { startIfAllowed() } else if fake == nil { halt() }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let fix = locations.last(where: {
            $0.horizontalAccuracy >= 0 && $0.horizontalAccuracy <= Self.maxAccuracy
                && -$0.timestamp.timeIntervalSinceNow <= Self.maxAge
        }) else { return }
        let point = GeoPoint(latitude: fix.coordinate.latitude, longitude: fix.coordinate.longitude)
        MainActor.assumeIsolated {
            guard updating else { return }
            location = point
            onUpdate?()
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}
}

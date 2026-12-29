import CoreLocation
import DXCore

/// Asks the phone once where it is; nil when the user refuses or the phone cannot tell
@MainActor
final class Locator: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    /// Everyone who waits for the one request that is on its way
    private var waiters: [CheckedContinuation<Coordinate?, Never>] = []

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
    }

    var refused: Bool {
        let s = manager.authorizationStatus
        return s == .denied || s == .restricted
    }

    func current() async -> Coordinate? {
        if refused { return nil }
        let status = manager.authorizationStatus
        return await withCheckedContinuation { (c: CheckedContinuation<Coordinate?, Never>) in
            waiters.append(c)
            guard waiters.count == 1 else { return }
            if status == .notDetermined {
                manager.requestWhenInUseAuthorization()
            } else {
                manager.requestLocation()
            }
        }
    }

    private func finish(_ c: Coordinate?) {
        let w = waiters
        waiters = []
        for one in w { one.resume(returning: c) }
    }

    private func authorizationChanged(_ status: CLAuthorizationStatus) {
        guard !waiters.isEmpty else { return }
        switch status {
        case .authorizedWhenInUse, .authorizedAlways:
            manager.requestLocation()
        case .denied, .restricted:
            finish(nil)
        default:
            break
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in self.authorizationChanged(status) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let last = locations.last else { return }
        let c = Coordinate(lat: last.coordinate.latitude, lon: last.coordinate.longitude)
        Task { @MainActor in self.finish(c) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in self.finish(nil) }
    }
}

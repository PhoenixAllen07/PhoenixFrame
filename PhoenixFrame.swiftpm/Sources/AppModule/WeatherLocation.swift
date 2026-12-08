import Foundation
import Combine
@preconcurrency import CoreLocation

/// Requests a single location only when weather is enabled, rather than tracking continuously.
@MainActor
final class WeatherLocation: NSObject, ObservableObject, CLLocationManagerDelegate {
    struct Coordinates: Equatable {
        let latitude: Double
        let longitude: Double
    }

    enum Result: Equatable {
        case idle
        case permission
        case locating
        case located(Coordinates)
        case blocked
        case failed
    }

    @Published private(set) var result: Result = .idle
    private let manager = CLLocationManager()
    private var active = false
    private var requesting = false

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
    }

    func begin() {
        cancel()
        active = true
        advance()
    }

    func cancel() {
        active = false
        requesting = false
        manager.stopUpdatingLocation()
        result = .idle
    }

    private func advance() {
        guard active else { return }
        switch manager.authorizationStatus {
        case .notDetermined:
            if result != .permission {
                result = .permission
                manager.requestWhenInUseAuthorization()
            }
        case .authorizedAlways, .authorizedWhenInUse:
            guard !requesting else { return }
            requesting = true
            result = .locating
            manager.requestLocation()
        case .denied, .restricted:
            active = false
            requesting = false
            manager.stopUpdatingLocation()
            result = .blocked
        @unknown default:
            active = false
            requesting = false
            result = .failed
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor [weak self] in self?.advance() }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        // Copy only scalar values across the delegate callback's isolation boundary.
        guard let last = locations.last,
              last.horizontalAccuracy >= 0,
              CLLocationCoordinate2DIsValid(last.coordinate),
              abs(last.timestamp.timeIntervalSinceNow) < 600 else {
            Task { @MainActor [weak self] in self?.finish(.failed) }
            return
        }
        // Weather does not need street-level precision. Round to roughly 1 km.
        let coordinates = Coordinates(
            latitude: (last.coordinate.latitude * 100).rounded() / 100,
            longitude: (last.coordinate.longitude * 100).rounded() / 100
        )
        Task { @MainActor [weak self] in self?.finish(.located(coordinates)) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor [weak self] in
            guard let self, self.active else { return }
            if self.manager.authorizationStatus == .denied || self.manager.authorizationStatus == .restricted {
                self.advance()
            } else {
                self.finish(.failed)
            }
        }
    }

    private func finish(_ value: Result) {
        guard active, requesting else { return }
        active = false
        requesting = false
        manager.stopUpdatingLocation()
        result = value
    }
}

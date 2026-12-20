import Foundation
import CoreLocation
import Combine

struct LocationPayload: Codable, Equatable {
    let latitude: Double
    let longitude: Double
    let horizontalAccuracy: Double
    let altitude: Double
    let timestamp: String
}

/// CoreLocation when-in-use current-location helper used by the connector
/// command dispatcher (`location.current`).
final class LocationService: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published private(set) var authorizationStatus: CLAuthorizationStatus = .notDetermined
    @Published private(set) var lastLocation: LocationPayload?
    @Published private(set) var lastError: String?

    private let manager = CLLocationManager()
    private var pendingContinuation: CheckedContinuation<LocationPayload, Error>?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
        authorizationStatus = manager.authorizationStatus
    }

    func requestCurrentLocation() async throws -> LocationPayload {
        guard CLLocationManager.locationServicesEnabled() else {
            throw NativeServiceError.unavailable("Location Services are turned off in Settings.")
        }
        let status = manager.authorizationStatus
        authorizationStatus = status
        if status == .denied || status == .restricted {
            throw NativeServiceError.permissionDenied("Location access is denied. Enable it in Settings > Quanty.")
        }

        return try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<LocationPayload, Error>) in
            if let existing = pendingContinuation {
                existing.resume(throwing: NativeServiceError.failed("A newer location request replaced this one."))
            }
            pendingContinuation = continuation
            if status == .notDetermined {
                manager.requestWhenInUseAuthorization()
            } else {
                manager.requestLocation()
            }
        }
    }

    func requestPermissionOnly() {
        if manager.authorizationStatus == .notDetermined {
            manager.requestWhenInUseAuthorization()
        }
    }

    // MARK: CLLocationManagerDelegate

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        if Thread.isMainThread {
            authorizationStatus = status
            if status == .authorizedWhenInUse || status == .authorizedAlways {
                if pendingContinuation != nil { manager.requestLocation() }
            } else if status == .denied || status == .restricted {
                let waiter = pendingContinuation
                pendingContinuation = nil
                waiter?.resume(throwing: NativeServiceError.permissionDenied("Location access was not granted."))
            }
        } else {
            DispatchQueue.main.async { [weak self] in
                self?.locationManagerDidChangeAuthorization(manager)
            }
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        let payload = LocationPayload(
            latitude: location.coordinate.latitude,
            longitude: location.coordinate.longitude,
            horizontalAccuracy: location.horizontalAccuracy,
            altitude: location.altitude,
            timestamp: ServiceDates.iso(location.timestamp)
        )
        let deliver = { [weak self] in
            guard let self else { return }
            self.lastLocation = payload
            self.lastError = nil
            let waiter = self.pendingContinuation
            self.pendingContinuation = nil
            waiter?.resume(returning: payload)
        }
        if Thread.isMainThread { deliver() } else { DispatchQueue.main.async(execute: deliver) }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        let message = error.localizedDescription
        let deliver = { [weak self] in
            guard let self else { return }
            self.lastError = message
            let waiter = self.pendingContinuation
            self.pendingContinuation = nil
            waiter?.resume(throwing: NativeServiceError.failed("Location request failed: \(message)"))
        }
        if Thread.isMainThread { deliver() } else { DispatchQueue.main.async(execute: deliver) }
    }
}

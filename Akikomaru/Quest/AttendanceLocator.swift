import CoreLocation
import Foundation

@MainActor
final class AttendanceLocator: NSObject, CLLocationManagerDelegate {
    enum Failure: Error {
        case missingUsageDescription, denied, unavailable, stale, insufficientAccuracy, outside
    }

    private var manager: CLLocationManager?
    private var requestedAt: Date?
    private var timeout: Task<Void, Never>?
    private var completion: ((Result<Void, Failure>) -> Void)?

    func check(askPermission: Bool, completion: @escaping (Result<Void, Failure>) -> Void) {
        guard manager == nil else { return }
        guard let purpose = Bundle.main.object(forInfoDictionaryKey: "NSLocationWhenInUseUsageDescription") as? String,
              !purpose.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            completion(.failure(.missingUsageDescription))
            return
        }
        let manager = CLLocationManager()
        if manager.authorizationStatus == .notDetermined && !askPermission { return }
        self.manager = manager
        self.completion = completion
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.delegate = self
        if manager.authorizationStatus == .notDetermined {
            manager.requestWhenInUseAuthorization()
        } else {
            authorizationChanged(manager)
        }
    }

    var isChecking: Bool { manager != nil }

    func cancel() {
        timeout?.cancel()
        timeout = nil
        manager?.delegate = nil
        manager?.stopUpdatingLocation()
        manager = nil
        requestedAt = nil
        completion = nil
    }

    private func finish(_ result: Result<Void, Failure>) {
        let completion = completion
        cancel()
        completion?(result)
    }

    private func authorizationChanged(_ manager: CLLocationManager) {
        guard manager === self.manager else { return }
        switch manager.authorizationStatus {
        case .notDetermined: break
        case .authorizedAlways, .authorizedWhenInUse:
            guard timeout == nil else { return }
            timeout = Task { [weak self] in
                do {
                    try await Task.sleep(nanoseconds: UInt64(Rules.Attendance.locationTimeout * 1_000_000_000))
                    guard !Task.isCancelled else { return }
                    self?.finish(.failure(.unavailable))
                } catch { return }
            }
            requestedAt = Date()
            manager.requestLocation()
        case .denied, .restricted: finish(.failure(.denied))
        @unknown default: finish(.failure(.unavailable))
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        DispatchQueue.main.async { [weak self] in self?.authorizationChanged(manager) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        DispatchQueue.main.async { [weak self] in
            guard let self, manager === self.manager, let requestedAt = self.requestedAt else { return }
            let now = Date()
            let newestFirst = locations.sorted { $0.timestamp > $1.timestamp }
            guard let location = newestFirst.first(where: {
                Attendance.isFresh(locationTime: $0.timestamp, requestedAt: requestedAt, now: now)
            }) else {
                self.finish(.failure(.stale))
                return
            }
            let campus = CLLocation(latitude: Rules.Attendance.latitude, longitude: Rules.Attendance.longitude)
            switch Attendance.locationStatus(distance: location.distance(from: campus),
                                             horizontalAccuracy: location.horizontalAccuracy) {
            case .inside: self.finish(.success(()))
            case .insufficientAccuracy: self.finish(.failure(.insufficientAccuracy))
            case .outside: self.finish(.failure(.outside))
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        let denied = (error as? CLError)?.code == .denied
        DispatchQueue.main.async { [weak self] in
            guard let self, manager === self.manager else { return }
            self.finish(.failure(denied ? .denied : .unavailable))
        }
    }
}

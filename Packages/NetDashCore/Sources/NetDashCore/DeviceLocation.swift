import CoreLocation
import Foundation

public struct Place: Codable, Sendable, Equatable {
    /// "lat,lon" rounded to about a kilometre, which is all the weather needs.
    public var coords: String
    public var name: String
}

/// One location fix for the weather. Works in the app and, when iOS allows it, in the widget.
@MainActor
public final class DeviceLocation: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var waiting: CheckedContinuation<CLLocation?, Never>?

    private override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
    }

    private var authorized: Bool {
        #if os(iOS)
        let s = manager.authorizationStatus
        return s == .authorizedWhenInUse || s == .authorizedAlways
        #else
        return false
        #endif
    }

    /// nil when permission is missing or no fix arrives; callers keep the last saved place.
    public static func current(last: Place?) async -> Place? {
        let provider = DeviceLocation()
        guard provider.authorized, let location = await provider.fix() else { return nil }
        let c = location.coordinate
        let coords = String(format: "%.2f,%.2f", locale: Locale(identifier: "en_US_POSIX"), c.latitude, c.longitude)
        if let last, last.coords == coords, !last.name.isEmpty { return last }
        let mark = try? await CLGeocoder().reverseGeocodeLocation(location).first
        return Place(coords: coords, name: mark?.locality ?? mark?.administrativeArea ?? "")
    }

    private func fix() async -> CLLocation? {
        if let recent = manager.location, -recent.timestamp.timeIntervalSinceNow < 15 * 60 { return recent }
        return await withCheckedContinuation { continuation in
            waiting = continuation
            manager.requestLocation()
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(3))
                self?.finish(self?.manager.location)
            }
        }
    }

    private func finish(_ location: CLLocation?) {
        waiting?.resume(returning: location)
        waiting = nil
    }

    nonisolated public func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let last = locations.last
        Task { @MainActor in finish(last) }
    }

    nonisolated public func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in finish(nil) }
    }
}

import CoreLocation

/// Asks for location once; iOS shows the prompt and the user decides.
@MainActor
final class LocationPermission {
    static let shared = LocationPermission()
    private let manager = CLLocationManager()
    var status: CLAuthorizationStatus { manager.authorizationStatus }
    func request() { if status == .notDetermined { manager.requestWhenInUseAuthorization() } }
}

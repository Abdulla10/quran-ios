import CoreLocation
import Foundation

/// الموقع والبوصلة على الجهاز فقط، دون إرسال أي بيانات
@MainActor
final class LocationService: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published private(set) var location: CLLocation?
    @Published private(set) var heading: CLHeading?
    @Published private(set) var status: CLAuthorizationStatus
    @Published private(set) var placeName: String?
    /// المنطقة الزمنية للموقع نفسه (لا منطقة الجهاز) حتى تكون المواقيت صحيحة في أي مكان
    @Published private(set) var timeZone: TimeZone = .current
    @Published private(set) var errorMessage: String?
    private let manager = CLLocationManager()

    override init() {
        status = .notDetermined
        super.init()
        status = manager.authorizationStatus
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
        manager.headingFilter = 1
    }

    func request() {
        switch manager.authorizationStatus {
        case .notDetermined: manager.requestWhenInUseAuthorization()
        case .authorizedAlways, .authorizedWhenInUse: manager.requestLocation()
        default: errorMessage = "إذن الموقع مرفوض. يمكنك تفعيله من الإعدادات > الخصوصية > خدمات الموقع."
        }
    }

    func startHeading() {
        guard CLLocationManager.headingAvailable() else {
            errorMessage = "هذا الجهاز لا يحتوي على بوصلة."
            return
        }
        manager.startUpdatingHeading()
    }

    func stopHeading() { manager.stopUpdatingHeading() }

    nonisolated func locationManagerDidChangeAuthorization(_ m: CLLocationManager) {
        let s = m.authorizationStatus
        Task { @MainActor in
            self.status = s
            if s == .authorizedWhenInUse || s == .authorizedAlways { self.manager.requestLocation() }
        }
    }

    nonisolated func locationManager(_ m: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let loc = locations.last else { return }
        Task { @MainActor in
            self.location = loc
            self.errorMessage = nil
            if let p = try? await CLGeocoder().reverseGeocodeLocation(loc, preferredLocale: Locale(identifier: "ar")).first {
                self.placeName = [p.locality, p.country].compactMap { $0 }.joined(separator: "، ")
                if let tz = p.timeZone { self.timeZone = tz }
            }
        }
    }

    nonisolated func locationManager(_ m: CLLocationManager, didUpdateHeading newHeading: CLHeading) {
        Task { @MainActor in self.heading = newHeading }
    }

    nonisolated func locationManager(_ m: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in self.errorMessage = "تعذر تحديد الموقع: \(error.localizedDescription)" }
    }

    nonisolated func locationManagerShouldDisplayHeadingCalibration(_ m: CLLocationManager) -> Bool { true }
}

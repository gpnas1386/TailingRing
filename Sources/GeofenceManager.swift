import Foundation
import CoreLocation

/// 地理围栏：到达常停车位置自动触发响铃（后台 location 模式）
final class GeofenceManager: NSObject, ObservableObject, CLLocationManagerDelegate {
    static let shared = GeofenceManager()
    static let regionID = "tailing-park-spot"

    var locationManager = CLLocationManager()
    @Published var lastLocation: CLLocation?
    private let regionRadius: CLLocationDistance = 80   // 米
    private var monitoringStarted = false

    override init() {
        super.init()
        locationManager.delegate = self
        locationManager.allowsBackgroundLocationUpdates = true
        locationManager.pausesLocationUpdatesAutomatically = false
    }

    func requestAlways() {
        locationManager.requestAlwaysAuthorization()
        if monitoringStarted { return }
        let center = UserDefaultsPersistent.geofenceCenter
        if center.latitude == 0 && center.longitude == 0 { return }  // 未设置围栏
        locationManager.startMonitoring(for: region())
        monitoringStarted = true
    }

    private func region() -> CLCircularRegion {
        let c = UserDefaultsPersistent.geofenceCenter
        let r = CLCircularRegion(center: c, radius: regionRadius,
                                 identifier: Self.regionID)
        r.notifyOnEntry = true
        r.notifyOnExit = false
        return r
    }

    /// 设置围栏中心（当前位置）
    func setGeofenceToCurrent(_ c: CLLocationCoordinate2D) {
        UserDefaultsPersistent.geofenceCenter = c
        if monitoringStarted {
            locationManager.stopMonitoring(for: region())
        }
        locationManager.startMonitoring(for: region())
        monitoringStarted = true
    }

    // MARK: CLLocationManagerDelegate
    func locationManager(_ m: CLLocationManager, didUpdateLocations locs: [CLLocation]) {
        if let l = locs.last { lastLocation = l }
    }

    func locationManager(_ m: CLLocationManager, didEnterRegion r: CLRegion) {
        RingEngine.shared.geofenceArrived(region: r)
    }

    func locationManager(_ m: CLLocationManager, didDetermineState state: CLRegionState,
                         for r: CLRegion) {
        if state == .inside {
            RingEngine.shared.geofenceArrived(region: r)
        }
    }
}

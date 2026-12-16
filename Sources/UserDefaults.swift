import Foundation
import CryptoKit
import CoreLocation

enum UserDefaultsPersistent {
    static var autoRingEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: "autoRingEnabled") }
        set { UserDefaults.standard.set(newValue, forKey: "autoRingEnabled") }
    }
    static var nameFilter: String {
        get { UserDefaults.standard.string(forKey: "nameFilter") ?? "TAILG,TL,台铃,QBIKE,Hi-TAILING,Q_BASH" }
        set { UserDefaults.standard.set(newValue, forKey: "nameFilter") }
    }
    static var rssiThreshold: Int {
        get { UserDefaults.standard.integer(forKey: "rssiThreshold") }
        set { UserDefaults.standard.set(newValue, forKey: "rssiThreshold") }
    }
    static var aesKey: String {
        get { UserDefaults.standard.string(forKey: "aesKey") ?? "1AF78CD35BE92F4CA06DB89EC2D7EF01" }
        set { UserDefaults.standard.set(newValue, forKey: "aesKey") }
    }
    static var geofenceEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: "geofenceEnabled") }
        set { UserDefaults.standard.set(newValue, forKey: "geofenceEnabled") }
    }
    static var geofenceCenter: CLLocationCoordinate2D {
        get {
            let d = UserDefaults.standard.dictionary(forKey: "geofenceCenter") ?? ["lat": 0.0, "lon": 0.0]
            return CLLocationCoordinate2D(latitude: d["lat"] as? Double ?? 0,
                                         longitude: d["lon"] as? Double ?? 0)
        }
        set {
            UserDefaults.standard.set(["lat": newValue.latitude, "lon": newValue.longitude],
                                      forKey: "geofenceCenter")
        }
    }
}

extension Array where Element == UInt8 {
    func toHexString() -> String {
        map { String(format: "%02X", $0) }.joined()
    }
}

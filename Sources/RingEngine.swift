import Foundation
import CoreLocation

/// 响铃触发引擎：接近检测 → 85协议 BLE 直连响车
/// 链路：BLE RSSI 接近 / 地理围栏 → BLEManager.sendFindCar()（85协议握手+AES+寻车帧）
final class RingEngine: ObservableObject {
    static let shared = RingEngine()

    @Published var lastEvent: String = ""
    @Published var autoTriggered = false

    /// BLE 接近触发（RSSI 越近数值越大）
    func proximityDetected(name: String, rssi: Int) {
        guard UserDefaultsPersistent.autoRingEnabled else { return }
        autoTriggered = true
        lastEvent = "接近 \(name) RSSI=\(rssi)dBm → 寻车"
        triggerRing()
    }

    /// 地理围栏到达触发
    func geofenceArrived(region: CLRegion) {
        guard UserDefaultsPersistent.geofenceEnabled else { return }
        autoTriggered = true
        lastEvent = "到达围栏 \(region.identifier) → 寻车"
        triggerRing()
    }

    /// 统一触发：85协议 BLE 直连
    func triggerRing() {
        if BLEManager.shared.sendFindCar() {
            lastEvent = "85协议寻车帧已发送 🔔"
        } else {
            lastEvent = "BLE未就绪（需先连接车机完成握手）"
        }
    }

    /// 手动响铃
    func manualRing() {
        triggerRing()
    }
}

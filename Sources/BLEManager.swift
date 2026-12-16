import Foundation
import CoreBluetooth
import Combine
import CoreLocation

/// 台铃车机 BLE 扫描 + 85协议连接 + 响铃
final class BLEManager: NSObject, ObservableObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    static let shared = BLEManager()

    @Published var discovered: [DiscoveredDevice] = []
    @Published var connectedName: String?
    @Published var lastRSSI: Int?
    @Published var handshakeDone = false
    @Published var status = "未连接"

    var central: CBCentralManager!
    private var target: CBPeripheral?
    private var writeChar: CBCharacteristic?
    private var notifyChar: CBCharacteristic?
    private var pendingWrite: (([UInt8]) -> Void)?

    var nameFilter = UserDefaultsPersistent.nameFilter
    var rssiThreshold = UserDefaultsPersistent.rssiThreshold

    struct DiscoveredDevice: Identifiable {
        let id = UUID()
        let name: String
        let rssi: Int
        let uuid: String
    }

    override init() {
        super.init()
        central = CBCentralManager(delegate: self, queue: nil)
    }

    // MARK: 扫描

    func startScan() {
        guard central.state == .poweredOn else { return }
        discovered.removeAll()
        central.scanForPeripherals(withServices: nil,
                                   options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
    }

    func stopScan() { central.stopScan() }

    func centralManagerDidUpdateState(_ c: CBCentralManager) {
        if c.state == .poweredOn { startScan() }
    }

    func centralManager(_ c: CBCentralManager,
                        didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any],
                        rssi RSSI: NSNumber) {
        let name = peripheral.name ?? advertisementData[CBAdvertisementDataLocalNameKey] as? String ?? ""
        let hit = nameFilter.split(separator: ",").contains { name.lowercased().contains($0.lowercased()) }
        guard hit, abs(RSSI.intValue) < 100 else { return }

        if let i = discovered.firstIndex(where: { $0.name == name }) {
            discovered[i].rssi = RSSI.intValue
        } else {
            discovered.append(DiscoveredDevice(name: name, rssi: RSSI.intValue,
                                                uuid: peripheral.identifier.uuidString))
        }
        lastRSSI = RSSI.intValue
        status = "发现 \(name) (\(RSSI.intValue)dBm)"

        // 接近自动触发
        if UserDefaultsPersistent.autoRingEnabled, RSSI.intValue > rssiThreshold {
            RingEngine.shared.proximityDetected(name: name, rssi: RSSI.intValue)
        }
    }

    // MARK: 连接

    func connect(_ device: DiscoveredDevice) {
        stopScan()
        status = "连接中 \(device.name)…"
        central.scanForPeripherals(withServices: nil,
                                   options: [CBCentralManagerScanOptionAllowDuplicatesKey: true]) { [weak self] c, peripheral, advertisement, error in
            guard let self = self else { return }
            _ = advertisement
            _ = error
            if peripheral.name == device.name {
                c.stopScan()
                self.target = peripheral
                peripheral.delegate = self
                c.connect(peripheral)
            }
        }
    }

    func centralManager(_ c: CBCentralManager, didConnect peripheral: CBPeripheral) {
        connectedName = peripheral.name
        status = "已连接，发现服务…"
        peripheral.discoverServices([Tailg85Protocol.writeUUID])
    }

    func centralManager(_ c: CBCentralManager,
                        didDisconnectPeripheral p: CBPeripheral, error: Error?) {
        connectedName = nil
        writeChar = nil
        notifyChar = nil
        handshakeDone = false
        sessionToken = []
        status = "已断开"
    }

    // MARK: 服务发现（85协议：FFE1 写 / FFE0 notify）

    func peripheral(_ p: CBPeripheral, didDiscoverServices error: Error?) {
        guard let services = p.services else { return }
        for s in services {
            p.discoverCharacteristics([Tailg85Protocol.writeUUID, Tailg85Protocol.notifyUUID], for: s)
        }
    }

    func peripheral(_ p: CBPeripheral,
                    didDiscoverCharacteristicsFor s: CBService, error: Error?) {
        for ch in s.characteristics ?? [] {
            if ch.uuid == Tailg85Protocol.writeUUID && ch.properties.contains(.write) {
                writeChar = ch
            }
            if ch.uuid == Tailg85Protocol.notifyUUID {
                notifyChar = ch
                p.setNotifyValue(true, for: ch)
            }
        }
        if writeChar != nil {
            // 服务就绪 → 自动握手取 Token
            performHandshake()
        }
    }

    func peripheral(_ p: CBPeripheral, didUpdateValueFor ch: CBCharacteristic, error: Error?) {
        guard let data = ch.value, ch.uuid == Tailg85Protocol.notifyUUID else { return }
        let bytes = [UInt8](data)
        // 设备应答：85000000 开头 → 提取 Token
        if bytes.count >= 4 && bytes[0] == 0x85 && bytes[1] == 0x00 {
            let token = Tailg85Protocol.extractToken(from: bytes)
            sessionToken = token
            handshakeDone = !token.isEmpty
            status = "握手完成，Token=\(token.toHexString)"
        }
    }

    // MARK: 85协议握手 + 寻车

    var sessionToken: [UInt8] = []

    func performHandshake() {
        guard writeChar != nil else { return }
        Tailg85Protocol.shared.sendHandshake { [weak self] bytes in
            self?.write(bytes)
        }
    }

    func write(_ bytes: [UInt8]) {
        guard let target, let writeChar else { return }
        let data = Data(bytes)
        let type: CBCharacteristicWriteType =
            writeChar.properties.contains(.write) ? .withResponse : .withoutResponse
        target.writeValue(data, for: writeChar, type: type)
    }

    /// 发送寻车（响铃）帧：握手 → 拼帧 → AES-ECB → 写 FFE1
    func sendFindCar() -> Bool {
        guard handshakeDone, sessionToken.count == 4 else {
            // 没握手先握手
            if writeChar != nil {
                performHandshake()
                status = "正在握手，请稍候重试"
            }
            return false
        }
        guard let packet = Tailg85Protocol.buildFindCarPacket(token: sessionToken) else { return false }
        write(packet)
        status = "已发送寻车帧 🔔"
        return true
    }
}

extension Array where Element == UInt8 {
    var toHexString: String {
        map { String(format: "%02X", $0) }.joined()
    }
}

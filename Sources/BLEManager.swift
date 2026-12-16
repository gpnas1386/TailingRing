import Foundation
import CoreBluetooth
import Combine
import CoreLocation

/// 台铃 BLE 管理器（85协议）
/// 链路：扫描(广播名过滤) → 连接 → 发现FFE1写特征 → 握手取Token → AES加密帧写入
final class BLEManager: NSObject, ObservableObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    static let shared = BLEManager()

    let serviceUUID = CBUUID(string: "0000FFF0-0000-1000-8000-00805F9B34FB")
    let writeUUID   = CBUUID(string: "FFE1")
    let notifyUUID  = CBUUID(string: "FFE0")

    @Published var peripherals: [CBPeripheral] = []
    @Published var lastRSSI: Int?
    @Published var connectedName: String?
    @Published var handshakeDone = false
    @Published var status = "未启动"

    private var central: CBCentralManager!
    private var targetPeripheral: CBPeripheral?
    private var targetName: String?
    private var writeChar: CBCharacteristic?
    private var didHandshake = false
    private var token: [UInt8] = []

    override init() {
        super.init()
        central = CBCentralManager(delegate: self, queue: nil)
    }

    // MARK: - 扫描（delegate 发现模式）
    func startScan() {
        guard central.state == .poweredOn else {
            status = "蓝牙未开启"; return
        }
        peripherals.removeAll()
        central.scanForPeripherals(withServices: nil,
                                   options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
        status = "扫描中…"
    }

    /// 按名称精确扫描
    func scanFor(_ name: String) {
        targetName = name
        startScan()
    }

    func stopScan() {
        central.stopScan()
        status = "已停止扫描"
    }

    // MARK: CBCentralManagerDelegate
    func centralManagerDidUpdateState(_ m: CBCentralManager) {
        if m.state == .poweredOn { status = "蓝牙就绪" }
        else { status = "蓝牙状态: \(m.state.rawValue)" }
    }

    func centralManager(_ m: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi: NSNumber) {
        let name = peripheral.name ?? "未知设备"
        if name.contains("TAILG") || name.contains("TL_") || name.contains("台铃") || name.contains("QBIKE") {
            if !peripherals.contains(where: { $0.identifier == peripheral.identifier }) {
                peripherals.append(peripheral)
            }
        }
        // 目标设备发现即连接
        if let target = targetName, name == target, targetPeripheral == nil {
            targetPeripheral = peripheral
            peripheral.delegate = self
            m.connect(peripheral, options: nil)
            status = "发现 \(name)，连接中…"
        }
    }

    func centralManager(_ m: CBCentralManager, didConnect peripheral: CBPeripheral) {
        connectedName = peripheral.name ?? "设备"
        status = "已连接 \(connectedName!)，发现服务…"
        peripheral.discoverServices([serviceUUID])
    }

    func centralManager(_ m: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        status = "连接失败: \(error?.localizedDescription ?? "未知")"
        targetPeripheral = nil
    }

    // MARK: CBPeripheralDelegate
    func peripheral(_ p: CBPeripheral, didDiscoverServices error: Error?) {
        guard let services = p.services else { return }
        for s in services {
            p.discoverCharacteristics([writeUUID, notifyUUID], for: s)
        }
    }

    func peripheral(_ p: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard let chars = service.characteristics else { return }
        for c in chars {
            if c.properties.contains(.write) || c.properties.contains(.writeWithoutResponse) {
                writeChar = c
            }
            if c.properties.contains(.notify) {
                p.setNotifyValue(true, for: c)
            }
        }
        // 发现写特征即握手
        if writeChar != nil { handshake() }
    }

    func peripheral(_ p: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic,
                    error: Error?) {
        guard let bytes = characteristic.value, !bytes.isEmpty else { return }
        // 握手应答 → 提取Token
        if !didHandshake, bytes.count >= 8,
           bytes[0] == 0x85, bytes[1] == 0x00, bytes[2] == 0x00 {
            let tok = Tailg85Protocol.extractToken(from: bytes)
            if !tok.isEmpty {
                token = tok
                didHandshake = true
                handshakeDone = true
                status = "握手完成，Token=\(tok.toHexString)"
                RingEngine.shared.lastEvent = "握手完成，等待触发"
            }
        }
    }

    // MARK: - 85协议操作
    /// 握手：取会话Token（应答由 peripheral didUpdateValueFor 提取）
    private func handshake() {
        let frame = Tailg85Protocol.hexToBytes(Tailg85Protocol.tokenRequestHex)
        status = "握手请求已发送…"
        if !send(frame) {
            status = "写特征失败"
        }
    }

    /// 寻车响铃（85协议）
    @discardableResult
    func sendFindCar() -> Bool {
        guard didHandshake else {
            status = "未完成握手，先连接车机"; return false
        }
        let frame = Tailg85Protocol.buildFindCarPacket(token: token) ?? []
        status = "寻车帧已发送 🔔"
        return send(frame)
    }

    /// 通用写帧
    private func send(_ data: [UInt8]) -> Bool {
        guard let p = targetPeripheral, let c = writeChar else { return false }
        let d = Data(data)
        p.writeValue(d, for: c, type: .withoutResponse)
        return true
    }

    func peripheral(_ p: CBPeripheral, didWriteFor characteristic: CBCharacteristic, error: Error?) {
        if let e = error { status = "写入失败: \(e.localizedDescription)" }
    }

    func disconnect() {
        if let p = targetPeripheral {
            central.cancelPeripheralConnection(p)
        }
        didHandshake = false
        token = []
        writeChar = nil
        targetPeripheral = nil
        connectedName = nil
        status = "已断开"
    }
}

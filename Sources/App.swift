// TailingRing - 台铃响铃助手
// 功能：靠近车辆自动触发响铃找车
// 触发链路：地理围栏/BLE接近检测 → shortcuts://runShortcut → 台铃智能「鸣笛寻车」Intent
// 协议直连模式：BLE直连 + 响铃帧模板（可在设置页配置帧字节）
//
// 构建：Mac 上 Xcode 打开本目录，Signing & Capabilities 选自己的 Team，iOS 16+ 部署目标
// Info.plist 需要的权限已在 TailingRing-Info.plist 预置

import SwiftUI

@main
struct TailingRingApp: App {
    @StateObject private var ble = BLEManager.shared
    @StateObject private var geo = GeofenceManager.shared
    @StateObject private var engine = RingEngine.shared

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(ble)
                .environmentObject(geo)
                .environmentObject(engine)
                .onAppear {
                    ble.startScan()
                    geo.requestAlways()
                }
        }
    }
}

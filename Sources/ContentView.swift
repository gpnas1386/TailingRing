import SwiftUI
import CoreLocation
import Combine

struct ContentView: View {
    @EnvironmentObject var ble: BLEManager
    @EnvironmentObject var geo: GeofenceManager
    @EnvironmentObject var engine: RingEngine
    @State private var showingSettings = false

    var body: some View {
        NavigationView {
            VStack(spacing: 16) {
                // 状态区
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("台铃响铃助手").font(.headline)
                        Spacer()
                        Text(engine.autoTriggered ? "自动" : "手动").font(.caption).foregroundColor(.gray)
                    }
                    Text(ble.status).font(.caption).foregroundColor(.secondary)
                    if ble.handshakeDone {
                        Label("85协议握手完成，可直连响铃", systemImage: "checkmark.circle.fill")
                            .font(.caption2).foregroundColor(.green)
                    }
                    Text(engine.lastEvent.isEmpty ? "等待接近车辆…" : engine.lastEvent)
                        .font(.caption).foregroundColor(.secondary)
                }
                .padding()
                .background(Color(UIColor.secondarySystemBackground))
                .cornerRadius(12)

                // 手动响铃
                Button(action: { engine.manualRing() }) {
                    Text("🔔 寻车响铃")
                        .font(.title2.bold())
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                }
                .buttonStyle(.borderedProminent)

                // RSSI
                if let rssi = ble.lastRSSI {
                    VStack(alignment: .leading) {
                        Text("BLE RSSI: \(rssi) dBm").font(.caption)
                        ProgressView(value: Double(rssi + 100) / 100.0).padding(.horizontal)
                    }
                }

                // 设备列表
                if !ble.discovered.isEmpty {
                    DisclosureGroup("发现 \(ble.discovered.count) 台设备") {
                        ForEach(ble.discovered.prefix(6)) { d in
                            HStack {
                                Text(d.name).font(.caption)
                                Spacer()
                                Text("\(d.rssi)dBm").font(.caption2).foregroundColor(.gray)
                                Button("连接") { ble.connect(d) }.buttonStyle(.borderless)
                            }
                        }
                    }
                }

                Spacer()
            }
            .padding()
            .navigationTitle("台铃响铃")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("⚙️") { showingSettings = true }
                }
            }
            .sheet(isPresented: $showingSettings) { SettingsView(loc: geo.lastLocation) }
        }
    }
}

struct SettingsView: View {
    @State var nameFilter = UserDefaultsPersistent.nameFilter
    @State var rssiThreshold = UserDefaultsPersistent.rssiThreshold
    @State var autoRing = UserDefaultsPersistent.autoRingEnabled
    @State var geofence = UserDefaultsPersistent.geofenceEnabled
    @State var aesKey = UserDefaultsPersistent.aesKey
    @Environment(\.dismiss) var dismiss

    let loc: CLLocation?

    var body: some View {
        Form {
            Section("自动触发") {
                Toggle("BLE 接近自动响铃", isOn: $autoRing)
                Stepper("RSSI 阈值: \(rssiThreshold) dBm，高于即触发",
                        value: $rssiThreshold, in: -90 ... -30)
                Toggle("地理围栏自动响铃", isOn: $geofence)
                if geofence {
                    Button("围栏中心设为当前位置") {
                        if let c = loc?.coordinate {
                            UserDefaultsPersistent.geofenceCenter = c
                            GeofenceManager.shared.setGeofenceToCurrent(c)
                        }
                    }
                }
            }
            Section("85协议 AES 密钥（按车型）") {
                TextField("32位hex", text: $aesKey)
                Text("保镖BB: 1AF7…EF01(默认) 安显AX: …7C4B1E6A ALT: …F4A63BC8 C39: …6F8B39A5")
                    .font(.caption2).foregroundColor(.gray)
            }
            Section("设备名过滤") {
                TextField("逗号分隔: TAILG,TL,台铃", text: $nameFilter)
            }
        }
        .navigationTitle("设置")
        .onChange(of: nameFilter) { UserDefaultsPersistent.nameFilter = $0 }
        .onChange(of: rssiThreshold) { UserDefaultsPersistent.rssiThreshold = $0 }
        .onChange(of: autoRing) { UserDefaultsPersistent.autoRingEnabled = $0 }
        .onChange(of: geofence) { UserDefaultsPersistent.geofenceEnabled = $0 }
        .onChange(of: aesKey) { UserDefaultsPersistent.aesKey = $0 }
    }
}

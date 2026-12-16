# 台铃响铃助手 TailingRing

**靠近车辆自动触发响铃找车**——台铃电动车 BLE 85协议直连实现。

## 原理（逆向自台铃控车协议）

```
BLE 扫描（广播名 TAILG_/TL_/台铃）
  ↓ RSSI 接近 或 地理围栏到达
连接车机 → 发现 FFE1(写) / FFE0(notify)
  ↓
握手：发 AES-ECB(850000002EC97FA3518DBFE04A6F5B12) → 设备应答 85000000… → 取字节4~8 = 会话Token
  ↓
寻车帧：85034A2500123456789ABCDE + Token(4B) = 16B → AES-128-ECB 加密 → 写 FFE1
  ↓
车辆响铃 🔔
```

协议来源：`crossgg/tailing_unlockspeed` 控车APP逆向文档（台铃85协议，AES-128-ECB，Token会话机制）。

## 配置（2步）

1. 设置页确认 AES 密钥（按车型，默认保镖BB）
2. 打开「BLE接近自动响铃」或「地理围栏自动响铃」；围栏模式走到停车位置→「围栏中心设为当前位置」
3. 权限：蓝牙 + 定位"始终"

## 触发方式

| 方式 | 条件 | 后台 |
|---|---|---|
| BLE 接近 | RSSI > 阈值（默认-60dBm可调） | ✅ bluetooth-central |
| 地理围栏 | 进入常停位置 80m | ✅ location |
| 手动按钮 | — | — |

## 构建（Mac + Xcode）

1. 新建 iOS App（SwiftUI，iOS 16+），把 `Sources/` 5 个 .swift 拖入
2. 用 `TailingRing-Info.plist` 替换默认 Info.plist（关键：UIBackgroundModes）
3. Signing 选自己的 Team → Run

## AES 密钥表（按车型）

| 车型 | modelType | Key (hex) |
|---|---|---|
| 保镖BB | 3（默认） | `1AF78CD35BE92F4CA06DB89EC2D7EF01` |
| 安显AX | 3(1601) | `1AF78CD35BE92F4CA06DB89E7C4B1E6A` |
| ALT | 7 | `1AF78CD35BE92F4CA06DB89EF4A63BC8` |
| C39 | 10 | `1AF78CD35BE92F4CA06DB89E6F8B39A5` |

## 注意

- 台铃智能iOS APP走的是 ThinkerRide SDK 定制UUID（00001C00-D102-…），本APP走85协议 FFE1 透传——同一车机两套服务并存，85协议为报警器层面通用协议；若你的车机固件只认 ThinkerRide 服务，把 `Tailg85Protocol.writeUUID` 换成 `00001C01-D102-11E1-9B23-000EFB0000B2` 试
- 85协议握手帧与寻车帧的尾部占位字节（…3456789ABCDE）按文档字面量发送，实际被 Token 拼接+加密覆盖
- 若响铃无响应：抓台铃智能 App 的 FFE1 写流量比对帧（nRF Connect 抓包），确认密钥/帧差异
- 广播名实测样例 `B_BCA5A`（非TAILG前缀）——设置页过滤器可手动加你的车机广播名
- 协议来源交叉验证：`crossgg/tailing_unlockspeed`（控车APK逆向）+ `100pangci/TL-key`（Kotlin实现）两源一致

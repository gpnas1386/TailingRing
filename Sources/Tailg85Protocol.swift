import Foundation
import CoreBluetooth
import CommonCrypto

/// 台铃 85 协议（逆向自 crossgg/tailing_unlockspeed 控车APP文档）
/// 帧结构：12字节指令帧 + 4字节会话Token → AES-128-ECB(NoPadding) → 写 FFE1
/// 寻车帧：85034A2500123456789ABCDE
final class Tailg85Protocol {
    static let shared = Tailg85Protocol()

    static let writeUUID = CBUUID(string: "FFE1")
    static let notifyUUID = CBUUID(string: "FFE0")

    /// Token 握手帧（12字节，不拼Token直接加密发送）
    static let tokenFrame: [UInt8] = hexToBytes("850000002EC97FA3518DBFE04A6F5B12")

    /// 寻车（响铃）指令帧（12字节）
    static let findCarFrame: [UInt8] = hexToBytes("85034A2500123456789ABCDE")

    var sessionToken: [UInt8] = []
    var onNotify: (([UInt8]) -> Void)?

    // MARK: - AES-128-ECB

    static func aesECBEncrypt(data: [UInt8], keyHex: String) -> [UInt8]? {
        guard data.count % 16 == 0, data.count > 0 else { return nil }
        let key = hexToBytes(keyHex)
        guard key.count == 16 else { return nil }
        var out = [UInt8](repeating: 0, count: data.count)
        let status = data.withUnsafeBufferPointer { src in
            out.withUnsafeMutableBufferPointer { dst in
                key.withUnsafeBufferPointer { k in
                    guard let kp = k.baseAddress, let sp = src.baseAddress, let dp = dst.baseAddress else {
                        return CCCryptorStatus(kCCSuccess)
                    }
                    var moved: size_t = 0
                    return CCCrypt(CCOperation(kCCEncrypt),
                                CCAlgorithm(kCCAlgorithmAES),
                                CCOptions(kCCOptionECBMode),
                                kp, k.count,
                                nil,
                                sp, src.count,
                                dp, dst.count,
                                &moved)
                }
            }
        }
        return status == kCCSuccess ? out : nil
    }

    // MARK: - 握手

    /// 发送握手帧（加密后的 token 请求）
    func sendHandshake(write: @escaping ([UInt8]) -> Void) {
        guard let enc = Tailg85Protocol.aesECBEncrypt(data: Tailg85Protocol.tokenFrame,
                                                       keyHex: UserDefaultsPersistent.aesKey) else { return }
        sessionToken = []
        write(enc)
    }

    /// 从设备应答提取会话 Token（应答 hex 第8~16位 → 字节4~8）
    static func extractToken(from notify: [UInt8]) -> [UInt8] {
        guard notify.count >= 8 else { return [] }
        return Array(notify[4..<8])
    }

    // MARK: - 寻车

    /// 构造并加密寻车帧：12字节指令帧 + 4字节Token = 16字节
    static func buildFindCarPacket(token: [UInt8]) -> [UInt8]? {
        var frame = findCarFrame
        frame.append(contentsOf: token)
        guard frame.count == 16 else { return nil }
        return aesECBEncrypt(data: frame, keyHex: UserDefaultsPersistent.aesKey)
    }

    // MARK: - 工具

    static func hexToBytes(_ hex: String) -> [UInt8] {
        var cleaned = hex.components(separatedBy: CharacterSet(charactersIn: " ,:")).joined()
        var bytes = [UInt8]()
        var idx = cleaned.startIndex
        while idx < cleaned.endIndex {
            let next = cleaned.index(idx, offsetBy: 2, limitedBy: cleaned.endIndex) ?? cleaned.endIndex
            if next > cleaned.endIndex { break }
            let s = String(cleaned[idx..<next])
            bytes.append(UInt8(s, radix: 16) ?? 0)
            idx = next
        }
        return bytes
    }
}

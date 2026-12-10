import Foundation
import CBridge

/// SMC 键的原始值（类型 + 字节）
struct SMCValue: Equatable {
    let type: String     // 如 "ui8 "、"ui16"、"flt "、"fpe2"
    let bytes: [UInt8]

    /// 按类型统一换算成 Double；不支持的类型返回 nil
    var number: Double? {
        switch type {
        case "ui8 ", "flag":
            return bytes.first.map { Double($0) }
        case "si8 ":
            return bytes.first.map { Double(Int8(bitPattern: $0)) }
        case "ui16", "ui32":
            return unsignedBE(bytes.count).map { Double($0) }
        case "si16", "si32":
            return signedBE(bytes.count)
        case "flt ":
            return floatLE(at: 0)
        case "fp64", "fpd_":
            return doubleLE(at: 0)
        case "fpe2":
            return unsignedBE(2).map { Double($0) / 4 }
        default:
            // 旧式变长浮点（首字节为数据长度，如 fp1f / fp4c / sp78）：长度 4 表示后面是 float32
            if (type.hasPrefix("fp") || type.hasPrefix("sp")), bytes.first == 4 {
                return floatLE(at: 1)
            }
            return nil
        }
    }

    private func unsignedBE(_ count: Int) -> UInt64? {
        guard bytes.count >= count, count > 0 else { return nil }
        var value: UInt64 = 0
        for byte in bytes.prefix(count) {
            value = value << 8 | UInt64(byte)
        }
        return value
    }

    private func signedBE(_ count: Int) -> Double? {
        guard let raw = unsignedBE(count), count <= 4 else { return nil }
        let shift = 64 - count * 8
        return Double(Int64(bitPattern: raw << shift) >> shift)
    }

    private func floatLE(at offset: Int) -> Double? {
        guard bytes.count >= offset + 4 else { return nil }
        let bitPattern = UInt32(bytes[offset]) | UInt32(bytes[offset + 1]) << 8
            | UInt32(bytes[offset + 2]) << 16 | UInt32(bytes[offset + 3]) << 24
        return Double(Float(bitPattern: bitPattern))
    }

    private func doubleLE(at offset: Int) -> Double? {
        guard bytes.count >= offset + 8 else { return nil }
        var bitPattern: UInt64 = 0
        for i in 0..<8 {
            bitPattern |= UInt64(bytes[offset + i]) << (8 * UInt64(i))
        }
        return Double(bitPattern: bitPattern)
    }
}

/// AppleSMC 只读客户端：进程内复用单例连接，按键缓存键信息，只使用只读子命令。
/// 结构体布局与「输入输出必须分离缓冲」等约束见 CBridge。
final class AppleSMCClient {
    static let shared = AppleSMCClient()

    private var conn: UnsafeMutableRawPointer?
    private var keyInfoCache: [UInt32: bd_smc_key_info_t] = [:]
    private var missingLogged: Set<String> = []
    private let lock = NSLock()

    private init() {}

    /// 打开连接（幂等）；连接保持到进程退出，不要每秒开关服务
    @discardableResult
    func open() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if conn != nil { return true }
        var handle: UnsafeMutableRawPointer?
        let rc = bd_smc_open(&handle)
        if rc == 0, let handle {
            conn = handle
            Log.info("smc client opened")
            return true
        }
        Log.warn(String(format: "smc client open failed rc=0x%x", rc))
        return false
    }

    func close() {
        lock.lock()
        defer { lock.unlock() }
        if let conn {
            bd_smc_close(conn)
            self.conn = nil
        }
        keyInfoCache.removeAll()
    }

    /// 读取一个键；键不存在或不可读时返回 nil（每个键只记录一次告警，避免刷屏）
    func read(_ key: String) -> SMCValue? {
        lock.lock()
        defer { lock.unlock() }
        guard let conn, let code = Self.fourCC(key) else { return nil }

        let info: bd_smc_key_info_t
        if let cached = keyInfoCache[code] {
            info = cached
        } else {
            var fresh = bd_smc_key_info_t()
            let rc = bd_smc_key_info(conn, code, &fresh)
            if rc != 0 {
                warnOnce("smc key info failed key=\(key) rc=\(rc)")
                return nil
            }
            keyInfoCache[code] = fresh
            info = fresh
        }
        guard info.dataSize > 0 else {
            warnOnce("smc key not available: \(key)")
            return nil
        }

        var infoIn = info
        var buffer = [UInt8](repeating: 0, count: 32)
        var status: UInt8 = 0
        let rc = bd_smc_read_bytes(conn, code, &infoIn, &buffer, 32, &status)
        if rc != 0 {
            warnOnce("smc read failed key=\(key) rc=\(rc)")
            return nil
        }
        guard status == 0 else {
            warnOnce(String(format: "smc read rejected key=%@ status=0x%02x", key, status))
            return nil
        }
        let count = Int(min(info.dataSize, 32))
        return SMCValue(type: Self.typeText(info.typeCode), bytes: Array(buffer.prefix(count)))
    }

    /// 读取数值型键
    func readNumber(_ key: String) -> Double? {
        read(key)?.number
    }

    /// 键表里的键数（`#KEY`，SMC 的整数是大端）；读不到或明显不合理时为 nil
    func keyCount() -> Int? {
        guard let count = readNumber("#KEY"), count > 0, count <= 8_192 else { return nil }
        return Int(count)
    }

    /// 按序号取键名（只读子命令 READ_INDEX）；这个序号没有键时为 nil
    func keyName(at index: Int) -> String? {
        lock.lock()
        defer { lock.unlock() }
        guard let conn, index >= 0 else { return nil }
        var code: UInt32 = 0
        let rc = bd_smc_key_at_index(conn, UInt32(index), &code)
        guard rc == 0, code != 0 else { return nil }
        var buffer = [CChar](repeating: 0, count: 5)
        bd_smc_type_text(code, &buffer)
        let name = String(cString: buffer)
        // 只接受可打印的 ASCII；读出来是乱码的序号当作没有键
        return name.utf8.allSatisfy { (0x20...0x7E).contains($0) } ? name : nil
    }

    private func warnOnce(_ message: String) {
        guard !missingLogged.contains(message) else { return }
        missingLogged.insert(message)
        Log.warn(message)
    }

    /// "FNum" → 'F'<<24 | 'n'<<16 | 'u'<<8 | 'm'（按小端写入内存后与内核期望的字节序一致）
    static func fourCC(_ key: String) -> UInt32? {
        let ascii = Array(key.utf8)
        guard ascii.count == 4 else { return nil }
        var code: UInt32 = 0
        for byte in ascii {
            code = code << 8 | UInt32(byte)
        }
        return code
    }

    private static func typeText(_ code: UInt32) -> String {
        var buffer = [CChar](repeating: 0, count: 5)
        bd_smc_type_text(code, &buffer)
        return String(cString: buffer)
    }
}

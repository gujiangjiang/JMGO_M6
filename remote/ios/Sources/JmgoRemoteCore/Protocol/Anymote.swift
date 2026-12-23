import Foundation

/// Anymote 协议编解码（手工实现，无 protobuf 依赖）。
/// 对应 Android 端 `remote/protocol/Anymote.kt`，逻辑逐一移植。
/// 帧格式：varint 长度前缀 + RemoteMessage。
/// 字段号来源见仓库 docs/remote-control.md。
public enum Anymote {
    public static let mouseButton = 272

    public static func mouseMessage(dx: Int32, dy: Int32) -> [UInt8] {
        func delta(_ value: Int32) -> [UInt8] {
            var n = UInt64(bitPattern: Int64(value))
            var bytes = [UInt8]()
            while n >= 128 {
                bytes.append(UInt8(n & 127) | 128)
                n >>= 7
            }
            return bytes + [UInt8(n)]
        }
        let message: [UInt8] = [8] + delta(dx) + [16] + delta(dy)
        return frame(ld(2, ld(2, message)))
    }

    // MARK: - 编码

    /// 变长整数编码（最多 5 字节）。
    public static func varint(_ n: Int) -> [UInt8] {
        var v = n
        var out: [UInt8] = []
        while true {
            let b = v & 0x7f
            v = v >> 7
            if v != 0 {
                out.append(UInt8(b | 0x80))
            } else {
                out.append(UInt8(b))
                break
            }
        }
        return out
    }

    /// varint 字段：tag = (field << 3) | wireType(0)
    private static func vi(_ field: Int, _ value: Int) -> [UInt8] {
        varint((field << 3) | 0) + varint(value)
    }

    /// length-delimited 字段：tag = (field << 3) | wireType(2)
    private static func ld(_ field: Int, _ bytes: [UInt8]) -> [UInt8] {
        varint((field << 3) | 2) + varint(bytes.count) + bytes
    }

    private static func ld(_ field: Int, _ s: String) -> [UInt8] {
        ld(field, Array(s.utf8))
    }

    /// 整帧：长度前缀 + payload
    private static func frame(_ payload: [UInt8]) -> [UInt8] {
        varint(payload.count) + payload
    }

    /// 设备端 Key.Code 枚举中本 App 会用到的有效值。
    /// 发送枚举里不存在的 keycode（如 Android 的 164/176/224/226/227/235/238）会被服务端忽略，
    /// 实测还会导致该连接的服务端读取线程异常终止（之后心跳 Fling 收不到 FlingResult，表现为假连接）。
    public static let supportedKeycodes: Set<Int> = [
        3, 4,                          // HOME, BACK
        19, 20, 21, 22, 23,            // DPAD_UP/DOWN/LEFT/RIGHT/CENTER
        24, 25, 26,                    // VOLUME_UP, VOLUME_DOWN, POWER
        82, 91, 145,                   // MENU, MUTE, SETTINGS(Anymote 枚举值)
        601, 602, 605, 606, 2008, 2009 // FOCUS_LEFT/RIGHT, JIANGUO, ONEKEY3D, EARLY_POWER, VOLUME_MUTE
    ]

    public static func isSupportedKeycode(_ keycode: Int) -> Bool {
        keycode == mouseButton || supportedKeycodes.contains(keycode)
    }

    /// KeyEvent：字段 1 = keycode（Key.Code 枚举值），字段 2 = action（0=UP / 1=DOWN）。
    /// 注意不要写反：字段号是设备端 Messages$KeyEvent 的 wire 定义，写反会被设备端丢弃或断链。
    public static func keyMessage(keycode: Int, down: Bool) -> [UInt8] {
        let keyEvent = vi(1, keycode) + vi(2, down ? 1 : 0)
        let request = ld(1, keyEvent)              // RequestMessage.key_event_message
        return frame(ld(2, request))               // RemoteMessage.request_message
    }

    /// Data 消息：文本输入 type="input_method"（服务端直接 commitText）。
    public static func dataMessage(type: String, data: String) -> [UInt8] {
        let d = ld(1, type) + ld(2, data)
        let request = ld(4, d)                     // RequestMessage.data_message
        return frame(ld(2, request))
    }

    /// 空 Fling：官方 App 用作心跳。
    public static func pingMessage() -> [UInt8] {
        let fling = ld(1, "")
        let request = ld(6, fling)                 // RequestMessage.fling_message
        return frame(ld(2, request))
    }

    // MARK: - 解码

    /// TCP 回调可能包含半帧或多帧。每条连接独立保留尚未收齐的长度和内容。
    struct FrameDecoder {
        private var length = 0
        private var shift = 0
        private var payload: [UInt8] = []

        mutating func append(_ data: Data) -> [[UInt8]]? {
            var frames: [[UInt8]] = []
            for byte in data {
                if shift >= 0 {
                    length |= Int(byte & 0x7f) << shift
                    guard length <= 4 * 1024 * 1024 else { return nil }
                    if byte & 0x80 != 0 {
                        shift += 7
                        guard shift <= 28 else { return nil }
                    } else {
                        guard length > 0 else { return nil }
                        shift = -1
                    }
                } else {
                    payload.append(byte)
                    if payload.count == length {
                        frames.append(payload)
                        payload = []
                        length = 0
                        shift = 0
                    }
                }
            }
            return frames
        }
    }

    /// 从流中读取一帧（varint 长度前缀 + payload）。
    /// 返回 nil 表示连接关闭或帧非法。
    public static func readFrame(from input: InputStream) -> [UInt8]? {
        guard let len = readVarint(from: input), len > 0, len <= 4 * 1024 * 1024 else {
            return nil
        }
        var buf = [UInt8](repeating: 0, count: len)
        var off = 0
        while off < len {
            let read = buf.withUnsafeMutableBytes { ptr -> Int in
                guard let base = ptr.baseAddress else { return 0 }
                return input.read(base.advanced(by: off), maxLength: len - off)
            }
            if read <= 0 { return nil }
            off += read
        }
        return buf
    }

    /// 读一个 varint 长度前缀；流结束返回 nil。
    private static func readVarint(from input: InputStream) -> Int? {
        var value = 0
        var shift = 0
        while true {
            var byte: UInt8 = 0
            let n = withUnsafeMutableBytes(of: &byte) { input.read($0.baseAddress!, maxLength: 1) }
            if n < 0 { return nil }
            if n == 0 { return shift == 0 ? nil : value }
            value |= Int(byte & 0x7f) << shift
            if byte & 0x80 == 0 { break }
            shift += 7
            if shift > 28 { return nil }
        }
        return value
    }

    /// 只解析顶层 varint / length-delimited 字段。key → 值（UInt64 或 [UInt8]）。
    public static func fields(_ buf: [UInt8]) -> [Int: Any] {
        var out: [Int: Any] = [:]
        var i = 0
        while i < buf.count {
            var key = 0
            var shift = 0
            while true {
                if i >= buf.count { return out }
                let b = Int(buf[i]) & 0xff
                i += 1
                key |= (b & 0x7f) << shift
                if b & 0x80 == 0 { break }
                shift += 7
                if shift > 28 { return out }
            }
            let num = key >> 3
            switch key & 7 {
            case 0:
                var v: UInt64 = 0
                var s = 0
                while true {
                    if i >= buf.count { return out }
                    let b = Int(buf[i]) & 0xff
                    i += 1
                    v |= UInt64(b & 0x7f) << s
                    if b & 0x80 == 0 { break }
                    s += 7
                    if s > 63 { return out }
                }
                out[num] = v
            case 2:
                var ln = 0
                var s = 0
                while true {
                    if i >= buf.count { return out }
                    let b = Int(buf[i]) & 0xff
                    i += 1
                    ln |= (b & 0x7f) << s
                    if b & 0x80 == 0 { break }
                    s += 7
                    if s > 28 { return out }
                }
                if i + ln > buf.count { return out }
                out[num] = Array(buf[i..<(i + ln)])
                i += ln
            case 5:
                if i + 4 > buf.count { return out }
                i += 4
            case 1:
                if i + 8 > buf.count { return out }
                i += 8
            default:
                return out
            }
        }
        return out
    }

    public static func bytesField(_ m: [Int: Any], _ f: Int) -> [UInt8]? {
        m[f] as? [UInt8]
    }

    public static func stringField(_ m: [Int: Any], _ f: Int) -> String? {
        guard let b = m[f] as? [UInt8] else { return nil }
        return String(bytes: b, encoding: .utf8)
    }

    /// 解析设备推送：RemoteMessage.response_message.data_message{type,data}。
    /// 返回 (type, data) 或 nil。
    public static func parseDataPush(_ frame: [UInt8]) -> (String, String)? {
        let rm = fields(frame)
        guard let resp = bytesField(rm, 3).map(fields),
              let data = bytesField(resp, 1).map(fields),
              let type = stringField(data, 1) else {
            return nil
        }
        let value = stringField(data, 2) ?? ""
        return (type, value)
    }
}

import XCTest
@testable import JmgoRemoteCore

final class JmgoRemoteCoreTests: XCTestCase {
    func testStatusRefresh() {
        var stats = ADBStats()
        let info = "M6\n7\n1\nSN\n"
        let first = stats.sample(info + "cpu 10 0 0 90 0")
        XCTAssertEqual(first["cpuState"] as? String, "sampling")
        XCTAssertTrue(stats.sample("", preserving: first).isEmpty)
        let next = stats.sample(info + "cpu 27 0 0 173 0", preserving: first)
        XCTAssertEqual(next["cpuPercent"] as? Int, 17)
        XCTAssertNil(next["cpuState"])
        let reset = stats.sample(info + "cpu 1 0 0 2 0", preserving: next)
        XCTAssertNil(reset["cpuPercent"])
        let memory = stats.sample(info + "MemTotal: 20 kB\nMemAvailable: 10 kB", preserving: next)
        XCTAssertEqual(memory["cpuState"] as? String, "unavailable")
        XCTAssertNil(memory["cpuPercent"])
    }

    func testSavedProjectors() throws {
        var saved = [RemoteSession]()
        func connect(_ host: Int, _ sn: String) {
            saved.remember(RemoteSession(ip: "10.0.0.\(host)", name: "JmGO_M6", sn: sn))
        }
        connect(132, "SN1")
        connect(134, "SN2")
        connect(133, " sn1 ")
        connect(133, "")
        XCTAssertEqual(saved.map(\.sn), ["SN1", "SN2"])
        XCTAssertEqual(saved[0].label, "10.0.0.133（JmGO_M6）")
        connect(135, "unknown")
        connect(136, "000000")
        XCTAssertEqual(saved.count, 4)
        XCTAssertEqual(try JSONDecoder().decode([RemoteSession].self, from: JSONEncoder().encode(saved)), saved)
    }

    // MARK: Anymote 编解码

    func testMouseVectors() throws {
        struct Vector: Decodable { let dx, dy: Int32; let hex: String }
        struct Spec: Decodable { let button: Int; let vectors: [Vector] }
        let url = URL(fileURLWithPath: #file).deletingLastPathComponent()
            .appendingPathComponent("../../../shared/spec/mouse.json").standardizedFileURL
        let spec = try JSONDecoder().decode(Spec.self, from: Data(contentsOf: url))
        XCTAssertEqual(Anymote.mouseButton, spec.button)
        for vector in spec.vectors {
            let frame = Anymote.mouseMessage(dx: vector.dx, dy: vector.dy)
            XCTAssertEqual(frame.map { String(format: "%02x", $0) }.joined(), vector.hex)
        }
    }

    func testStreamFrames() {
        var decoder = Anymote.FrameDecoder()
        let payload = [UInt8](repeating: 7, count: 128)
        XCTAssertEqual(decoder.append(Data([0x80])), [])
        XCTAssertEqual(decoder.append(Data([1, 7])), [])
        XCTAssertEqual(decoder.append(Data(payload.dropFirst() + [1, 9])), [payload, [9]])
        XCTAssertNil(decoder.append(Data([0])))
    }

    func testVarint() {
        XCTAssertEqual(Anymote.varint(0), [0])
        XCTAssertEqual(Anymote.varint(1), [1])
        XCTAssertEqual(Anymote.varint(127), [0x7f])
        XCTAssertEqual(Anymote.varint(128), [0x80, 0x01])
        XCTAssertEqual(Anymote.varint(300), [0xac, 0x02])
    }

    func testKeyMessageRoundTrip() {
        // HOME=3, down
        let msg = Anymote.keyMessage(keycode: 3, down: true)
        // 反推字段：payload 应含 key=3(0x08 varint) + action=1
        let fields = Anymote.fields(Array(msg.dropFirst())) // 去掉长度前缀
        // fields[2] 是 request_message -> key_event_message -> 再展开
        guard let req = Anymote.bytesField(fields, 2),
              let kev = Anymote.bytesField(Anymote.fields(req), 1) else {
            XCTFail("无法解析 key message")
            return
        }
        let kf = Anymote.fields(kev)
        XCTAssertNil(Anymote.stringField(kf, 1)) // 字段 1 是数值 keycode，不能按字符串读取
        XCTAssertEqual(kf[1] as? UInt64, 3)   // keycode=3
        XCTAssertEqual(kf[2] as? UInt64, 1)   // action=DOWN=1
    }

    func testIsSupportedKeycode() {
        XCTAssertTrue(Anymote.isSupportedKeycode(3))   // HOME
        XCTAssertTrue(Anymote.isSupportedKeycode(145)) // SETTINGS
        XCTAssertFalse(Anymote.isSupportedKeycode(164)) // Android VOLUME_MUTE，Anymote 不支持
    }

    // MARK: CommandCodes（共享 JSON 规格）

    func testCommandCodesLoadFromSharedSpec() throws {
        // 读取仓库根 shared/spec/commands.json（从 #file 上溯到仓库根）
        let specURL = URL(fileURLWithPath: #file)
            .deletingLastPathComponent() // JmgoRemoteCoreTests/
            .deletingLastPathComponent() // Tests/
            .deletingLastPathComponent() // ios/
            .deletingLastPathComponent() // JMGO_M6/
            .appendingPathComponent("shared/spec/commands.json")

        let data = try Data(contentsOf: specURL)
        let codes = CommandCodes()
        try codes.load(jsonData: data)

        // 校验关键命令码与 Android 常量一致
        XCTAssertEqual(codes.commands["LUMINANCE"]?.service, 0)
        XCTAssertEqual(codes.commands["LUMINANCE"]?.code, 100)
        XCTAssertEqual(codes.commands["BATTERY"]?.code, 116)
        XCTAssertEqual(codes.commands["AC_DC_STATE"]?.code, 115)
        XCTAssertEqual(codes.commands["SN"]?.code, 147)
        XCTAssertEqual(codes.serviceID(named: "SVC_DLP"), 0)
        XCTAssertEqual(codes.serviceID(named: "SVC_TV"), 1)
    }

    // MARK: RemoteCapabilities

    func testFocusSupportM6() {
        XCTAssertFalse(RemoteCapabilities.isFocusSupported(model: "JmGO_M6", device: nil))
        XCTAssertFalse(RemoteCapabilities.isFocusSupported(model: nil, device: "JmGO_mt5863_64_n"))
        XCTAssertTrue(RemoteCapabilities.isFocusSupported(model: "OtherModel", device: nil))
    }
}

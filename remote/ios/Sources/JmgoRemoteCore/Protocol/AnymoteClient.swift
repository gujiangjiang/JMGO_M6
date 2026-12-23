import Foundation
import Network

/// Anymote TCP 客户端（端口 9005，无 TLS、无鉴权、无握手）。
/// 对应 Android 端 `remote/protocol/AnymoteClient.kt`。
/// 连接后设备会主动推 volume / sysconfig 两条 Data，收到 sysconfig 视为就绪。
/// 发送走串行队列 + 后台写线程（iOS 上使用 NWConnection，避免主线程阻塞）。
public final class AnymoteClient {
    private let message: (String) -> String
    public init(message: @escaping (String) -> String = { $0 }) { self.message = message }

    public static let defaultPort: UInt16 = 9005

    // MARK: 回调
    public var onReady: (() -> Void)?
    public var onData: ((_ type: String, _ data: String) -> Void)?
    public var onClosed: ((_ reason: String) -> Void)?

    public private(set) var connected = false

    private var connection: NWConnection?
    private let sendQueue = DispatchQueue(label: "jmgo.anymote.send")
    private let queue = DispatchQueue(label: "jmgo.anymote")
    private var readyNotified = false
    private var running = false

    // 心跳/超时
    private var lastActivity = Date()
    private var pingAt: Date?
    private var lastPingAt = Date()

    /// 连接指定 IP/端口。
    public func connect(ip: String, port: UInt16 = AnymoteClient.defaultPort) {
        disconnect()
        running = true
        readyNotified = false
        lastActivity = Date()

        let conn = NWConnection(
            host: NWEndpoint.Host(ip),
            port: NWEndpoint.Port(rawValue: port)!,
            using: .tcp
        )
        connection = conn

        conn.stateUpdateHandler = { [weak self] state in
            guard let self = self else { return }
            switch state {
            case .ready:
                self.connected = true
                self.sendQueue.async { self.startHeartbeat() }
                self.receiveLoop(conn)
            case .failed(let err):
                self.closed(self.message("unreachable") + ": " + err.localizedDescription)
            case .cancelled:
                self.closed(self.message("closed"))
            default:
                break
            }
        }
        conn.start(queue: queue)
    }

    private func receiveLoop(_ conn: NWConnection, decoder: Anymote.FrameDecoder = .init()) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 4 * 1024 * 1024) { [weak self] data, _, _, error in
            guard let self = self else { return }
            guard let data = data, !data.isEmpty else {
                // error 或对端关闭
                if let error = error {
                    self.closed(self.message("closed") + ": " + error.localizedDescription)
                } else {
                    self.closed(self.message("closed"))
                }
                return
            }
            self.lastActivity = Date()
            var stream = decoder
            guard let frames = stream.append(data) else { self.closed(self.message("invalid_frame")); return }
            self.sendQueue.async { self.pingAt = nil }
            for frame in frames {
                guard let push = Anymote.parseDataPush(frame) else { continue }
                if push.0 == "sysconfig" && !self.readyNotified {
                    self.readyNotified = true
                    self.onReady?()
                }
                self.onData?(push.0, push.1)
            }
            self.receiveLoop(conn, decoder: stream)
        }
    }

    private func startHeartbeat() {
        var loopAlive = true
        func tick() {
            guard loopAlive else { return }
            guard self.running, self.connected else { loopAlive = false; return }
            let now = Date()
            // 上一轮心跳发出后长时间没有任何回包：读取线程可能已异常退出
            if let pingAt = self.pingAt, now.timeIntervalSince(pingAt) > pongTimeout {
                self.closed(self.message("timeout"))
                loopAlive = false
                return
            }
            if now.timeIntervalSince(self.lastPingAt) >= heartbeatInterval {
                self.lastPingAt = now
                self.pingAt = now
                self.send(Anymote.pingMessage())
            }
            self.sendQueue.asyncAfter(deadline: .now() + heartbeatTick) { tick() }
        }
        tick()
    }

    /// 入队发送；未连接返回 false。
    @discardableResult
    public func send(_ frame: [UInt8]) -> Bool {
        guard connected, let conn = connection else { return false }
        sendQueue.async {
            conn.send(content: Data(frame), completion: .contentProcessed { _ in
                // 忽略单帧发送错误；断连由 receive 状态处理
            })
            Thread.sleep(forTimeInterval: AnymoteClient.frameGap)
        }
        return true
    }

    /// 单击：DOWN + UP（按 frameGap 间隔发出）。
    public func sendKey(_ keycode: Int) {
        guard Anymote.isSupportedKeycode(keycode) else { return }
        send(Anymote.keyMessage(keycode: keycode, down: true))
        send(Anymote.keyMessage(keycode: keycode, down: false))
    }

    public func sendKeyDown(_ keycode: Int) {
        guard Anymote.isSupportedKeycode(keycode) else { return }
        send(Anymote.keyMessage(keycode: keycode, down: true))
    }

    public func sendKeyUp(_ keycode: Int) {
        guard Anymote.isSupportedKeycode(keycode) else { return }
        send(Anymote.keyMessage(keycode: keycode, down: false))
    }

    /// 文本输入（commitText）。空文本会令服务端 onData 抛异常并终止连接读取线程。
    @discardableResult
    public func sendText(_ text: String) -> Bool {
        guard !text.isEmpty else { return false }
        return send(Anymote.dataMessage(type: "input_method", data: text))
    }

    public func disconnect() {
        running = false
        connected = false
        connection?.cancel()
        connection = nil
    }

    private func closed(_ reason: String) {
        if !running && !connected { return }
        running = false
        connected = false
        connection?.cancel()
        connection = nil
        onClosed?(reason)
    }

    // 时间常量（与 Android 端一致）
    private let heartbeatTick: TimeInterval = 5.0
    private let heartbeatInterval: TimeInterval = 30.0
    private let pongTimeout: TimeInterval = 12.0
    private static let frameGap: TimeInterval = 0.022

    /// 快速连通性测试：能否连上并在超时内收到 sysconfig 推送。
    public static func test(ip: String, port: UInt16 = defaultPort, timeout: TimeInterval = 2.5,
                            completion: @escaping (Bool) -> Void) {
        probe(ip: ip, port: port, timeout: timeout) { completion($0 != nil) }
    }

    public static func probe(ip: String, port: UInt16 = defaultPort, timeout: TimeInterval = 2.5,
                             completion: @escaping (String?) -> Void) {
        let conn = NWConnection(
            host: NWEndpoint.Host(ip),
            port: NWEndpoint.Port(rawValue: port)!,
            using: .tcp
        )
        let q = DispatchQueue(label: "jmgo.anymote.test")
        var finished = false
        var decoder = Anymote.FrameDecoder()

        // 状态、读取和超时均在 q 上串行执行，确保只回调一次。
        func finish(_ ok: String?) {
            guard !finished else { return }
            finished = true
            conn.cancel()
            completion(ok)
        }

        conn.stateUpdateHandler = { state in
            switch state {
            case .ready:
                receive()
            case .failed, .cancelled:
                finish(nil)
            default:
                break
            }
        }

        func receive() {
            guard !finished else { return }
            conn.receive(minimumIncompleteLength: 1, maximumLength: 4096) { data, _, _, _ in
                guard let data, !data.isEmpty, let frames = decoder.append(data) else {
                    finish(nil)
                    return
                }
                for frame in frames {
                    guard let (type, json) = Anymote.parseDataPush(frame), type == "sysconfig" else { continue }
                    let info = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any]
                    finish(info?["product_model"] as? String ?? "")
                    return
                }
                receive()
            }
        }

        conn.start(queue: q)
        q.asyncAfter(deadline: .now() + timeout) { finish(nil) }
    }
}

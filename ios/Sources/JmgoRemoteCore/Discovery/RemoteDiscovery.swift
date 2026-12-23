import Foundation
import Darwin

/// UDP 9101 发现：广播 "discover _anymote._tcp 9101\n"，
/// 设备应答 "_anymote._tcp <model> <port> <mac> <sn>\n"（单播回请求源 IP）。
/// 对应 Android 端 `remote/connect/RemoteDiscovery.kt`（DatagramSocket.receive 取源地址）。
/// 使用 Darwin BSD socket 以获取每个应答包的源 IP。
public final class RemoteDiscovery {
    public init() {}

    public struct RemoteDevice: Equatable {
        public let ip: String
        public let model: String
        public let mac: String
        public let sn: String
        public let port: UInt16

        public init(ip: String, model: String, mac: String, sn: String,
                    port: UInt16 = AnymoteClient.defaultPort) {
            self.ip = ip
            self.model = model
            self.mac = mac
            self.sn = sn
            self.port = port
        }
    }

    public static let discoveryPort: UInt16 = 9101

    public var onDevice: ((RemoteDevice) -> Void)?
    /// 后台线程回调；授权后重试成功时清除之前的发送错误。
    public var onBroadcastError: ((Int32?) -> Void)?

    private var thread: Thread?

    /// 开启发现（先 stop 再重建）。onDevice 在后台线程回调，需自行切回主线程。
    public func start() {
        stop()
        thread = Thread { [weak self] in self?.loop() }
        thread?.name = "jmgo.discovery"
        thread?.start()
    }

    private func loop() {
        let fd = socket(AF_INET, SOCK_DGRAM, 0)
        guard fd >= 0 else { onBroadcastError?(errno); return }
        defer { close(fd) }
        var seen = Set<String>()
        var timeout = timeval(tv_sec: 0, tv_usec: 500_000)
        guard setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size)) == 0 else {
            onBroadcastError?(errno); return
        }

        var on: Int32 = 1
        guard setsockopt(fd, SOL_SOCKET, SO_BROADCAST, &on, socklen_t(MemoryLayout<Int32>.size)) == 0 else {
            onBroadcastError?(errno); return
        }
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &on, socklen_t(MemoryLayout<Int32>.size))

        let payload = "discover _anymote._tcp 9101\n"
        var lastSend = Date.distantPast
        var buf = [UInt8](repeating: 0, count: 2048)

        while !Thread.current.isCancelled {
            if Date().timeIntervalSince(lastSend) > 3.0 {
                lastSend = Date()
                let error = sendQuery(fd, payload, to: "255.255.255.255")
                onBroadcastError?(error)
            }
            if let (ip, text) = receive(fd, &buf) {
                if let device = parseAnswer(text, from: ip), seen.insert(ip).inserted {
                    onDevice?(device)
                }
            }
        }
    }

    /// 手动连接只向指定地址查询 SN，不启动局域网扫描。
    public static func identify(ip: String) async -> RemoteDevice? {
        await Task.detached { () -> RemoteDevice? in
            let fd = socket(AF_INET, SOCK_DGRAM, 0)
            guard fd >= 0 else { return nil }
            defer { close(fd) }
            let query = RemoteDiscovery()
            var timeout = timeval(tv_sec: 0, tv_usec: 600_000)
            guard setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size)) == 0,
                  query.sendQuery(fd, "discover _anymote._tcp 9101\n", to: ip) == nil else { return nil }
            var buffer = [UInt8](repeating: 0, count: 2048)
            guard let (source, text) = query.receive(fd, &buffer), source == ip else { return nil }
            return query.parseAnswer(text, from: ip)
        }.value
    }

    private func sendQuery(_ fd: Int32, _ text: String, to address: String) -> Int32? {
        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = in_port_t(RemoteDiscovery.discoveryPort).bigEndian
        addr.sin_addr.s_addr = inet_addr(address)
        let bytes = Array(text.utf8)
        return bytes.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return EINVAL }
            return withUnsafePointer(to: &addr) { sa in
                let len = socklen_t(MemoryLayout<sockaddr_in>.size)
                let sent = sendto(fd, base, bytes.count, 0, UnsafeRawPointer(sa).assumingMemoryBound(to: sockaddr.self), len)
                return sent < 0 ? errno : nil
            }
        }
    }

    /// 接收一个应答包；成功返回 (源IP, 数据字符串)，超时返回 nil。
    private func receive(_ fd: Int32, _ buf: inout [UInt8]) -> (String, String)? {
        var addr = sockaddr_in()
        var addrLen = socklen_t(MemoryLayout<sockaddr_in>.size)
        let bufCount = buf.count
        let ret = buf.withUnsafeMutableBytes { raw -> Int in
            guard let base = raw.baseAddress else { return -1 }
            return withUnsafeMutablePointer(to: &addr) { ptr in
                ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    Int(recvfrom(fd, base, bufCount, 0, $0, &addrLen))
                }
            }
        }
        if ret < 0 { return nil }
        let ip = String(cString: inet_ntoa(addr.sin_addr))
        let text = String(decoding: buf[0..<ret], as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return (ip, text)
    }

    private func parseAnswer(_ text: String, from ip: String) -> RemoteDevice? {
        let tok = text.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
        if tok.count >= 3 && tok[0] == "_anymote._tcp" {
            return RemoteDevice(
                ip: ip,
                model: tok.count > 1 ? tok[1] : "",
                mac: tok.count > 3 ? tok[3] : "",
                sn: tok.count > 4 ? tok[4] : ""
            )
        }
        return nil
    }

    public func stop() {
        thread?.cancel()
        thread = nil
    }
}

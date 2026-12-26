import Foundation
import Darwin

public enum ADBError: Error { case connection, identity, authorization, response }

public struct ProjectorDisplay: Equatable, Sendable {
    let width: Int
    let height: Int

    init?(_ report: String) {
        // Android 7 WindowManager 的 cur= 已包含旋转和分辨率覆盖。
        guard let field = report.split(whereSeparator: \.isWhitespace).first(where: { $0.hasPrefix("cur=") }) else { return nil }
        let pair = field.dropFirst(4).split(separator: "x")
        guard pair.count == 2, let w = Int(pair[0]), let h = Int(pair[1]),
              (64...16384).contains(w), (64...16384).contains(h), max(w,h) <= 4 * min(w,h) else { return nil }
        width = w; height = h
    }

    func videoSize(hd: Bool) -> String {
        let scale = min(Double(hd ? 1280 : 960) / Double(max(width, height)),
                        Double(hd ? 720 : 540) / Double(min(width, height)))
        func even(_ n: Int) -> Int { 2 * Int((Double(n) * scale / 2).rounded()) }
        return "\(even(width))x\(even(height))"
    }
}

extension Data {
    init(words: [UInt32]) { self = words.map(\.littleEndian).withUnsafeBytes { Data($0) } }
    func word(_ offset: Int) -> UInt32 {
        withUnsafeBytes { UInt32(littleEndian: $0.loadUnaligned(fromByteOffset: offset, as: UInt32.self)) }
    }
}

/// A cancellable handle. ADBLink owns the shared transport, not the calling view.
public final class DirectADB: @unchecked Sendable {
    static let capture = "exec:screencap -p 2>/dev/null"
    static let video = "exec:screenrecord --output-format=h264 --size 960x540 --bit-rate 2000000 --time-limit 120 -"
    static let videoHD = "exec:screenrecord --output-format=h264 --size 1280x720 --bit-rate 4000000 --time-limit 120 -"
    static let status = "exec:getprop ro.product.model; getprop ro.build.version.release; getprop ro.build.display.id; getprop ro.serialno; head -1 /proc/stat; cat /proc/meminfo; df -k /data"
    private let ip: String
    private let queue = DispatchQueue(label: "jmgo.adb")
    private let lock = NSLock()
    private var stopped = false
    private var active: ADBInbox?
    private var bound: ADBWire? // accessed on this handle's serial queue only
    public init(ip: String) { self.ip = ip }

    public func cancel() {
        lock.lock(); defer { lock.unlock() }
        stopped = true
        active?.fail(CancellationError())
    }

    private func perform(_ name: String, consume: ((Data) throws -> Void)?, input: Data?, timeout: Int) throws -> Data {
        let inbox = ADBInbox()
        lock.lock()
        if stopped { lock.unlock(); throw CancellationError() }
        active = inbox
        lock.unlock()
        defer { lock.lock(); active = nil; lock.unlock() }
        // A multi-step change must not continue on a replacement connection after its preflight.
        let wire = try bound ?? ADBLink.shared.acquire(ip)
        bound = wire
        return try wire.exchange(inbox, name, consume: consume, input: input, timeout: timeout)
    }

    public func screenshot() async throws -> Data { try await request(Self.capture, timeout: 60) }
    public func statistics() async throws -> String { String(decoding: try await request(Self.status), as: UTF8.self) }
    public func displaySize() async throws -> ProjectorDisplay? {
        let report = try await request("exec:dumpsys window displays | grep -m 1 'cur=' || echo unknown")
        return ProjectorDisplay(String(decoding: report, as: UTF8.self))
    }
    public func streamVideo(hd: Bool, display: ProjectorDisplay? = nil, consume: @escaping (Data) throws -> Void) async throws {
        var command = hd ? Self.videoHD : Self.video
        if let display {
            command = command.replacingOccurrences(of: hd ? "1280x720" : "960x540", with: display.videoSize(hd: hd))
        }
        _ = try await request(command, consume: consume)
    }
    func request(_ name: String, consume: ((Data) throws -> Void)? = nil,
                 input: Data? = nil, timeout: Int = 10) async throws -> Data {
        guard name.utf8.count < 4096 else { throw ADBError.response }
        return try await withTaskCancellationHandler(operation: {
            try await withCheckedThrowingContinuation { continuation in
                queue.async {
                    do {
                        continuation.resume(returning: try self.perform(name, consume: consume, input: input, timeout: timeout))
                    } catch { continuation.resume(throwing: error) }
                }
            }
        }, onCancel: { self.cancel() })
    }

}

typealias ADBPacket = (name: String, a: UInt32, b: UInt32, body: Data)

final class ADBInbox {
    private let condition = NSCondition()
    private var packets: [ADBPacket] = []
    private var error: Error?

    func fail(_ reason: Error) {
        condition.lock(); defer { condition.unlock() }
        error = error ?? reason
        condition.signal()
    }

    func push(_ packet: ADBPacket) throws {
        condition.lock(); defer { condition.unlock() }
        guard error == nil else { return }
        guard packets.count < 4 else { throw ADBError.response }
        packets.append(packet); condition.signal()
    }

    func check() throws {
        condition.lock(); defer { condition.unlock() }
        if let error { throw error }
    }

    func next(_ seconds: Int) throws -> ADBPacket {
        let end = Date(timeIntervalSinceNow: TimeInterval(seconds))
        condition.lock(); defer { condition.unlock() }
        while packets.isEmpty && error == nil {
            guard condition.wait(until: end) else { throw ADBError.connection }
        }
        if let error { throw error }
        return packets.removeFirst()
    }
}

final class ADBWire: @unchecked Sendable {
    let ip: String
    private let lock = NSLock()
    private let writer = NSLock()
    private var fd: Int32 = -1
    private var stopped = false
    private var sequence: UInt32 = 0
    private var streams: [UInt32: ADBInbox] = [:]
    private var captures = 0
    private let ready = DispatchGroup()
    private var failure: Error?
    private var lastPacket = DispatchTime.now()
    private var deadline = DispatchTime.now() // reader only

    init(ip: String) { self.ip = ip; ready.enter() }
    deinit { if fd >= 0 { Darwin.close(fd) } }

    func stop(_ error: Error = ADBError.connection) {
        lock.lock(); defer { lock.unlock() }
        guard !stopped else { return }
        stopped = true; failure = error
        if fd >= 0 { shutdown(fd, SHUT_RDWR) }
        for inbox in streams.values { inbox.fail(error) }
    }

    func start() {
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            var signalled = false
            do {
                try connect()
                ADBLink.shared.connected(self)
                ready.leave(); signalled = true
                while true {
                    // 后台暂停心跳，空闲不等于断线。shutdown 仍可唤醒 poll。
                    deadline = .distantFuture
                    let packet = try receive(authorized: true)
                    lock.lock()
                    lastPacket = .now()
                    let inbox = streams[packet.b]
                    lock.unlock()
                    if let inbox { try inbox.push(packet) }
                    else if packet.name == "OKAY", packet.a != 0 { try sendPacket("CLSE", packet.b, packet.a) }
                }
            } catch {
                ADBLink.shared.lost(self, error)
                stop(error)
                if !signalled { ready.leave() }
            }
        }
    }

    func pingIfIdle(force: Bool = false) throws {
        lock.lock(); let last = lastPacket; let capturing = captures > 0; lock.unlock()
        if capturing { return }
        if !force && last + 15 > .now() { return }
        let result = try exchange(ADBInbox(), "exec:echo OK", consume: nil, input: nil, timeout: 5)
        guard result.starts(with: [79, 75]) else { throw ADBError.connection }
    }

    private func wait(_ events: Int32, until end: DispatchTime) throws {
        let now = DispatchTime.now()
        guard end > now else { throw ADBError.connection }
        var p = pollfd(fd: fd, events: Int16(events), revents: 0)
        let ms: Int32 = end == .distantFuture ? -1 : Int32((end.uptimeNanoseconds - now.uptimeNanoseconds) / 1_000_000)
        guard poll(&p, 1, ms) > 0, p.revents & Int16(events) != 0 else { throw ADBError.connection }
    }

    private func connect() throws {
        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET); addr.sin_port = UInt16(5555).bigEndian
        guard inet_pton(AF_INET, ip, &addr.sin_addr) == 1 else { throw ADBError.connection }
        lock.lock()
        if !stopped { fd = socket(AF_INET, SOCK_STREAM, 0) }
        lock.unlock()
        var one: Int32 = 1
        guard fd >= 0, fcntl(fd, F_SETFL, O_NONBLOCK) == 0,
              setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, 4) == 0 else { throw ADBError.connection }
        // 旧版 adbd 每个 WRTE 都等待 OKAY；避免小包合并延迟。
        _ = setsockopt(fd, IPPROTO_TCP, TCP_NODELAY, &one, 4)
        deadline = .now() + 5
        let result = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard result == 0 || errno == EINPROGRESS else { throw ADBError.connection }
        try sendPacket("CNXN", 0x01000000, 4096, Data("host::\0".utf8))
        var reply = try receive()
        if reply.name == "AUTH" && reply.a == 1 {
            let identity = try ADBIdentity()
            try sendPacket("AUTH", 2, 0, identity.sign(reply.body))
            reply = try receive()
            if reply.name == "AUTH" && reply.a == 1 {
                try sendPacket("AUTH", 3, 0, identity.publicMessage())
                deadline = .now() + 45
                do { reply = try receive() } catch { throw ADBError.authorization }
            }
        }
        guard reply.name == "CNXN" else { throw ADBError.authorization }
    }

    func exchange(_ inbox: ADBInbox, _ name: String, consume: ((Data) throws -> Void)?, input: Data?, timeout: Int) throws -> Data {
        while ready.wait(timeout: .now() + .milliseconds(100)) == .timedOut { try inbox.check() }
        lock.lock()
        if let failure { lock.unlock(); throw failure }
        sequence &+= 1
        let stream = sequence
        streams[stream] = inbox
        if name == DirectADB.capture { captures += 1 }
        lock.unlock()
        var remote: UInt32 = 0
        defer {
            lock.lock()
            streams.removeValue(forKey: stream)
            if name == DirectADB.capture { captures -= 1 }
            lock.unlock()
            if remote != 0 { try? sendPacket("CLSE", stream, remote) }
        }
        try inbox.check()
        try sendPacket("OPEN", stream, 0, Data((name + "\0").utf8))
        let open = try inbox.next(min(timeout, 10))
        guard open.name == "OKAY", open.b == stream, open.a != 0 else { throw ADBError.response }
        remote = open.a
        if let input {
            for offset in stride(from: 0, to: input.count, by: 4096) {
                try inbox.check()
                let part = input.subdata(in: offset..<min(offset + 4096, input.count))
                try sendPacket("WRTE", stream, open.a, part)
                let ack = try inbox.next(timeout)
                guard ack.name == "OKAY", ack.b == stream, ack.a == open.a else { throw ADBError.response }
            }
        }
        var bytes = Data()
        let limit = name == DirectADB.capture ? 16777216 : (timeout == 10 ? 65536 : 4194304)
        while true {
            let packet = try inbox.next(timeout)
            guard packet.a == open.a, packet.b == stream else { throw ADBError.response }
            if packet.name == "CLSE" {
                if consume != nil { return Data() }
                guard !bytes.isEmpty else { throw ADBError.response }
                if name == DirectADB.capture {
                    guard bytes.count >= 24, bytes.starts(with: [137,80,78,71,13,10,26,10]),
                          bytes.suffix(12).elementsEqual([0,0,0,0,73,69,78,68,174,66,96,130])
                    else { throw ADBError.response }
                }
                return bytes
            }
            guard packet.name == "WRTE", bytes.count + packet.body.count <= limit
            else { throw ADBError.response }
            try sendPacket("OKAY", stream, open.a)
            if let consume {
                try consume(packet.body)
            } else { bytes.append(packet.body) }
        }
    }

    private func sendPacket(_ name: String, _ a: UInt32, _ b: UInt32, _ body: Data = Data()) throws {
        writer.lock(); defer { writer.unlock() }
        let end = DispatchTime.now() + 5
        let cmd = Data(name.utf8).word(0)
        let sum = body.reduce(UInt32(0)) { $0 + UInt32($1) }
        let bytes = Data(words: [cmd, a, b, UInt32(body.count), sum, ~cmd]) + body
        do { try bytes.withUnsafeBytes { raw in
            var offset = 0
            while offset < raw.count {
                try wait(Int32(POLLOUT), until: end)
                let count = Darwin.write(fd, raw.baseAddress! + offset, raw.count - offset)
                guard count > 0 else { throw ADBError.connection }
                offset += count
            }
        } } catch { stop(error); throw error }
    }

    private func read(_ size: Int) throws -> Data {
        var bytes = Data(count: size)
        try bytes.withUnsafeMutableBytes { (raw: UnsafeMutableRawBufferPointer) in
            var offset = 0
            while offset < size {
                try wait(Int32(POLLIN), until: deadline)
                let count = Darwin.read(fd, raw.baseAddress! + offset, size - offset)
                guard count > 0 else { throw ADBError.connection }
                offset += count
            }
        }
        return bytes
    }

    private func receive(authorized: Bool = false) throws -> (name: String, a: UInt32, b: UInt32, body: Data) {
        let header = try read(24)
        let name = String(decoding: header.prefix(4), as: UTF8.self)
        let limit: UInt32 = authorized && name == "WRTE" ? 256 * 1024 : 4096
        guard header.word(0) == ~header.word(20), header.word(12) <= limit else { throw ADBError.response }
        let body = try read(Int(header.word(12)))
        guard body.reduce(UInt32(0), { $0 + UInt32($1) }) == header.word(16) else { throw ADBError.response }
        return (name, header.word(4), header.word(8), body)
    }
}

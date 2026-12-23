import Foundation

/// 远程设备会话上下文。对应 Android 端 `remote/session/RemoteSession.kt`。
public struct RemoteSession: Codable, Equatable {
    public let sn: String
    public let ip: String
    public let name: String

    public var displayName: String { name.isEmpty ? ip : name }

    public func client(pin: String) -> AgentClient {
        AgentClient(ip: ip, port: AgentClient.defaultPort, pin: pin)
    }

    public var label: String { displayName == ip ? ip : "\(ip)（\(displayName)）" }

    public init(ip: String, name: String, sn: String = "") {
        let serial = sn.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        self.sn = ["UNKNOWN", "NULL", "N/A", "-"].contains(serial) || serial.allSatisfy { $0 == "0" } ? "" : serial
        self.ip = ip
        self.name = name
    }
}

public extension Array where Element == RemoteSession {
    /// 只在握手通过后更新。相同型号不代表同一台设备。
    mutating func remember(_ device: RemoteSession) {
        let old = first { $0.ip == device.ip }
        let serial = device.sn.isEmpty ? old?.sn ?? "" : device.sn
        removeAll { $0.ip == device.ip || (!serial.isEmpty && $0.sn == serial) }
        insert(RemoteSession(ip: device.ip, name: device.name, sn: serial), at: 0)
    }
}

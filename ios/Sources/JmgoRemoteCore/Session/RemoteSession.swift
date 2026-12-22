import Foundation

/// 远程设备会话上下文。对应 Android 端 `remote/session/RemoteSession.kt`。
public struct RemoteSession {
    public let ip: String
    public let name: String

    public var displayName: String { name.isEmpty ? ip : name }

    public func client(pin: String) -> AgentClient {
        AgentClient(ip: ip, port: AgentClient.defaultPort, pin: pin)
    }

    public init(ip: String, name: String) {
        self.ip = ip
        self.name = name
    }
}

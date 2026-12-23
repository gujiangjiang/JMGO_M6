import Foundation

/// 跨端共享命令码（数据来自 `shared/spec/commands.json`）。
/// 对应 Android 端 `holatek/HolatekCmd.kt`。iOS 遥控工具箱通过远程 Agent HTTP
/// 读写参数时，service/cmd 数值两端都从这份共享 JSON 取，避免逻辑跑偏。
public struct CommandCode {
    public let name: String
    public let service: Int
    public let code: Int
    public let kind: String?
    public let min: Int?
    public let max: Int?
    public let desc: String?

    public init(name: String, service: Int, code: Int, kind: String?, min: Int?, max: Int?, desc: String?) {
        self.name = name
        self.service = service
        self.code = code
        self.kind = kind
        self.min = min
        self.max = max
        self.desc = desc
    }
}

/// 命令码表：按命令名索引。
public final class CommandCodes {

    public private(set) var services: [(name: String, id: Int, desc: String?)] = []
    public private(set) var commands: [String: CommandCode] = [:]

    public init() {}

    /// 从 `commands.json` 的 Data 解析。
    public func load(jsonData: Data) throws {
        let root = try JSONSerialization.jsonObject(with: jsonData) as? [String: Any] ?? [:]
        if let svcArr = root["services"] as? [[String: Any]] {
            services = svcArr.compactMap { s in
                guard let name = s["name"] as? String, let id = s["id"] as? Int else { return nil }
                return (name, id, s["desc"] as? String)
            }
        }
        if let cmdArr = root["commands"] as? [[String: Any]] {
            for c in cmdArr {
                guard let name = c["name"] as? String,
                      let service = c["service"] as? Int,
                      let code = c["code"] as? Int else { continue }
                commands[name] = CommandCode(
                    name: name,
                    service: service,
                    code: code,
                    kind: c["kind"] as? String,
                    min: c["min"] as? Int,
                    max: c["max"] as? Int,
                    desc: c["desc"] as? String
                )
            }
        }
    }

    /// 便捷：SVC_DLP(0) / SVC_TV(1) 等服务 id。
    public func serviceID(named name: String) -> Int? {
        services.first { $0.name == name }?.id
    }
}

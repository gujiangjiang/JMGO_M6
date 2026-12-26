import Foundation

public struct ProjectorPackage: Identifiable, Sendable {
    public let id: String
    public let system: Bool
    public let disabled: Bool
}

public enum PackageAction: String, Identifiable, Sendable {
    case uninstall, clear, disable = "disable-user --user 0", enable
    public var id: String { rawValue }
}

public struct ProjectorFile: Sendable {
    public let name: String
    public let dir: Bool
    public let size: Int64
    public let mtime: Int64
}

extension DirectADB {
    public static let buffers = ["main", "system", "crash", "events", "all"]
    public static let levels = ["V", "D", "I", "W", "E", "F"]

    public func logs(buffer: String, level: String, consume: @escaping (Data) -> Void) async throws {
        guard Self.buffers.contains(buffer), Self.levels.contains(level) else { throw ADBError.response }
        let service = ADBCommands.logs.replacingOccurrences(of: "@buffer@", with: buffer)
            .replacingOccurrences(of: "@level@", with: level)
        _ = try await request(service, consume: consume, timeout: 3600)
    }

    private func text(_ command: String, input: Data? = nil) async throws -> String {
        String(decoding: try await request(command, input: input, timeout: 120), as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public func packages() async throws -> [ProjectorPackage] {
        let lines = try await text(ADBCommands.packages).components(separatedBy: "\n")
        guard let system = lines.firstIndex(of: ":system"), let disabled = lines.firstIndex(of: ":disabled"),
              system < disabled, lines.last == ":end" else { throw ADBError.response }
        let off = Set(lines[(disabled + 1)...])
        return lines[..<disabled].enumerated().compactMap { index, line in
            guard line.hasPrefix("package:") else { return nil }
            let id = String(line.dropFirst(8))
            guard !id.isEmpty, id.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_" || $0 == ".") }) else { return nil }
            return ProjectorPackage(id: id, system: index > system, disabled: off.contains(line))
        }.sorted { $0.id < $1.id }
    }

    public func details(_ item: ProjectorPackage) async throws -> String {
        try await text(ADBCommands.details.replacingOccurrences(of: "@package@", with: item.id))
    }

    public func change(_ item: ProjectorPackage, action: PackageAction) async throws {
        guard !item.system, !item.id.hasPrefix("com.gujiangjiang.jmgocontrol") else { throw ADBError.response }
        let result = try await text(ADBCommands.change.replacingOccurrences(of: "@package@", with: item.id)
            .replacingOccurrences(of: "@action@", with: action.rawValue))
        let expected = action == .disable ? "new state: disabled-user" : action == .enable ? "new state: enabled" : "Success"
        guard result.hasSuffix(expected) else { throw ADBError.response }
    }

    static func quoted(_ path: String) throws -> String {
        guard path == "/sdcard" || path.hasPrefix("/sdcard/"), !path.contains("\0"),
              !path.split(separator: "/").contains(where: { $0 == "." || $0 == ".." }) else { throw ADBError.response }
        return "'" + path.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    public func files(_ path: String) async throws -> [ProjectorFile] {
        let command = ADBCommands.listFiles.replacingOccurrences(of: "@path@", with: try Self.quoted(path))
        var entries = try await text(command).components(separatedBy: "\0")
        guard entries.popLast() == "OK" else { throw ADBError.response }
        return try entries.map { entry in
            let parts = entry.split(separator: "\n", maxSplits: 1)
            let fields = parts.first?.split(separator: " ") ?? []
            guard parts.count == 2, fields.count == 2, let size = Int64(fields[0]), let time = Int64(fields[1]),
                  size >= 0, (0...253402300799).contains(time), ["d", "f"].contains(parts[1].prefix(1)) else { throw ADBError.response }
            let name = String(parts[1].dropFirst())
            guard !["", ".", ".."].contains(name), !name.contains("/") else { throw ADBError.response }
            return ProjectorFile(name: name, dir: parts[1].first == "d", size: size, mtime: time * 1000)
        }
    }

    public static let transferLimit = 128 * 1024 * 1024

    public func download(_ path: String, size: Int64) async throws -> Data {
        guard size >= 0, size <= Self.transferLimit else { throw ADBError.response }
        var data = Data()
        let command = ADBCommands.download.replacingOccurrences(of: "@path@", with: try Self.quoted(path))
        _ = try await request(command, consume: { chunk in
            guard data.count + chunk.count <= size + 2 else { throw ADBError.response }
            data.append(chunk)
        }, timeout: 30)
        guard data.count == size + 2, data.suffix(2) == Data("OK".utf8) else { throw ADBError.response }
        data.removeLast(2)
        return data
    }

    /// 删除文件或目录（路径须在 /sdcard 下，经 quoted() 校验）。
    public func delete(_ path: String) async throws {
        let command = ADBCommands.delete.replacingOccurrences(of: "@path@", with: try Self.quoted(path))
        guard try await text(command) == "OK" else { throw ADBError.response }
    }

    /// 重命名 / 移动（目标不存在时才执行，避免覆盖）。
    public func rename(_ source: String, to target: String) async throws {
        let src = try Self.quoted(source); let dst = try Self.quoted(target)
        guard src != dst else { throw ADBError.response }
        let command = ADBCommands.rename.replacingOccurrences(of: "@src@", with: src)
            .replacingOccurrences(of: "@dst@", with: dst)
        guard try await text(command) == "OK" else { throw ADBError.response }
    }

    /// 复制文件或目录。
    public func copy(_ source: String, to target: String) async throws {
        let src = try Self.quoted(source); let dst = try Self.quoted(target)
        guard src != dst, !target.hasPrefix(source + "/") else { throw ADBError.response }
        let command = ADBCommands.copy.replacingOccurrences(of: "@src@", with: src)
            .replacingOccurrences(of: "@dst@", with: dst)
        guard try await text(command) == "OK" else { throw ADBError.response }
    }

    public func upload(_ data: Data, directory: String, name: String) async throws {
        guard !name.contains("/"), !name.isEmpty, data.count <= Self.transferLimit else { throw ADBError.response }
        let command = ADBCommands.upload.replacingOccurrences(of: "@size@", with: String(data.count))
            .replacingOccurrences(of: "@temp@", with: "'/sdcard/.jmgo-\(UUID().uuidString)'")
            .replacingOccurrences(of: "@path@", with: try Self.quoted(directory + "/" + name))
        guard try await text(command, input: data) == "OK" else { throw ADBError.response }
    }

    public func install(_ data: Data) async throws {
        guard !data.isEmpty, data.count <= Self.transferLimit else { throw ADBError.response }
        let command = ADBCommands.install.replacingOccurrences(of: "@size@", with: String(data.count))
            .replacingOccurrences(of: "@temp@", with: "'/data/local/tmp/jmgo-\(UUID().uuidString).apk'")
        guard try await text(command, input: data).hasSuffix("Success") else { throw ADBError.response }
    }

    public func resetInstaller() async throws {
        guard try await text(ADBCommands.resetInstaller) == "Success" else { throw ADBError.response }
    }

    public static var choices: [String: [Int]] { ADBCommands.controls.mapValues { $0.1 } }

    public func projectorSettings(keys: Set<String>? = nil) async throws -> [String: Int] {
        let selected = keys ?? Set(ADBCommands.queries.keys)
        var command = ADBCommands.readPrefix
        for key in selected.sorted() {
            guard let query = ADBCommands.queries[key] else { throw ADBError.response }
            command += "\necho \"\(key)=$(\(query))\""
        }
        let lines = try await text(command + "\necho END").components(separatedBy: "\n")
        guard lines.last == "END" else { throw ADBError.response }
        var result = [String: Int]()
        for line in lines {
            let parts = line.components(separatedBy: "=")
            if parts.count == 2, selected.contains(parts[0]),
               let value = Int32(parts[1], radix: 16), value >= 0 { result[parts[0]] = Int(value) }
        }
        return result
    }

    public func adjust(_ key: String, value: Int) async throws {
        guard let (command, values) = ADBCommands.controls[key], values.contains(value),
              let old = try await projectorSettings(keys: [key])[key], values.contains(old),
              try await text(command.replacingOccurrences(of: "@value@", with: String(value))) == "OK",
              try await projectorSettings(keys: [key])[key] == value else { throw ADBError.response }
    }

    public func openPage(_ key: String) async throws {
        guard let command = ADBCommands.pages[key],
              try await text(command).components(separatedBy: "\n").contains("Status: ok") else { throw ADBError.response }
    }

    public func startup() async throws -> [String: Bool] {
        let lines = try await text(ADBCommands.bootList).components(separatedBy: "\n")
        guard lines.last == "END" else { throw ADBError.response }
        var result = [String: Bool]()
        for line in lines.dropLast() {
            let id = String(line.dropFirst(2))
            guard line.hasPrefix("0=") || line.hasPrefix("1="),
                  id.range(of: #"\A[A-Za-z0-9_.]+/[A-Za-z0-9_.$]+\z"#, options: .regularExpression) != nil else { throw ADBError.response }
            if !id.hasPrefix("com.gujiangjiang.jmgocontrol") { result[id] = line.hasPrefix("1=") }
        }
        return result
    }

    @discardableResult public func setStartup(_ id: String, enable: Bool) async throws -> [String: Bool] {
        guard try await startup()[id] == !enable else { throw ADBError.response }
        let cmd = ADBCommands.bootChange.replacingOccurrences(of: "@pkg@", with: String(id.prefix { $0 != "/" }))
            .replacingOccurrences(of: "@component@", with: id)
            .replacingOccurrences(of: "@action@", with: enable ? "enable" : "disable")
        guard try await text(cmd).hasSuffix(enable ? "new state: enabled" : "new state: disabled") else { throw ADBError.response }
        let list = try await startup()
        guard list[id] == enable else { throw ADBError.response }
        return list
    }
}

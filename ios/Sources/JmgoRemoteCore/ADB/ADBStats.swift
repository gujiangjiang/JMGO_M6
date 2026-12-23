import Foundation

public struct ADBStats {
    private var last: (total: Int64, idle: Int64)?
    public init() {}

    public mutating func sample(_ text: String, preserving previous: [String: Any] = [:]) -> [String: Any] {
        let lines = text.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        var result: [String: Any] = [:]
        for (key, value) in zip(["model", "android", "firmware", "sn"], lines) where !value.isEmpty {
            result[key] = value
        }
        var total: Int64?, available: Int64?
        for line in lines.dropFirst(4) {
            let fields = line.split(whereSeparator: \.isWhitespace)
            guard fields.count >= 2 else { continue }
            func amount(_ value: Substring) -> Int64? {
                guard let n = Int64(value), (0...1_000_000_000_000).contains(n) else { return nil }
                return n
            }
            switch fields[0] {
            case "cpu":
                let ticks = fields.dropFirst().prefix(8).compactMap(amount)
                guard ticks.count >= 5 else { continue }
                let sum = ticks.reduce(0, +), idle = ticks[3] + ticks[4]
                if let last, sum > last.total, idle >= last.idle {
                    result["cpuPercent"] = Int(max(0, 100 - 100 * (idle - last.idle) / (sum - last.total)))
                } else { result["cpuState"] = "sampling" }
                last = (sum, idle)
            case "MemTotal:": total = amount(fields[1])
            case "MemAvailable:": available = amount(fields[1])
            default:
                if fields.last == "/data", fields.count >= 5, let size = amount(fields[1]),
                   let free = amount(fields[3]), size >= free {
                    result["romTotal"] = size * 1024; result["romUsed"] = (size - free) * 1024
                }
            }
        }
        if let total, let available, total >= available {
            result["ramTotal"] = total * 1024; result["ramUsed"] = (total - available) * 1024
        }
        guard result["ramTotal"] != nil || result["romTotal"] != nil || result["cpuPercent"] != nil || result["cpuState"] != nil else { return [:] }
        // 设备信息可以沿用；CPU 状态和百分比必须来自同一次读数。
        var snapshot = previous
        snapshot["cpuPercent"] = nil
        snapshot["cpuState"] = nil
        if result["cpuPercent"] == nil && result["cpuState"] == nil { result["cpuState"] = "unavailable" }
        return snapshot.merging(result) { _, new in new }
    }
}

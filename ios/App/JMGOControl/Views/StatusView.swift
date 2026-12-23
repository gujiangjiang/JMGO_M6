import SwiftUI
import JmgoRemoteCore

struct StatusView: View {
    @EnvironmentObject private var device: RemoteDeviceModel
    @Environment(\.scenePhase) private var phase
    @State private var data: [String: Any] = [:]
    @State private var note = "正在读取…"
    @State private var lastUpdate: String?
    @State private var attempt = 0

    var body: some View {
        List {
            Section {
                meter("CPU", data["cpuPercent"] as? Int, cpuNote)
                capacity("内存 RAM", "ram")
                capacity("存储 ROM", "rom")
            } header: { Text(note) }
            Section("设备信息") {
                LabeledContent("型号", value: data["model"] as? String ?? device.name)
                LabeledContent("IP", value: device.ip)
                LabeledContent("序列号", value: value("sn"))
                LabeledContent("Android", value: value("android"))
                LabeledContent("固件", value: value("firmware"))
            }.textSelection(.enabled)
        }
        .navigationTitle("设备状态")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("刷新", systemImage: "arrow.clockwise") { attempt += 1 }
            }
        }
        .task(id: phase == .active ? attempt : -1) {
            guard phase == .active else { return }
            var stats = ADBStats()
            note = lastUpdate == nil ? "正在读取…" : "正在刷新…"
            var failures = 0
            while !Task.isCancelled {
                let connection = DirectADB(ip: device.ip)
                defer { connection.cancel() }
                do {
                    while !Task.isCancelled {
                        let text = try await connection.statistics()
                        guard !Task.isCancelled else { return }
                        let sample = stats.sample(text, preserving: data)
                        guard !sample.isEmpty else { throw ADBError.response }
                        data = sample
                        failures = 0
                        let time = Date.now.formatted(date: .omitted, time: .standard)
                        lastUpdate = time
                        note = "更新于 \(time)"
                        try await Task.sleep(for: .seconds(2))
                    }
                } catch {
                    guard !Task.isCancelled else { return }
                    switch error {
                    case ADBError.authorization: note = "请在投影仪上确认调试授权后刷新"; return
                    case ADBError.identity: note = "请解锁手机后刷新"; return
                    default: break
                    }
                    failures += 1
                    if failures == 1 { continue }
                    note = lastUpdate.map { "刷新失败 · 上次更新 \($0)" } ?? "请检查网络调试和授权"
                    try? await Task.sleep(for: .seconds(5))
                }
            }
        }
    }

    private var cpuNote: String? {
        switch data["cpuState"] as? String {
        case "sampling": return "正在取样…"
        case "unavailable": return "系统未提供整机负载"
        default: return nil
        }
    }

    private func value(_ key: String) -> String {
        guard let item = data[key], !(item is NSNull) else { return "—" }
        return String(describing: item)
    }

    private func capacity(_ name: String, _ key: String) -> some View {
        let used = data[key + "Used"] as? Int64 ?? 0
        let total = data[key + "Total"] as? Int64 ?? 0
        func size(_ n: Int64) -> String { ByteCountFormatter.string(fromByteCount: n, countStyle: .binary) }
        return meter(name, total > 0 ? Int(used * 100 / total) : nil, total > 0 ? "已用 \(size(used)) / \(size(total))" : nil)
    }

    private func meter(_ title: String, _ percent: Int?, _ detail: String?) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            LabeledContent(title, value: percent.map { "\($0)%" } ?? "—")
            if let percent { ProgressView(value: Double(percent), total: 100).tint(.teal) }
            if let detail { Text(detail).font(.caption).foregroundStyle(.secondary) }
        }.padding(.vertical, 6)
    }
}

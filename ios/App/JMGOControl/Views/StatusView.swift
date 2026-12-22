import SwiftUI
import JmgoRemoteCore

struct StatusView: View {
    @EnvironmentObject private var device: RemoteDeviceModel
    @EnvironmentObject private var settings: SettingsStore
    @Environment(\.scenePhase) private var phase
    @State private var data: [String: Any] = [:]
    @State private var note = "正在读取…"
    @State private var editing = false
    @State private var direct = false
    @State private var confirm = false
    @State private var attempt = 0

    var body: some View {
        List {
            Section {
                Button(direct ? "切换到远程助手" : "使用 ADB 直连") {
                    if direct { direct = false; attempt += 1 } else { confirm = true }
                }
                if direct { Button("重新连接") { attempt += 1 } }
            }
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
                LabeledContent("DLP 版本", value: value("dlp"))
                LabeledContent("MCU 版本", value: value("mcu"))
                LabeledContent("DMD 类型", value: value("dmdType"))
                LabeledContent("DMD 版本", value: value("dmdVersion"))
            }.textSelection(.enabled)
        }
        .navigationTitle("设备状态")
        .toolbar { if !direct { Button("输入 PIN") { editing = true } } }
        .alert("ADB 直连", isPresented: $confirm) {
            Button("取消", role: .cancel) {}
            Button("连接") { direct = true; attempt += 1 }
        } message: { Text("仅在可信网络使用。首次连接请在投影仪上允许此手机进行调试。调试授权范围包括设备控制。") }
        .sheet(isPresented: $editing) {
            PinInputSheet(initial: settings.agentClientPin) { settings.agentClientPin = $0 }
        }
        .task(id: phase == .active && !editing ? attempt : -1) {
            guard phase == .active, !editing else { return }
            data = [:]
            if direct {
                let connection = DirectADB(ip: device.ip)
                defer { connection.cancel() }
                var stats = ADBStats()
                note = "正在连接，请在投影仪上确认调试授权…"
                while !Task.isCancelled {
                    do {
                        let text = try await connection.statistics()
                        guard !Task.isCancelled else { return }
                        data = stats.sample(text)
                        note = "ADB 直连 · \(Date.now.formatted(date: .omitted, time: .standard))"
                        try await Task.sleep(for: .seconds(2))
                    } catch {
                        if !Task.isCancelled { data = [:]; note = "请检查网络调试和授权，或切换到远程助手" }
                        return
                    }
                }
                return
            }
            guard !settings.agentClientPin.isEmpty else { note = "选择 ADB 直连，或输入远程助手 PIN"; return }
            note = "正在读取…"
            let client = device.session.client(pin: settings.agentClientPin)
            while !Task.isCancelled {
                let result = await client.read("/status")
                guard !Task.isCancelled else { return }
                if result.code == 404 {
                    note = "请升级投影仪端远程助手至 0.6.0 或更高版本"
                    let legacy = await client.read("/info")
                    if !Task.isCancelled { data = legacy.json() ?? [:] }
                    return
                }
                data = result.ok ? result.json() ?? [:] : [:]
                if result.code == 403 { note = "请点右上角输入投影仪的远程助手 PIN"; return }
                note = data.isEmpty ? "无法读取，请检查远程助手和网络" : "每 2 秒刷新 · \(Date.now.formatted(date: .omitted, time: .standard))"
                try? await Task.sleep(for: .seconds(2))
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

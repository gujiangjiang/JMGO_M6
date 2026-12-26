import SwiftUI
import JmgoRemoteCore

struct StatusView: View {
    @EnvironmentObject private var device: RemoteDeviceModel
    @Environment(\.scenePhase) private var phase
    @State private var data: [String: Any] = [:]
    @State private var note = L("reading")
    @State private var lastUpdate: String?
    @State private var attempt = 0

    var body: some View {
        List {
            Section {
                meter("CPU", data["cpuPercent"] as? Int, cpuNote)
                capacity(L("ram"), "ram")
                capacity(L("rom"), "rom")
            } header: { Text(note) }
            Section(L("sys_about")) {
                LabeledContent(L("about_model"), value: data["model"] as? String ?? device.name)
                LabeledContent("IP", value: device.ip)
                LabeledContent(L("about_sn"), value: value("sn"))
                LabeledContent("Android", value: value("android"))
                LabeledContent(L("remote_fw"), value: value("firmware"))
            }.textSelection(.enabled)
        }
        .remoteList()
        .navigationTitle(L("remote_status"))
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(L("fs_refresh"), systemImage: "arrow.clockwise") { attempt += 1 }
            }
        }
        .onChange(of: device.recovery) { _, _ in attempt += 1 }
        .task(id: phase == .active ? attempt : -1) {
            guard phase == .active else { return }
            var stats = ADBStats()
            note = lastUpdate == nil ? L("reading") : L("refreshing")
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
                        note = L("updated", time)
                        try await Task.sleep(for: .seconds(2))
                    }
                } catch {
                    guard !Task.isCancelled else { return }
                    switch error {
                    case ADBError.authorization: note = L("status_authorize"); return
                    case ADBError.identity: note = L("status_unlock"); return
                    default: break
                    }
                    failures += 1
                    if failures == 1 { continue }
                    note = lastUpdate.map { L("stale_adb", $0) } ?? L("live_connect_error")
                    try? await Task.sleep(for: .seconds(5))
                }
            }
        }
    }

    private var cpuNote: String? {
        switch data["cpuState"] as? String {
        case "sampling": return L("sampling")
        case "unavailable": return L("cpu_unavailable")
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
        return meter(name, total > 0 ? Int(used * 100 / total) : nil, total > 0 ? L("used", size(used),size(total)) : nil)
    }

    private func meter(_ title: String, _ percent: Int?, _ detail: String?) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            LabeledContent(title, value: percent.map { "\($0)%" } ?? "—")
            if let percent { ProgressView(value: Double(percent), total: 100).tint(Design.accentSecondary) }
            if let detail { Text(detail).font(.caption).foregroundStyle(.secondary) }
        }.padding(.vertical, 6)
    }
}

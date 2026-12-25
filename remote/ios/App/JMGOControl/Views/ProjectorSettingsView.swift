import SwiftUI
import JmgoRemoteCore

struct ProjectorSettingsView: View {
    let ip: String
    @State private var values: [String: Int] = [:]
    @State private var boot: [String: Bool] = [:]
    @State private var busy = false
    @State private var status = ""
    @State private var pending: Change?
    @State private var confirming = false

    private enum Change {
        case setting(String, Int, String)
        case receiver(String, Bool)

        var message: String {
            switch self {
            case .setting(_, _, let message): return message
            case .receiver(let id, let enable):
                return L("m6_boot") + " → " + (enable ? L("on") : L("off")) + "\n" + id + "\n" + L("m6_boot_note")
            }
        }
    }

    @ViewBuilder private func control(_ key: String, _ title: String, _ labels: [String]) -> some View {
        if let current = values[key], let options = DirectADB.choices[key], options.count == labels.count {
            Menu {
                ForEach(options.indices, id: \.self) { index in
                    Button(labels[index]) {
                        pending = .setting(key, options[index], title + " → " + labels[index]); confirming = true
                    }.disabled(options[index] == current)
                }
            } label: {
                LabeledContent(title, value: options.firstIndex(of: current).map { labels[$0] } ?? String(current))
            }.disabled(!options.contains(current))
        }
    }

    private func page(_ key: String, _ title: String) -> some View {
        Button(title) { Task { await run(page: key) } }
    }

    var body: some View {
        List {
            Section {
                if busy { ProgressView() }
                if !status.isEmpty { Text(status) }
                control("lamp", L("tb_brightness"), L("m6_lamp_modes").components(separatedBy: "|"))
                control("fan", L("sys_fan"), [L("fan_auto")] + (1...3).map { L("fan_level", $0) })
                control("sound", L("m6_sound"), L("m6_modes").components(separatedBy: "|"))
                control("spdif", "SPDIF", ["PCM", "RAW", "SPDIF", "HDMI"])
                control("output", L("m6_output"), L("m6_channels").components(separatedBy: "|"))
                control("source", L("m6_source"), L("m6_sources").components(separatedBy: "|"))
            } header: { Text(ip) } footer: { Text(L("m6_read")) }
            Section {
                control("dream", L("m6_dream"), [L("off"), L("on")])
                control("sleep", L("m6_sleep"), [L("off"), L("on")])
                control("dock", L("m6_dock"), [L("off"), L("on")])
            } footer: { Text(L("m6_theme_note")) }
            Section {
                ForEach(boot.keys.sorted(), id: \.self) { id in
                    let enabled = boot[id] == true
                    Button {
                        pending = .receiver(id, !enabled); confirming = true
                    } label: { LabeledContent(id, value: enabled ? L("on") : L("off")) }
                }
            } header: { Text(L("m6_boot")) } footer: { Text(L("m6_boot_note")) }
            Section {
                page("update", L("sys_update")); page("wifi", L("sys_wifi"))
                page("pair", L("m6_pair")); page("launcher", L("m6_launcher"))
                page("cast", L("m6_cast")); page("language", L("m6_language")); page("keyboard", L("m6_keyboard"))
            } header: { Text(L("m6_pages")) } footer: { Text(L("m6_pages_note")) }
        }
        .remoteList()
        .navigationTitle(L("m6_controls"))
        .toolbar { Button(L("fs_refresh"), systemImage: "arrow.clockwise") { Task { await run() } } }
        .disabled(busy)
        .task { await run() }
        .alert(ip, isPresented: $confirming, presenting: pending) { change in
            Button(L("dialog_cancel"), role: .cancel) {}
            Button(L("dialog_ok")) { Task { await run(change: change) } }
        } message: { change in Text(verbatim: change.message) }
    }

    private func run(change: Change? = nil, page: String? = nil) async {
        guard !busy else { return }
        busy = true; status = ""
        // 单个 ADB 连接内完成「写入 + 按需回读」，避免每次修改重开连接与全量读取；
        // 自启动列表依赖慢速 dumpsys，只在初始加载和切换自启动项后回读。
        let adb = DirectADB(ip: ip)
        defer { adb.cancel(); busy = false }
        var actionError: Error?
        var readOK = true
        do {
            if let page { try await adb.openPage(page); status = L("adb_done"); return }
            switch change {
            case .setting(let key, let value, _): try await adb.adjust(key, value: value)
            case .receiver(let id, let enable): try await adb.setStartup(id, enable: enable)
            case nil: break
            }
        } catch { actionError = error }
        switch change {
        case .setting:
            if let v = try? await adb.projectorSettings() { values = v } else { values = [:]; readOK = false }
        case .receiver:
            if let v = try? await adb.startup() { boot = v } else { boot = [:]; readOK = false }
        default:
            if let v = try? await adb.projectorSettings() { values = v } else { values = [:]; readOK = false }
            if let v = try? await adb.startup() { boot = v } else { boot = [:]; readOK = false }
        }
        status = (actionError == nil && readOK) ? L("adb_done") : L("m6_failed")
    }
}

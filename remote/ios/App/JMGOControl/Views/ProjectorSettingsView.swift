import SwiftUI
import JmgoRemoteCore

struct ProjectorSettingsView: View {
    @EnvironmentObject private var device: RemoteDeviceModel
    let ip: String
    @State private var values: [String: Int] = [:]
    @State private var busy = false
    @State private var session: DirectADB?
    @State private var dreams: DirectADB?
    private let dreamKeys: Set<String> = ["dream", "sleep", "dock"]
    @State private var status = ""
    @State private var pending: Change?
    @State private var confirming = false

    private enum Change {
        case setting(String, Int, String)

        var message: String {
            switch self {
            case .setting(_, _, let message): return message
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
            }.disabled(busy || !options.contains(current))
        } else {
            let waiting = (busy && values.isEmpty) || (dreamKeys.contains(key) && dreams != nil)
            LabeledContent(title, value: waiting ? "…" : "—").foregroundStyle(.secondary)
        }
    }

    private func page(_ key: String, _ title: String) -> some View {
        Button(title) { Task { await run(page: key) } }.disabled(busy)
    }

    private var powerLabel: some View {
        let value = values["label"]
        let loading = busy && values.isEmpty
        return Section {
            if value == 0 || value == 1 {
                Toggle(L("m6_label"), isOn: Binding(get: { value == 1 }, set: { enabled in
                    Task { await run(change: .setting("label", enabled ? 1 : 0, L("m6_label"))) }
                })).disabled(busy)
            } else {
                LabeledContent(L("m6_label"), value: loading ? "…" : "—").foregroundStyle(.secondary)
            }
        } footer: {
            switch value {
            case 0, 1: Text(L("m6_label_note"))
            case 2: Text(L("m6_label_patch"))
            case 3: Text(L("m6_label_storage"))
            default: Text(loading ? L("tb_working") : L("m6_failed"))
            }
        }
    }

    var body: some View {
        List {
            Section {
                HStack {
                    if busy { ProgressView() }
                    Text(busy ? L("tb_working") : status).font(.footnote)
                }.frame(minHeight: 22)
                control("lamp", L("tb_brightness"), L("m6_lamp_modes").components(separatedBy: "|"))
                control("fan", L("sys_fan"), [L("fan_auto")] + (1...3).map { L("fan_level", $0) })
                control("sound", L("m6_sound"), L("m6_modes").components(separatedBy: "|"))
                control("spdif", "SPDIF", ["PCM", "RAW", "SPDIF", "HDMI"])
                control("output", L("m6_output"), L("m6_channels").components(separatedBy: "|"))
                control("source", L("m6_source"), L("m6_sources").components(separatedBy: "|"))
            } header: { Text(ip) } footer: { Text(L("m6_read")) }
            powerLabel
            Section {
                control("dream", L("m6_dream"), [L("off"), L("on")])
                control("sleep", L("m6_sleep"), [L("off"), L("on")])
                control("dock", L("m6_dock"), [L("off"), L("on")])
            } footer: { Text(L("m6_theme_note")) }
            Section {
                NavigationLink(L("m6_boot")) { StartupView(ip: ip) }
            }
            Section {
                page("update", L("sys_update")); page("wifi", L("sys_wifi"))
                page("pair", L("m6_pair")); page("launcher", L("m6_launcher"))
                page("cast", L("m6_cast")); page("language", L("m6_language")); page("keyboard", L("m6_keyboard"))
            } header: { Text(L("m6_pages")) } footer: { Text(L("m6_pages_note")) }
        }
        .remoteList()
        .navigationTitle(L("m6_controls"))
        .toolbar { Button(L("fs_refresh"), systemImage: "arrow.clockwise") { Task { await run() } }.disabled(busy) }
        .task(id: device.recovery) { await run() }
        .onDisappear {
            session?.cancel(); session = nil; busy = false
            dreams?.cancel(); dreams = nil
        }
        .alert(ip, isPresented: $confirming, presenting: pending) { change in
            Button(L("dialog_cancel"), role: .cancel) {}
            Button(L("dialog_ok")) { Task { await run(change: change) } }
        } message: { change in Text(verbatim: change.message) }
    }

    private func run(change: Change? = nil, page: String? = nil) async {
        guard !busy else { return }
        busy = true; status = ""
        let adb = DirectADB(ip: ip)
        session = adb
        do {
            if let page {
                try await adb.openPage(page)
            } else if case .setting(let key, let value, _) = change {
                try await adb.adjust(key, value: value)
                guard session === adb else { return }
                values[key] = value
            } else {
                dreams?.cancel(); dreams = nil; values = [:]
                let keys = Set(DirectADB.choices.keys).subtracting(dreamKeys)
                let hardware = try await adb.projectorSettings(keys: keys)
                guard session === adb else { return }
                values = hardware
                let reader = DirectADB(ip: ip)
                dreams = reader
                Task {
                    defer { reader.cancel() }
                    let result = try? await reader.projectorSettings(keys: dreamKeys)
                    guard dreams === reader else { return }
                    dreams = nil
                    values.merge(result ?? [:]) { _, new in new }
                }
            }
            guard session === adb else { return }
            status = L("adb_done")
        } catch {
            guard session === adb else { return }
            adb.cancel(); session = nil
            if case .setting(let key, _, _) = change { values[key] = nil }
            status = L("m6_failed")
        }
        session = nil; busy = false
    }

}

private struct StartupView: View {
    @EnvironmentObject private var device: RemoteDeviceModel
    let ip: String
    @State private var boot: [String: Bool] = [:]
    @State private var startup: DirectADB?
    @State private var bootStatus = ""
    @State private var pending: (String, Bool)?
    @State private var confirming = false

    var body: some View {
        List {
            Section {
                LabeledContent(ip, value: bootStatus)
                ForEach(boot.keys.sorted(), id: \.self) { id in
                    let enabled = boot[id] == true
                    Button {
                        pending = (id, !enabled); confirming = true
                    } label: { LabeledContent(id, value: enabled ? L("on") : L("off")) }
                }
            } footer: { Text(L("m6_boot_note")) }
            .disabled(startup != nil)
        }
        .remoteList()
        .navigationTitle(L("m6_boot"))
        .toolbar { Button(L("fs_refresh"), systemImage: "arrow.clockwise") { Task { await loadBoot() } }.disabled(startup != nil) }
        .task(id: device.recovery) { await loadBoot() }
        .onDisappear { startup?.cancel(); startup = nil }
        .alert(ip, isPresented: $confirming, presenting: pending) { change in
            Button(L("dialog_cancel"), role: .cancel) {}
            Button(L("dialog_ok")) { Task { await loadBoot(change: change) } }
        } message: { change in
            Text(verbatim: L("m6_boot") + " → " + (change.1 ? L("on") : L("off")) + "\n" + change.0 + "\n" + L("m6_boot_note"))
        }
    }

    private func loadBoot(change: (String, Bool)? = nil) async {
        guard startup == nil else { return }
        let adb = DirectADB(ip: ip)
        startup = adb; bootStatus = L("tb_working")
        defer { adb.cancel() }
        do {
            let list: [String: Bool]
            if let change { list = try await adb.setStartup(change.0, enable: change.1) }
            else { list = try await adb.startup() }
            guard startup === adb else { return }
            boot = list; bootStatus = String(list.count)
        } catch {
            guard startup === adb else { return }
            boot = [:]; bootStatus = L("m6_failed")
        }
        startup = nil
    }
}

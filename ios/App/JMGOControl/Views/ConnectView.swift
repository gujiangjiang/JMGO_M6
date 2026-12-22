import SwiftUI
import Network
import JmgoRemoteCore

struct ConnectView: View {
    @EnvironmentObject private var device: RemoteDeviceModel
    @EnvironmentObject private var settings: SettingsStore
    @Environment(\.dismiss) private var dismiss
    @State private var found: [RemoteSession] = []
    @State private var manual = ""
    @State private var scanID = UUID()
    @State private var scanning = true
    @State private var pending: RemoteSession?
    @State private var failed = false

    var body: some View {
        NavigationStack {
            List {
                if let pending {
                    HStack { ProgressView(); Text("正在连接 \(pending.displayName)…") }
                } else if failed {
                    Text("连接失败，请确认投影仪已开机并连接到同一 Wi-Fi。可重试或输入其他 IP。")
                        .foregroundStyle(.red).font(.subheadline)
                }
                Section {
                    if device.hasDevice { row(device.session, recent: true) }
                    ForEach(found, id: \.ip) { row($0, recent: false) }
                    if scanning {
                        HStack { ProgressView(); Text("正在搜索同一 Wi-Fi 下的投影仪…") }
                    } else if found.isEmpty {
                        Text("未发现其他设备，请检查本地网络权限或手动连接。")
                    }
                } header: {
                    HStack {
                        Text("选择投影仪")
                        Spacer()
                        Button("重新搜索") { failed = false; scanID = UUID() }
                    }
                }
                Section("手动连接") {
                    HStack {
                        TextField("投影仪 IP 地址", text: $manual)
                            .keyboardType(.numbersAndPunctuation).autocorrectionDisabled()
                        Button("连接") { pending = RemoteSession(ip: address, name: address) }
                            .buttonStyle(.glass).disabled(IPv4Address(address) == nil)
                    }
                }
            }
            .disabled(pending != nil)
            .navigationTitle("连接设备").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } } }
        }
        .task(id: scanID) { await scan() }
        .task(id: pending?.ip) {
            guard let target = pending else { return }
            if await device.select(target, settings: settings) { dismiss() }
            else if !Task.isCancelled { failed = true; pending = nil }
        }
    }

    private var address: String { manual.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func row(_ target: RemoteSession, recent: Bool) -> some View {
        Button { pending = target } label: {
            HStack {
                Image(systemName: "videoprojector")
                VStack(alignment: .leading) {
                    Text(target.displayName).font(.headline)
                    if target.displayName != target.ip { Text(target.ip).font(.caption) }
                }
                Spacer()
                if recent { Text(device.connected ? "已连接" : "上次设备").font(.caption) }
                Image(systemName: "chevron.right").font(.caption)
            }
        }
    }

    private func scan() async {
        let id = scanID
        scanning = true
        found.removeAll()
        let discovery = RemoteDiscovery()
        discovery.onDevice = { item in
            Task { @MainActor in
                guard scanID == id, scanning, item.ip != device.ip else { return }
                found.append(RemoteSession(ip: item.ip, name: item.model))
            }
        }
        discovery.start()
        defer { discovery.stop() }
        try? await Task.sleep(for: .seconds(9))
        if !Task.isCancelled { scanning = false }
    }
}

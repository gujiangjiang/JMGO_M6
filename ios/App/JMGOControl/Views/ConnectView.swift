import SwiftUI
import Network
import UIKit
import dnssd
import JmgoRemoteCore

struct ConnectView: View {
    @EnvironmentObject private var device: RemoteDeviceModel
    @EnvironmentObject private var settings: SettingsStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @State private var policyDenied = false
    @State private var broadcastError: Int32?
    @State private var found: [RemoteSession] = []
    @State private var manual = ""
    @State private var scanID = UUID()
    @State private var scanning = false
    @State private var searched = false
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
                Section("已保存的投影仪") {
                    if device.saved.isEmpty { Text("暂无已保存的设备").foregroundStyle(.secondary) }
                    ForEach(device.saved, id: \.ip) { item in
                        row(item, recent: item.ip == device.ip)
                            .swipeActions {
                                Button("删除", role: .destructive) {
                                    device.forget(item, settings: settings)
                                    if device.saved.isEmpty { scanID = UUID() }
                                }
                            }
                    }
                }
                Section("自动搜索") {
                    Button(searched ? "重新搜索" : "开始搜索") { failed = false; searched = true; scanID = UUID() }
                        .disabled(scanning)
                    ForEach(found, id: \.ip) { row($0, recent: false) }
                    if policyDenied {
                        Text("本地网络访问受限。请在设置中允许“坚果遥控”访问本地网络。")
                    } else if scanning {
                        HStack { ProgressView(); Text("正在搜索同一 Wi-Fi 下的投影仪…") }
                    } else if found.isEmpty, let broadcastError {
                        Text("无法发送设备发现广播（错误 \(broadcastError)）。请检查 Wi-Fi 和本地网络权限。若签名不支持广播，请手动输入投影仪 IP。")
                    } else if searched && found.isEmpty {
                        Text("未发现其他设备。请确认连接到同一 Wi-Fi，或手动输入投影仪 IP。")
                    }
                    if policyDenied || (searched && !scanning && found.isEmpty) {
                        Text("若应用设置中没有权限开关，请查看“设置 → 隐私与安全性 → 本地网络”。若列表中没有坚果遥控，请连接 Wi-Fi 后重新搜索，或输入投影仪 IP 连接。")
                            .font(.footnote).foregroundStyle(.secondary)
                        Button("前往设置") {
                            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                        }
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
        .onChange(of: scenePhase) { _, phase in
            if phase == .active && pending == nil && device.saved.isEmpty { scanID = UUID() }
        }
        .task(id: scanID) {
            if scenePhase == .active && (device.saved.isEmpty || searched) { await scan() }
        }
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
                Text(target.label).font(.subheadline.weight(.medium))
                Spacer()
                if recent { Text(device.connected ? "已连接" : "上次设备").font(.caption) }
                Image(systemName: "chevron.right").font(.caption)
            }
        }
    }

    private func scan() async {
        let id = scanID
        searched = true
        scanning = true
        policyDenied = false
        broadcastError = nil
        found.removeAll()
        requestLocalNetworkAccess()
        // 指定服务的 Bonjour 浏览可触发本地网络授权，不依赖原始 UDP 广播能力。
        // M6 仍通过专有的 9101 应答识别，不能把 browser.ready 当作授权成功。
        let browser = NWBrowser(for: .bonjour(type: "_anymote._tcp", domain: "local."), using: .tcp)
        browser.stateUpdateHandler = { state in
            Task { @MainActor in
                guard scanID == id, scanning else { return }
                switch state {
                case .waiting(.dns(let code)), .failed(.dns(let code)):
                    policyDenied = code == kDNSServiceErr_PolicyDenied
                case .ready: policyDenied = false
                default: break
                }
            }
        }
        browser.start(queue: .main)
        defer { browser.cancel() }
        let discovery = RemoteDiscovery()
        discovery.onBroadcastError = { error in
            Task { @MainActor in
                guard scanID == id, scanning else { return }
                broadcastError = error
            }
        }
        discovery.onDevice = { item in
            Task { @MainActor in
                guard scanID == id, scanning else { return }
                let result = RemoteSession(ip: item.ip, name: item.model, sn: item.sn)
                if let old = device.saved.first(where: { $0.ip == item.ip }),
                   old.sn.isEmpty || result.sn.isEmpty || old.sn == result.sn { return }
                found.append(result)
            }
        }
        discovery.start()
        defer { discovery.stop() }
        try? await Task.sleep(for: .seconds(9))
        if !Task.isCancelled { scanning = false }
    }
}

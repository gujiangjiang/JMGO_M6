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
                    HStack { ProgressView(); Text(L("connect_testing", pending.displayName)) }
                } else if failed {
                    Text(L("connect_test_fail"))
                        .foregroundStyle(.red).font(.subheadline)
                }
                Section(L("saved_projectors")) {
                    if device.saved.isEmpty { Text(L("saved_empty")).foregroundStyle(.secondary) }
                    ForEach(device.saved, id: \.ip) { item in
                        row(item, recent: item.ip == device.ip)
                            .swipeActions {
                                Button(L("forget_projector"), role: .destructive) {
                                    device.forget(item, settings: settings)
                                    if device.saved.isEmpty { scanID = UUID() }
                                }
                            }
                    }
                }
                Section(L("auto_search")) {
                    Button(searched ? L("search_again") : L("search_start")) { failed = false; searched = true; scanID = UUID() }
                        .disabled(scanning)
                    ForEach(found, id: \.ip) { row($0, recent: false) }
                    if policyDenied {
                        Text(L("permission_local"))
                    } else if scanning {
                        HStack { ProgressView(); Text(L("connect_scanning")) }
                    } else if found.isEmpty, let broadcastError {
                        Text(L("broadcast_error", broadcastError))
                    } else if searched && found.isEmpty {
                        Text(L("connect_none"))
                    }
                    if policyDenied || (searched && !scanning && found.isEmpty) {
                        Text(L("permission_help"))
                            .font(.footnote).foregroundStyle(.secondary)
                        Button(L("permission_go")) {
                            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                        }
                    }
                }
                Section(L("manual_connect")) {
                    HStack {
                        TextField(L("connect_manual_hint"), text: $manual)
                            .keyboardType(.numbersAndPunctuation).autocorrectionDisabled()
                            .submitLabel(.go)
                            .onSubmit {
                                if pending == nil && IPv4Address(address) != nil {
                                    pending = RemoteSession(ip: address, name: address)
                                }
                            }
                        Button(L("connect_button")) { pending = RemoteSession(ip: address, name: address) }
                            .buttonStyle(.glass).disabled(IPv4Address(address) == nil)
                    }
                }
            }
            .disabled(pending != nil)
            .remoteList()
            .navigationTitle(L("entry_connect"))
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(L("dialog_cancel")) { dismiss() } } }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active && pending == nil && (device.saved.isEmpty || searched) { scanID = UUID() }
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
                Text(target.label).font(.body).foregroundStyle(.primary).multilineTextAlignment(.leading)
                Spacer()
                if recent { Text(device.connected ? L("pad_ready") : L("connect_last")).font(.caption) }
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary).accessibilityHidden(true)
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
                if !found.contains(where: { $0.ip == item.ip }) { found.append(result) }
            }
        }
        discovery.start()
        defer { discovery.stop() }
        try? await Task.sleep(for: .seconds(9))
        if !Task.isCancelled { scanning = false }
    }
}

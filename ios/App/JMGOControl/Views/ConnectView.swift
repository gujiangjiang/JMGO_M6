import SwiftUI

/// 连接设备：UDP 9101 自动发现 + 手动 IP 直连。
/// 对应 Android 端 `remote/connect/RemoteConnectActivity.kt`。
struct ConnectView: View {
    @EnvironmentObject private var device: RemoteDeviceModel
    @EnvironmentObject private var settings: SettingsStore
    @State private var foundDevices: [RemoteDiscovery.RemoteDevice] = []
    @State private var manualIP = ""
    @State private var isScanning = false
    @State private var discovery: RemoteDiscovery?

    var body: some View {
        ScrollView {
            VStack(spacing: Design.pad) {
                scanCard
                manualCard
                if !foundDevices.isEmpty {
                    deviceList
                }
            }
            .padding(Design.pad)
        }
        .background(BackgroundMaterial())
        .navigationTitle("连接设备")
        .onAppear(perform: startDiscovery)
        .onDisappear { discovery?.stop() }
    }

    private var scanCard: some View {
        VStack(spacing: Design.padSmall) {
            HStack {
                Text("自动发现").font(Design.headline)
                Spacer()
                Button {
                    restartDiscovery()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .disabled(isScanning)
            }
            Text(isScanning ? "正在扫描局域网投影仪…" : "点击刷新重新扫描")
                .font(Design.caption)
                .foregroundStyle(.secondary)
        }
        .padding(Design.pad)
        .glassCard()
    }

    private var manualCard: some View {
        VStack(spacing: Design.padSmall) {
            Text("手动连接").font(Design.headline).frame(maxWidth: .infinity, alignment: .leading)
            HStack {
                TextField("192.168.x.x", text: $manualIP)
                    .keyboardType(.numbersAndPunctuation)
                    .textInputAutocapitalization(.never)
                    .font(Design.body)
                Button("连接") { manualConnect() }
                    .buttonStyle(.borderedProminent)
                    .disabled(!isValidIP(manualIP))
            }
        }
        .padding(Design.pad)
        .glassCard()
    }

    private var deviceList: some View {
        VStack(spacing: Design.padSmall) {
            ForEach(foundDevices, id: \.ip) { dev in
                Button {
                    connect(dev)
                } label: {
                    HStack(spacing: Design.pad) {
                        GlassIcon(systemName: "tv")
                        VStack(alignment: .leading, spacing: 2) {
                            Text(dev.model.isEmpty ? dev.ip : dev.model).font(Design.body)
                            Text(dev.ip).font(Design.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                    }
                    .padding(Design.pad)
                    .glassCard()
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func startDiscovery() {
        discovery?.stop()
        isScanning = true
        foundDevices.removeAll()
        let d = RemoteDiscovery()
        d.onDevice = { dev in
            Task { @MainActor in
                if !foundDevices.contains(where: { $0.ip == dev.ip }) {
                    foundDevices.append(dev)
                }
            }
        }
        discovery = d
        d.start()
    }

    private func restartDiscovery() {
        startDiscovery()
    }

    private func manualConnect() {
        let ip = manualIP.trimmingCharacters(in: .whitespaces)
        guard isValidIP(ip) else { return }
        connect(RemoteDiscovery.RemoteDevice(ip: ip, model: ip, mac: "", sn: ""))
    }

    /// 连通性测试通过后保存设备并切回主界面。
    private func connect(_ dev: RemoteDiscovery.RemoteDevice) {
        let name = dev.model.isEmpty ? dev.ip : dev.model
        AnymoteClient.test(ip: dev.ip) { ok in
            Task { @MainActor in
                if ok {
                    device.ip = dev.ip
                    device.name = name
                    device.save(to: settings)
                    device.deviceReachable = true
                }
                // 简单提示；此处也可用 alert 呈现失败
            }
        }
    }

    private func isValidIP(_ ip: String) -> Bool {
        if ip.isEmpty || ip.count > 15 { return false }
        let parts = ip.split(separator: ".")
        guard parts.count == 4 else { return false }
        return parts.allSatisfy { p in
            guard let v = Int(p), p.count <= 3 else { return false }
            return v >= 0 && v <= 255
        }
    }
}

import SwiftUI
import JmgoRemoteCore
import UniformTypeIdentifiers
import UIKit

/// 工具箱：光机亮度 / 截屏 / 推送安装 / 重置安装限制。
/// 对应 Android 端 `remote/toolbox/RemoteToolboxActivity.kt`（经远程 Agent HTTP 9399）。
struct ToolboxView: View {
    @EnvironmentObject private var device: RemoteDeviceModel
    @EnvironmentObject private var settings: SettingsStore
    @State private var maxBright = 100
    @State private var floorBright = 8
    @State private var brightness: Double = 8
    @State private var statusText = "截图使用 ADB 直连"
    @State private var assistantReady = false
    @State private var connecting = false
    @State private var showPinInput = false
    @State private var showFilePicker = false
    @State private var showResetConfirmation = false
    private static let luminance: CommandCode? = {
        let codes = CommandCodes()
        guard let url = Bundle.main.url(forResource: "commands", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              (try? codes.load(jsonData: data)) != nil else { return nil }
        return codes.commands["LUMINANCE"]
    }()

    private var client: AgentClient {
        device.session.client(pin: settings.agentClientPin)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: Design.pad) {
                statusHeader
                actionCard(title: "截图 · ADB", icon: "camera", action: doScreenshot)
                if assistantReady {
                    if let command = Self.luminance {
                        brightnessCard(command)
                    } else {
                        Text("缺少亮度命令配置，请检查应用资源 commands.json。")
                    }
                } else {
                    Button("连接远程助手", action: refreshInfo).buttonStyle(.glass).disabled(connecting)
                    Text("光机亮度、应用推送和安装限制重置需要远程助手。")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                if assistantReady { actionGrid }
            }
            .padding(Design.pad)
        }
        .background(BackgroundMaterial())
        .navigationTitle("工具箱")
        .toolbar(.hidden, for: .tabBar)
        .confirmationDialog("重置安装限制将清除投影仪的安装器数据。", isPresented: $showResetConfirmation, titleVisibility: .visible) {
            Button("确认重置", role: .destructive) { confirmPkgReset() }
        }
        .sheet(isPresented: $showPinInput) {
            PinInputSheet() { pin in
                settings.agentClientPin = pin
                refreshInfo()
            }
        }
        .sheet(isPresented: $showFilePicker) {
            FilePicker { name, data in
                install(name: name, data: data)
            }
        }
    }

    private var statusHeader: some View {
        VStack(spacing: 4) {
            Text(device.name).font(Design.headline)
            Text(statusText).font(Design.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private func brightnessCard(_ command: CommandCode) -> some View {
        VStack(spacing: Design.padSmall) {
            HStack {
                Text("光机亮度").font(Design.headline)
                Spacer()
                Text("\(Int(brightness))").font(Design.headline).foregroundStyle(Design.accent)
            }
            Slider(value: $brightness, in: Double(floorBright)...Double(maxBright), step: 1) { editing in
                if !editing { setBrightness(Int(brightness), command: command) }
            }
            .tint(Design.accent)
        }
        .padding(Design.pad)
        .glassCard()
    }

    private var actionGrid: some View {
        let items: [(String, String, Action)] = [
            ("推送安装", "square.and.arrow.up", .install),
            ("重置安装限制", "arrow.counterclockwise", .pkgReset),
        ]
        return LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: Design.pad) {
            ForEach(items, id: \.1) { item in
                actionCard(title: item.0, icon: item.1) { run(item.2) }
            }
        }
    }

    private func actionCard(title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: icon).font(.system(size: 26))
                Text(title).font(Design.caption).multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, Design.pad)
            .glassCard(cornerRadius: Design.buttonCorner)
        }
        .buttonStyle(.plain)
    }

    private enum Action { case install, pkgReset }

    private func run(_ action: Action) {
        switch action {
        case .install: showFilePicker = true
        case .pkgReset: showResetConfirmation = true
        }
    }

    // MARK: 网络

    private func refreshInfo() {
        guard !settings.agentClientPin.isEmpty else { showPinInput = true; return }
        connecting = true
        statusText = "连接中…"
        client.get("/info") { info in
            Task { @MainActor in
                connecting = false
                if info.code == 403 {
                    statusText = "需要 PIN"
                    showPinInput = true
                    return
                }
                guard info.ok, let j = info.json() else { statusText = "获取失败"; return }
                maxBright = max(1, j["brightnessMax"] as? Int ?? 100)
                floorBright = min(maxBright / 2, j["brightnessFloor"] as? Int ?? 8)
                let cur = j["brightness"] as? Int ?? floorBright
                brightness = Double(cur)
                assistantReady = true
                statusText = "就绪"
            }
        }
    }

    private func setBrightness(_ v: Int, command: CommandCode) {
        client.get("/settings/set?service=\(command.service)&cmd=\(command.code)&value=\(v)") { r in
            Task { @MainActor in
                statusText = r.ok ? "亮度已设为 \(v)" : (r.error ?? "设置失败")
            }
        }
    }

    private func doScreenshot() {
        statusText = "正在截屏…"
        Task {
            let adb = DirectADB(ip: device.ip)
            defer { adb.cancel() }
            guard let bytes = try? await adb.screenshot(), let image = UIImage(data: bytes) else {
                statusText = "截图失败，请检查网络调试和授权"
                return
            }
            UIImageWriteToSavedPhotosAlbum(image, nil, nil, nil)
            statusText = "已提交截图到相册"
        }
    }

    private func install(name: String, data: Data) {
        statusText = "正在安装 \(name)…"
        let enc = name.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "push.apk"
        client.post("/install?name=\(enc)", body: data, timeout: 300) { r in
            Task { @MainActor in
                let ok = r.json()?["ok"] as? Bool ?? false
                statusText = ok ? "安装完成" : (r.json()?["message"] as? String ?? r.error ?? "安装失败")
            }
        }
    }

    private func confirmPkgReset() {
        client.post("/pkgreset", body: Data(), timeout: 30) { r in
            Task { @MainActor in
                let ok = r.json()?["ok"] as? Bool ?? false
                statusText = ok ? "安装限制已重置" : (r.json()?["message"] as? String ?? r.error ?? "重置失败")
            }
        }
    }
}

/// 文件选取（推送安装 APK）。
struct FilePicker: UIViewControllerRepresentable {
    let onPick: (String, Data) -> Void

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.item])
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onPick) }

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onPick: (String, Data) -> Void
        init(_ onPick: @escaping (String, Data) -> Void) { self.onPick = onPick }
        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            guard let url = urls.first, let data = try? Data(contentsOf: url) else { return }
            onPick(url.lastPathComponent, data)
        }
    }
}

/// PIN 输入弹窗。
struct PinInputSheet: View {
    let onConfirm: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var pin = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    Image(systemName: "lock.fill").font(.title2)
                    Text("输入远程助手 PIN").font(.title2.bold())
                    HStack(spacing: 16) {
                        ForEach(0..<6, id: \.self) { index in
                            Circle().fill(index < pin.count ? Color.primary : Color.clear)
                                .overlay(Circle().stroke(lineWidth: 1.5)).frame(width: 14, height: 14)
                        }
                    }.accessibilityElement(children: .ignore).accessibilityLabel("已输入 \(pin.count) 位，共 6 位")
                    Text("在投影仪的“应用设置 → 远程助手服务”中查看 6 位 PIN。")
                        .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3), spacing: 12) {
                        ForEach([1,2,3,4,5,6,7,8,9,-1,0,-2], id: \.self) { key in
                            Button {
                                if key == -1 { dismiss() }
                                else if key == -2 { if !pin.isEmpty { pin.removeLast() } }
                                else if pin.count < 6 {
                                    pin += String(key)
                                    if pin.count == 6 { dismiss(); onConfirm(pin) }
                                }
                            } label: {
                                Group {
                                    if key == -1 { Text("取消").font(.body) }
                                    else if key == -2 { Image(systemName: "delete.left").accessibilityLabel("退格") }
                                    else { Text(String(key)).font(.system(size: 30, design: .rounded)) }
                                }.frame(width: 68, height: 68).contentShape(Circle())
                            }.buttonStyle(.plain).glassEffect(.regular.interactive(), in: .circle)
                        }
                    }.frame(maxWidth: 300)
                }.padding(24).frame(maxWidth: .infinity)
            }.defaultScrollAnchor(.center, for: .alignment).background(BackgroundMaterial())
        }
    }
}

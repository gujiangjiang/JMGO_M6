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
    @State private var statusText = "连接中…"
    @State private var pinAsked = false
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
                if let command = Self.luminance {
                    brightnessCard(command)
                } else {
                    Text("缺少亮度命令配置，请检查应用资源 commands.json。")
                }
                actionGrid
            }
            .padding(Design.pad)
        }
        .background(BackgroundMaterial())
        .navigationTitle("工具箱")
        .toolbar(.hidden, for: .tabBar)
        .onAppear(perform: refreshInfo)
        .confirmationDialog("重置安装限制将清除投影仪的安装器数据。", isPresented: $showResetConfirmation, titleVisibility: .visible) {
            Button("确认重置", role: .destructive) { confirmPkgReset() }
        }
        .sheet(isPresented: $showPinInput) {
            PinInputSheet(initial: settings.agentClientPin) { pin in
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
            ("截屏", "photo", .screenshot),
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

    private enum Action { case screenshot, install, pkgReset }

    private func run(_ action: Action) {
        switch action {
        case .screenshot: doScreenshot()
        case .install: showFilePicker = true
        case .pkgReset: showResetConfirmation = true
        }
    }

    // MARK: 网络

    private func refreshInfo() {
        statusText = "连接中…"
        client.get("/info") { info in
            Task { @MainActor in
                if info.code == 403 {
                    statusText = "需要 PIN"
                    if !pinAsked { pinAsked = true; showPinInput = true }
                    return
                }
                guard let j = info.json() else { statusText = "获取失败"; return }
                maxBright = max(1, j["brightnessMax"] as? Int ?? 100)
                floorBright = min(maxBright / 2, j["brightnessFloor"] as? Int ?? 8)
                let cur = j["brightness"] as? Int ?? floorBright
                brightness = Double(cur)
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
        client.get("/screenshot", timeout: 20) { r in
            Task { @MainActor in
                guard r.ok, !r.body.isEmpty else { statusText = r.error ?? "截屏失败"; return }
                if let img = UIImage(data: r.body) {
                    UIImageWriteToSavedPhotosAlbum(img, nil, nil, nil)
                    statusText = "截屏已保存到相册"
                } else {
                    statusText = "截屏解码失败"
                }
            }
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
    let initial: String
    let onConfirm: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var pin = ""

    var body: some View {
        NavigationStack {
            VStack(spacing: Design.pad) {
                SecureField("6 位 PIN", text: $pin)
                    .keyboardType(.numberPad)
                    .font(.system(.title2, design: .rounded))
                    .padding(.horizontal, Design.pad)
                Spacer()
            }
            .padding(.top, Design.pad)
            .navigationTitle("输入 PIN")
            .onAppear { pin = initial }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("确定") {
                        onConfirm(pin.trimmingCharacters(in: .whitespaces))
                        dismiss()
                    }
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
        }
    }
}

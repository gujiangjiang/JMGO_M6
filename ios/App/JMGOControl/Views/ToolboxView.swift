import SwiftUI
import JmgoRemoteCore
import UniformTypeIdentifiers
import UIKit

struct ToolboxView: View {
    @EnvironmentObject private var device: RemoteDeviceModel
    @State private var statusText = ""

    var body: some View {
        List {
            Section {
                Button(action: doScreenshot) { Label(L("tb_screenshot"), systemImage: "camera") }
                    .disabled(statusText == L("tb_shot_working"))
                if !statusText.isEmpty { Text(statusText).foregroundStyle(.secondary) }
                NavigationLink { RemoteFilesView(ip: device.ip) } label: {
                    Label(L("tb_files"), systemImage: "folder")
                }
                NavigationLink { AdbLogsView(ip: device.ip) } label: {
                    Label(L("adb_logs"), systemImage: "text.alignleft")
                }
                NavigationLink { AdbAppsView(ip: device.ip) } label: {
                    Label(L("adb_apps"), systemImage: "square.grid.2x2")
                }
            } header: { Text(device.name) } footer: { Text(L("adb_guide")) }
        }
        .navigationTitle(L("entry_toolbox"))
    }

    private func doScreenshot() {
        statusText = L("tb_shot_working")
        Task {
            let adb = DirectADB(ip: device.ip)
            defer { adb.cancel() }
            guard let bytes = try? await adb.screenshot() else {
                statusText = L("shot_error")
                return
            }
            statusText = await ScreenshotAlbum.save(bytes)
        }
    }

}

struct AdvancedSettingsView: View {
    @EnvironmentObject private var device: RemoteDeviceModel
    @EnvironmentObject private var settings: SettingsStore
    @State private var maxBright = 100
    @State private var floorBright = 8
    @State private var brightness: Double = 8
    @State private var statusText = ""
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
                if assistantReady {
                    if let command = Self.luminance {
                        brightnessCard(command)
                    } else {
                        Text(L("missing_command"))
                    }
                } else {
                    Text(L("advanced_guide")).lineSpacing(6).padding().glassCard()
                    Button(L("assistant_connect"), action: refreshInfo).buttonStyle(.glass).disabled(connecting)
                }
                if assistantReady {
                    actionGrid
                }
            }
            .padding(Design.pad)
        }
        .background(BackgroundMaterial())
        .navigationTitle(L("advanced_settings"))
        .toolbar(.hidden, for: .tabBar)
        .confirmationDialog(L("tb_pkgreset_msg"), isPresented: $showResetConfirmation, titleVisibility: .visible) {
            Button(L("confirm_reset"), role: .destructive) { confirmPkgReset() }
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
                Text(L("tb_brightness")).font(Design.headline)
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
            (L("tb_install"), "square.and.arrow.up", .install),
            (L("tb_pkgreset"), "arrow.counterclockwise", .pkgReset),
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
        statusText = L("tb_connecting")
        client.get("/info") { info in
            Task { @MainActor in
                connecting = false
                if info.code == 403 {
                    statusText = L("tb_need_pin")
                    showPinInput = true
                    return
                }
                guard info.ok, let j = info.json() else { statusText = L("read_error"); return }
                maxBright = max(1, j["brightnessMax"] as? Int ?? 100)
                floorBright = min(maxBright / 2, j["brightnessFloor"] as? Int ?? 8)
                let cur = j["brightness"] as? Int ?? floorBright
                brightness = Double(cur)
                assistantReady = true
                statusText = L("tb_ready")
            }
        }
    }

    private func setBrightness(_ v: Int, command: CommandCode) {
        client.get("/settings/set?service=\(command.service)&cmd=\(command.code)&value=\(v)") { r in
            Task { @MainActor in
                statusText = r.ok ? L("tb_brightness_set", v) : (r.error ?? L("set_error"))
            }
        }
    }

    private func install(name: String, data: Data) {
        statusText = L("install_active", name)
        let enc = name.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "push.apk"
        client.post("/install?name=\(enc)", body: data, timeout: 300) { r in
            Task { @MainActor in
                let ok = r.json()?["ok"] as? Bool ?? false
                statusText = ok ? L("install_done") : (r.json()?["message"] as? String ?? r.error ?? L("install_error"))
            }
        }
    }

    private func confirmPkgReset() {
        client.post("/pkgreset", body: Data(), timeout: 30) { r in
            Task { @MainActor in
                let ok = r.json()?["ok"] as? Bool ?? false
                statusText = ok ? L("reset_done") : (r.json()?["message"] as? String ?? r.error ?? L("reset_error"))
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
                    Text(L("tb_pin_title")).font(.title2.bold())
                    HStack(spacing: 16) {
                        ForEach(0..<6, id: \.self) { index in
                            Circle().fill(index < pin.count ? Color.primary : Color.clear)
                                .overlay(Circle().stroke(lineWidth: 1.5)).frame(width: 14, height: 14)
                        }
                    }.accessibilityElement(children: .ignore).accessibilityLabel(L("pin_count", pin.count))
                    Text(L("tb_pin_msg"))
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
                                    if key == -1 { Text(L("dialog_cancel")).font(.body) }
                                    else if key == -2 { Image(systemName: "delete.left").accessibilityLabel(L("pin_back")) }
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

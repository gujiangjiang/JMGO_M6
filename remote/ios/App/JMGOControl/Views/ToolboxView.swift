import SwiftUI
import JmgoRemoteCore
import UIKit

struct ToolboxView: View {
    @EnvironmentObject private var device: RemoteDeviceModel
    @State private var statusText = ""
    @State private var resetConfirm = false
    @State private var working = false

    var body: some View {
        List {
            Section {
                NavigationLink { ProjectorSettingsView(ip: device.ip) } label: {
                    Label(L("m6_controls"), systemImage: "slider.horizontal.3")
                }
                Button(action: doScreenshot) { Label(L("tb_screenshot"), systemImage: "camera") }
                    .disabled(working)
                if working { ProgressView(statusText) }
                else if !statusText.isEmpty { Text(statusText).foregroundStyle(.secondary) }
                NavigationLink { RemoteFilesView(ip: device.ip) } label: {
                    Label(L("tb_files"), systemImage: "folder")
                }
                NavigationLink { AdbLogsView(ip: device.ip) } label: {
                    Label(L("adb_logs"), systemImage: "text.alignleft")
                }
                NavigationLink { AdbAppsView(ip: device.ip) } label: {
                    Label(L("adb_apps"), systemImage: "square.grid.2x2")
                }
                Button(L("tb_pkgreset"), systemImage: "arrow.counterclockwise") { resetConfirm = true }
                    .disabled(working)
            } header: { Text(device.name) } footer: { Text(L("adb_guide")) }
        }
        .remoteList()
        .navigationTitle(L("entry_toolbox"))
        .confirmationDialog(device.ip + "\n" + L("tb_pkgreset_msg"), isPresented: $resetConfirm, titleVisibility: .visible) {
            Button(L("dialog_cancel"), role: .cancel) {}
            Button(L("tb_pkgreset"), role: .destructive) {
                working = true; statusText = L("tb_working")
                Task {
                    defer { working = false }
                    let adb = DirectADB(ip: device.ip)
                    defer { adb.cancel() }
                    do { try await adb.resetInstaller(); statusText = L("adb_done") }
                    catch { statusText = L("adb_error") }
                }
            }
        }
    }

    private func doScreenshot() {
        working = true; statusText = L("tb_shot_working")
        Task {
            defer { working = false }
            // 优先用全局预览帧（遥控页播放时共享）；无帧时回退 ADB screencap。
            if let frame = LivePicture.freshFrame(for: device.ip),
               let png = await ScreenshotAlbum.png(frame) {
                statusText = await ScreenshotAlbum.save(png)
                return
            }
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
    @State private var statusText = ""
    @State private var assistantReady = false
    @State private var displayPages = false
    @State private var controls: [String: DisplayControl] = [:]

    private struct DisplayControl {
        let current: Int
        let values: [Int]
        let labels: [String]

        init?(_ id: String, _ data: [String: Any]) {
            guard let current = data["current"] as? Int, let values = data["values"] as? [Int], values.contains(current) else { return nil }
            self.current = current
            self.values = values
            switch id {
            case "input_source", "boot_source": labels = L("m6_sources").components(separatedBy: "|")
            case "luminance": labels = L("m6_lamp_modes").components(separatedBy: "|")
            case "proj_mode": labels = L("panel_modes").components(separatedBy: "|")
            case "trap_auto": labels = [L("off"), L("on")]
            case "aspect": labels = ["16:10", "16:9", "4:3"]
            default: labels = values.map { String($0) }
            }
            guard labels.count == values.count else { return nil }
        }
    }
    @State private var connecting = false
    @State private var showPinInput = false

    private var client: AgentClient {
        device.session.client(pin: settings.agentClientPin)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: Design.pad) {
                statusHeader
                if assistantReady {
                    Text(controls.isEmpty ? L("m6_agent_note") : L("panel_confirm")).font(.footnote).foregroundStyle(.secondary)
                    if displayPages {
                        VStack(spacing: 8) {
                            Label(L("panel_image"), systemImage: "rectangle.inset.filled").font(.headline)
                            page("image&focus=luminance", L("tb_brightness"))
                            page("image&focus=aspect", L("panel_aspect"))
                            page("image&focus=digital_zoom", L("panel_zoom"))
                            page("image&focus=trap_auto", L("panel_auto"))
                            page("image&focus=trap_hand", L("panel_manual"))
                            page("image&focus=proj_mode", L("panel_projection"))
                        }.padding().glassCard()
                        VStack(spacing: 8) {
                            Label(L("panel_signal"), systemImage: "tv").font(.headline)
                            page("signal&focus=input_source", L("panel_current"))
                            page("signal&focus=boot_source", L("m6_source"))
                        }.padding().glassCard()
                    }
                    page("general", L("m6_general"))
                    page("advanced", L("m6_picture"))
                    page("bluetooth", L("sys_bluetooth"))
                    page("power", L("sys_power"))
                    page("clean", L("sys_clean"))
                    page("device", L("sys_about"))
                } else {
                    Text(L("advanced_guide")).lineSpacing(6).padding().glassCard()
                    Button(L("assistant_connect"), action: refreshInfo).buttonStyle(.glass).disabled(connecting)
                }
            }
            .frame(maxWidth: 520)
            .padding(Design.pad)
        }
        .navigationBarTitleDisplayMode(.inline)
        .background(BackgroundMaterial())
        .navigationTitle(L("advanced_settings"))
        .toolbar {
            if assistantReady {
                Button(L("fs_refresh"), systemImage: "arrow.clockwise", action: refreshInfo).disabled(connecting)
            }
        }
        .toolbar(.hidden, for: .tabBar)
        .sheet(isPresented: $showPinInput) {
            PinInputSheet { pin in
                settings.agentClientPin = pin
                refreshInfo()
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

    private func sendPage(_ key: String) {
            connecting = true; statusText = L("tb_working")
            client.post("/settings/open?page=\(key)", body: Data(), timeout: 10) { result in
                Task { @MainActor in
                    connecting = false
                    let success = key.contains("&value=") ? L("panel_confirm") : L("adb_done")
                    statusText = result.ok && result.json()?["ok"] as? Bool == true ? success : L("m6_failed")
                    if result.code == 403 { assistantReady = false; showPinInput = true }
                }
            }
    }

    @ViewBuilder private func page(_ key: String, _ title: String) -> some View {
        if let id = key.components(separatedBy: "&focus=").last, let control = controls[id],
           let index = control.values.firstIndex(of: control.current) {
            Menu {
                ForEach(control.values.indices, id: \.self) { i in
                    Button(control.labels[i]) { sendPage("\(key)&value=\(control.values[i])") }.disabled(i == index)
                }
            } label: {
                LabeledContent(title, value: control.labels[index]).frame(minHeight: 44)
            }.disabled(connecting)
        } else {
            Button { sendPage(key) } label: {
                HStack {
                    Text(title).multilineTextAlignment(.leading)
                    Spacer()
                    Image(systemName: "arrow.up.right").accessibilityHidden(true)
                }.padding(.horizontal, 8).frame(minHeight: 44)
            }.buttonStyle(.glass).disabled(connecting)
        }
    }

    // MARK: 网络

    private func refreshInfo() {
        guard !settings.agentClientPin.isEmpty else { showPinInput = true; return }
        assistantReady = false
        controls = [:]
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
                guard j["settingsPages"] as? Bool == true else { statusText = L("m6_agent_note"); return }
                displayPages = j["displayPages"] as? Bool == true
                controls = [:]
                if let data = j["displayControls"] as? [String: [String: Any]] {
                    for (id, item) in data { controls[id] = DisplayControl(id, item) }
                }
                assistantReady = true
                statusText = L("tb_ready")
            }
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
                    Image(systemName: "lock.fill").font(.title2).foregroundStyle(Design.accent).accessibilityHidden(true)
                    Text(L("tb_pin_title")).font(.title2.bold()).multilineTextAlignment(.center)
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
                                    if key == -1 { Image(systemName: "xmark").accessibilityLabel(L("dialog_cancel")) }
                                    else if key == -2 { Image(systemName: "delete.left").accessibilityLabel(L("pin_back")) }
                                    else { Text(String(key)).font(.system(size: 30, design: .rounded)) }
                                }.frame(width: 68, height: 68).contentShape(Circle())
                            }.buttonStyle(.plain).glassEffect(.regular.interactive(), in: .circle)
                            .disabled(key == -2 && pin.isEmpty)
                        }
                    }.frame(maxWidth: 300)
                }.padding(Design.pad).frame(maxWidth: .infinity)
            }.defaultScrollAnchor(.center, for: .alignment).background(BackgroundMaterial())
        }
        .presentationDragIndicator(.visible)
    }
}

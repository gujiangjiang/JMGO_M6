import SwiftUI
import JmgoRemoteCore
import UIKit

/// 遥控面板：触控板（滑动方向 + 点击确定）+ 玻璃功能键组。
/// 对应 Android 端 `remote/pad/RemotePadActivity.kt`。
struct RemotePadView: View {
    @Binding var picker: Bool
    @State private var heldCode: Int?
    @State private var renewal: Task<Void, Never>?
    @State private var ready = false
    @State private var model = ""
    @State private var toolbox = false
    @State private var advanced = false
    @State private var status = false
    @State private var expanded = false
    @EnvironmentObject private var device: RemoteDeviceModel
    @State private var client: AnymoteClient?
    @State private var connState = L("tb_connecting")
    @State private var focusSupported = true
    @State private var showTextInput = false

    /// 当前应用版本号（底部信息用）。
    private var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"
    }

    @AppStorage("padMode") private var mode = 0
    @State private var lastDelta = CGSize.zero
    @State private var moved = false
    @State private var lastMove = Date.distantPast
    @Environment(\.verticalSizeClass) private var verticalSize
    @Environment(\.scenePhase) private var phase

    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                VStack(spacing: 12) {
                    let width = min(720, max(0, geometry.size.width - 24))
                    ScreenPreview(model: model.isEmpty ? device.name : model, state: connState,
                                  expanded: $expanded, sendKey: sendKey, press: press)
                        .frame(width: expanded ? geometry.size.width : width,
                               height: expanded ? geometry.size.height : width * 9 / 16)
                        .clipShape(RoundedRectangle(cornerRadius: expanded ? 0 : ProjectorCard.cornerRadius))
                    if !expanded {
                        if verticalSize == .compact && width >= 560 {
                            HStack(alignment: .top) { controls; keypadGrid }
                        } else {
                            controls
                            keypadGrid
                        }
                    }
                    // 底部信息：应用名 + 版本 + 作者
                    if !expanded {
                        VStack(spacing: 2) {
                            Text("\(L("app_name")) · \(appVersion)")
                            Text(L("about_author")).font(.caption2).foregroundStyle(.tertiary)
                        }
                        .font(.caption2).foregroundStyle(.tertiary)
                        .padding(.top, 4)
                    }
                }
                .frame(maxWidth: expanded ? .infinity : 720)
                .padding(expanded ? 0 : 12).frame(maxWidth: .infinity)
            }.scrollDisabled(expanded)
        }
        .background { if expanded { Color.black.ignoresSafeArea() } }
        .statusBarHidden(expanded)
        .persistentSystemOverlays(expanded ? .hidden : .automatic)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Button { picker = true } label: {
                    HStack(spacing: 5) {
                        Circle().fill(ready ? Color.green : Color.orange).frame(width: 8, height: 8)
                        VStack(spacing: 1) {
                            Text(ready ? device.name : connState).font(.subheadline.weight(.medium))
                            Text(verbatim: "\(device.ip):\(AnymoteClient.defaultPort)")
                                .font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                        }
                        .lineLimit(1).minimumScaleFactor(0.75).frame(maxWidth: 140)
                        Image(systemName: "chevron.down").font(.caption2)
                    }
                    .padding(.horizontal, 12).frame(height: 44)
                    .glassEffect(.regular.interactive(), in: .capsule).contentShape(Capsule())
                }.buttonStyle(.plain)
                    .accessibilityLabel(L("pad_access", device.name,connState))
                    .accessibilityValue(Text(verbatim: "\(device.ip):\(AnymoteClient.defaultPort)"))
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu(L("nav_section_more"), systemImage: "ellipsis") {
                    Button(L("entry_toolbox"), systemImage: "wrench.and.screwdriver") { toolbox = true }
                    Button(L("advanced_settings"), systemImage: "slider.horizontal.3") { advanced = true }
                    Button(L("remote_status"), systemImage: "chart.bar") { status = true }
                    Button(L("fs_refresh"), systemImage: "arrow.clockwise", action: connect)
                }
            }
        }
        .navigationDestination(isPresented: $advanced) { AdvancedSettingsView() }
        .navigationDestination(isPresented: $toolbox) { ToolboxView() }
        .navigationDestination(isPresented: $status) { StatusView() }
        .toolbar(expanded ? .hidden : .visible, for: .navigationBar)
        .onChange(of: mode) { _, _ in
            releaseKey()
            moved = false
            lastDelta = .zero
        }
        .onAppear { device.padVisible = true; if client == nil { connect() } }
        .onDisappear { device.padVisible = false; releaseKey(); if !showTextInput { client?.disconnect(); client = nil } }
        .onChange(of: device.link) { _, link in
            if link != .restored { releaseKey(); showTextInput = false }
            else if device.padVisible && client?.connected != true { connect() }
        }
        .onChange(of: phase) { _, next in
            if next != .active { releaseKey() }
            if next == .background { client?.disconnect(); client = nil }
            if next == .active && client == nil { connect() }
        }
        .sheet(isPresented: $showTextInput) { TextInputSheet(onSend: sendText) }
    }

    private var controls: some View {
        VStack(spacing: 10) {
            Picker(L("control_mode"), selection: $mode) {
                Text(L("pad_directions")).tag(0)
                Text(L("pad_touch")).tag(1)
                Text(L("pad_mouse")).tag(2)
            }.pickerStyle(.segmented)
            Color.clear.frame(height: 180).overlay {
                if mode == 0 { DirectionKeys(sendKey: sendKey, press: press) } else { touchpad }
            }
        }.frame(maxWidth: .infinity)
    }

    private var touchpad: some View {
        RoundedRectangle(cornerRadius: Design.corner, style: .continuous)
            .fill(.ultraThinMaterial)
            .overlay(RoundedRectangle(cornerRadius: Design.corner, style: .continuous)
                .strokeBorder(Design.outline, lineWidth: 0.6))
            .overlay(
                VStack(spacing: 4) {
                    Image(mode == 2 ? "pad_mouse" : "pad_touch").resizable().frame(width: 28, height: 28)
                    Text(mode == 2 ? L("pad_mouse_hint") : L("pad_touchpad_hint")).font(Design.caption).foregroundStyle(.secondary)
                }
            )
            .contentShape(RoundedRectangle(cornerRadius: Design.corner, style: .continuous))
            .highPriorityGesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .local)
                    .onChanged { value in
                        if max(abs(value.translation.width), abs(value.translation.height)) > 6 { moved = true }
                        if mode == 2 && moved && value.time.timeIntervalSince(lastMove) >= 0.032 { move(value) }
                    }
                    .onEnded { value in
                        if mode == 2 {
                            if moved { move(value) } else { sendKey(Anymote.mouseButton) }
                        } else { handleSwipe(from: value.startLocation, to: value.location) }
                        moved = false
                        lastDelta = .zero
                    }
            )
    }

    private func move(_ drag: DragGesture.Value) {
        let x = Int32((drag.translation.width - lastDelta.width) * 2)
        let y = Int32((drag.translation.height - lastDelta.height) * 2)
        guard x != 0 || y != 0 else { return }
        guard device.link == .restored else { return }
        client?.send(Anymote.mouseMessage(dx: x, dy: y))
        lastDelta = drag.translation
        lastMove = drag.time
    }

    private func handleSwipe(from start: CGPoint?, to end: CGPoint) {
        guard let start = start else { return }
        let threshold: CGFloat = 24
        let dx = end.x - start.x
        let dy = end.y - start.y
        if abs(dx) < threshold && abs(dy) < threshold {
            sendKey(Keycode.dpadCenter)   // 轻点 = OK
        } else if abs(dx) > abs(dy) {
            sendKey(dx > 0 ? Keycode.dpadRight : Keycode.dpadLeft)
        } else {
            sendKey(dy > 0 ? Keycode.dpadDown : Keycode.dpadUp)
        }
    }

    // MARK: 功能键组

    private var keypadGrid: some View {
        // 三行：导航 / 音量 / 功能
        VStack(spacing: Design.padSmall) {
            row([KeyDef(icon: "pad_keyboard", title: L("key_keyboard"), keycode: nil) { showTextInput = true },
                 KeyDef(icon: "pad_display", title: L("key_jmgo"), keycode: Keycode.jianguo),
                 KeyDef(icon: "pad_cube", title: L("key_onekey3d"), keycode: Keycode.onekey3d)])
            row([KeyDef(icon: "pad_focus_minus", title: L("key_focus_minus"), keycode: Keycode.focusLeft, focusKey: true),
                 KeyDef(icon: "pad_focus_plus", title: L("key_focus_plus"), keycode: Keycode.focusRight, focusKey: true),
                 KeyDef(icon: "pad_general", title: L("key_settings"), keycode: Keycode.settings),
                 KeyDef(icon: "pad_power", title: L("key_power"), keycode: Keycode.power)])
            row([KeyDef(icon: "pad_back", title: L("key_back"), keycode: Keycode.back),
                 KeyDef(icon: "pad_home", title: L("key_home"), keycode: Keycode.home),
                 KeyDef(icon: "pad_menu", title: L("key_menu"), keycode: Keycode.menu)])
            row([KeyDef(icon: "pad_vol_down", title: L("key_vol_down"), keycode: Keycode.volumeDown),
                 KeyDef(icon: "pad_mute", title: L("key_mute"), keycode: Keycode.volumeMute),
                 KeyDef(icon: "pad_vol_up", title: L("key_vol_up"), keycode: Keycode.volumeUp)])
        }
    }

    private struct KeyDef {
        let icon: String
        let title: String
        let keycode: Int?
        let focusKey: Bool
        let action: (() -> Void)?

        init(icon: String, title: String, keycode: Int?, focusKey: Bool = false, action: (() -> Void)? = nil) {
            self.icon = icon
            self.title = title
            self.keycode = keycode
            self.focusKey = focusKey
            self.action = action
        }
    }

    private func row(_ defs: [KeyDef]) -> some View {
        HStack(spacing: Design.padSmall) {
            ForEach(defs.indices, id: \.self) { i in
                if !defs[i].focusKey || focusSupported { keyButton(defs[i]) }
            }
        }
    }

    private func keyButton(_ def: KeyDef) -> some View {
        let volume = def.keycode == Keycode.volumeUp || def.keycode == Keycode.volumeDown
        return Button {
            if let action = def.action { action() }
            else if let code = def.keycode { sendKey(code) }
        } label: {
            VStack(spacing: 6) {
                Image(def.icon).resizable().frame(width: 24, height: 24)
                Text(def.title).font(Design.caption).multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .frame(minHeight: 50)
        }
        .remoteStyle(def.keycode, press: press)
        .buttonRepeatBehavior(volume ? .enabled : .disabled)
    }

    // MARK: 连接与发送

    private func releaseKey() {
        renewal?.cancel()
        renewal = nil
        if let code = heldCode { client?.sendKeyUp(code) }
        heldCode = nil
    }

    private func press(_ code: Int, _ down: Bool) {
        guard device.link == .restored else { releaseKey(); return }
        if !down {
            if heldCode == code { releaseKey() }
            return
        }
        guard let client, client.connected, phase == .active else { return }
        releaseKey()
        heldCode = code
        client.sendKeyDown(code)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        guard (Keycode.dpadUp...Keycode.dpadRight).contains(code) else { return }
        // 投影仪端自行重复，5 秒会强制抬键，持续按住时提前续按。
        renewal = Task { @MainActor in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .milliseconds(4700)) } catch { return }
                guard !Task.isCancelled, heldCode == code, client.connected, phase == .active else { return }
                client.sendKeyUp(code)
                client.sendKeyDown(code)
            }
        }
    }

    private func connect() {
        releaseKey()
        ready = false
        client?.disconnect()
        guard device.hasDevice else { connState = L("no_device"); return }
        connState = L("tb_connecting")
        focusSupported = RemoteCapabilities.isFocusSupported(model: device.name, device: nil)
        let c = AnymoteClient { L($0) }
        c.onReady = { [weak c] in Task { @MainActor in if let c, client === c { ready = true; connState = L("pad_ready") } } }
        c.onData = { [weak c] type, data in
            Task { @MainActor in
                guard let c, client === c else { return }
                if type == "volume" {
                    self.connState = L("pad_volume", data)
                } else if type == "sysconfig" {
                    self.applySysConfig(data)
                }
            }
        }
        c.onClosed = { [weak c] reason in
            Task { @MainActor in if let c, client === c { releaseKey(); ready = false; connState = reason } }
        }
        client = c
        c.connect(ip: device.ip)
    }

    private func applySysConfig(_ json: String) {
        guard let dict = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any] else { return }
        let model = dict["product_model"] as? String
        if let model, !model.isEmpty { self.model = model }
        let dev = dict["device"] as? String
        let supported = RemoteCapabilities.isFocusSupported(model: model ?? device.name, device: dev)
        if supported != focusSupported { focusSupported = supported }
    }

    private func sendKey(_ keycode: Int) {
        guard device.link == .restored, client?.connected == true, phase == .active else { return }
        releaseKey()
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        client?.sendKey(keycode)
    }

    private func sendText(_ text: String) -> Bool {
        device.link == .restored && client?.sendText(text) == true
    }
}

struct DirectionKeys: View {
    var compactSize: CGFloat? = nil
    let sendKey: (Int) -> Void
    let press: (Int, Bool) -> Void

    var body: some View {
        VStack(spacing: compactSize == nil ? 6 : 3) {
            arrow(-90, L("arrow_up"), Keycode.dpadUp)
            HStack(spacing: compactSize == nil ? 8 : 3) {
                arrow(180, L("arrow_left"), Keycode.dpadLeft)
                arrow(0, L("dialog_ok"), Keycode.dpadCenter)
                arrow(0, L("arrow_right"), Keycode.dpadRight)
            }
            arrow(90, L("arrow_down"), Keycode.dpadDown)
        }
    }

    private func arrow(_ angle: Double, _ label: String, _ key: Int) -> some View {
        Button { sendKey(key) } label: {
            Image(key == Keycode.dpadCenter ? "pad_ok" : "pad_arrow").resizable()
                .frame(width: 24, height: 24).rotationEffect(.degrees(angle))
                .frame(width: compactSize ?? 68, height: compactSize ?? 54)
                .glassEffect(.regular.interactive(), in: .capsule)
                .contentShape(Capsule())
        }.remoteStyle(key, compact: true, press: press).accessibilityLabel(label)
    }
}

/// 文本输入弹窗（commitText）。
struct TextInputSheet: View {
    let onSend: (String) -> Bool
    @FocusState private var focused: Bool
    @State private var failed = false
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                editor
            }
            .scrollDismissesKeyboard(.interactively)
            .background(BackgroundMaterial())
            .navigationTitle(L("pad_text_title"))
            .navigationBarTitleDisplayMode(.inline)
            .onAppear { focused = true }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("text_send")) { if onSend(text) { dismiss() } else { failed = true } }.disabled(text.isEmpty)
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("dialog_cancel")) { dismiss() }
                }
            }
        }
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L("pad_focus_hint"))
                .font(.subheadline).foregroundStyle(.secondary)
            if failed { Text(L("pad_text_fail")).foregroundStyle(.red) }
            VStack(spacing: 8) {
                TextEditor(text: $text)
                    .scrollContentBackground(.hidden)
                    .focused($focused)
                    .accessibilityLabel(L("text_access"))
                    .overlay(alignment: .topLeading) {
                        if text.isEmpty {
                            Text(L("text_placeholder")).foregroundStyle(.tertiary)
                                .padding(.horizontal, 5).padding(.top, 8).allowsHitTesting(false)
                        }
                    }
                Divider()
                HStack {
                    Button(L("text_clear"), systemImage: "xmark.circle") { text = ""; focused = true }
                        .disabled(text.isEmpty)
                    Spacer()
                    Text(L("text_count", text.count)).monospacedDigit().foregroundStyle(.secondary)
                }.font(.subheadline).padding(.horizontal, 4)
            }
            .padding(12)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: Design.corner))
            .clipShape(RoundedRectangle(cornerRadius: Design.corner))
            .frame(height: 220)
        }
        .frame(maxWidth: 560, alignment: .leading)
        .padding(Design.pad)
        .onChange(of: text) { _, _ in failed = false }
    }
}

/// Anymote Key.Code 枚举值（与 Android 端一致，见 docs/remote-control.md §4）。
enum Keycode {
    static let home = 3
    static let back = 4
    static let dpadUp = 19
    static let dpadDown = 20
    static let dpadLeft = 21
    static let dpadRight = 22
    static let dpadCenter = 23
    static let volumeUp = 24
    static let volumeDown = 25
    static let power = 26
    static let menu = 82
    static let settings = 145
    static let volumeMute = 2009
    static let jianguo = 605
    static let onekey3d = 606
    static let focusLeft = 601
    static let focusRight = 602
}

// 自定义触摸只发送按下/抬起；辅助功能仍可触发单击。
private struct HeldKeyStyle: PrimitiveButtonStyle {
    let press: (Bool) -> Void
    let compact: Bool
    func makeBody(configuration: Configuration) -> some View {
        HeldKey(configuration: configuration, press: press, compact: compact)
    }
}

private struct HeldKey: View {
    let configuration: PrimitiveButtonStyleConfiguration
    let press: (Bool) -> Void
    let compact: Bool
    @GestureState private var tracking = false
    @State private var held = false
    @State private var exited = false

    private func finish() {
        if held { held = false; press(false) }
        exited = false
    }

    var body: some View {
        Group {
            if compact { configuration.label }
            else { configuration.label.glassEffect(.regular.interactive(), in: .capsule) }
        }
        .contentShape(Rectangle())
        .opacity(held ? 0.65 : 1)
        .simultaneousGesture(DragGesture(minimumDistance: 0)
            .updating($tracking) { _, state, _ in state = true }
            .onChanged { value in
                if max(abs(value.translation.width), abs(value.translation.height)) > 36 {
                    finish(); exited = true
                } else if !held && !exited {
                    held = true; press(true)
                }
            }
            .onEnded { _ in finish() })
        .onChange(of: tracking) { _, active in if !active { finish() } }
        .onDisappear { finish() }
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { configuration.trigger() }
    }
}

extension View {
    @ViewBuilder func remoteStyle(_ code: Int?, compact: Bool = false, press: @escaping (Int, Bool) -> Void) -> some View {
        if let code, code == Keycode.home || code == Keycode.menu || (Keycode.dpadUp...Keycode.dpadCenter).contains(code) {
            buttonStyle(HeldKeyStyle(press: { press(code, $0) }, compact: compact))
        } else if compact { buttonStyle(.plain) }
        else { buttonStyle(.glass) }
    }
}

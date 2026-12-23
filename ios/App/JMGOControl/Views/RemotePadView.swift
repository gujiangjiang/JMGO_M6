import SwiftUI
import JmgoRemoteCore
import UIKit

/// 遥控面板：触控板（滑动方向 + 点击确定）+ 玻璃功能键组。
/// 对应 Android 端 `remote/pad/RemotePadActivity.kt`。
struct RemotePadView: View {
    @Binding var picker: Bool
    @State private var homeClient: AnymoteClient?
    @State private var ready = false
    @State private var model = ""
    @State private var toolbox = false
    @State private var status = false
    @State private var expanded = false
    @EnvironmentObject private var device: RemoteDeviceModel
    @State private var client: AnymoteClient?
    @State private var connState = L("tb_connecting")
    @State private var focusSupported = true
    @State private var showTextInput = false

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
                                  expanded: $expanded, sendKey: sendKey, homePress: homePress)
                        .frame(width: expanded ? geometry.size.width : width,
                               height: expanded ? geometry.size.height : width * 9 / 16)
                        .clipShape(RoundedRectangle(cornerRadius: expanded ? 0 : ProjectorCard.cornerRadius))
                    if !expanded {
                        if verticalSize == .compact {
                            HStack(alignment: .top) { controls; keypadGrid }
                        } else {
                            controls
                            keypadGrid
                        }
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
                    Button(L("remote_status"), systemImage: "chart.bar") { status = true }
                    Button(L("fs_refresh"), systemImage: "arrow.clockwise", action: connect)
                }
            }
        }
        .navigationDestination(isPresented: $toolbox) { ToolboxView() }
        .navigationDestination(isPresented: $status) { StatusView() }
        .toolbar(expanded ? .hidden : .visible, for: .navigationBar)
        .onAppear { if client == nil { connect() } }
        .onDisappear { homePress(false); if !showTextInput { client?.disconnect(); client = nil } }
        .onChange(of: phase) { _, next in
            if next != .active { homePress(false) }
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
                if mode == 0 { DirectionKeys(sendKey: sendKey) } else { touchpad }
            }
        }.frame(maxWidth: .infinity)
    }

    private var touchpad: some View {
        RoundedRectangle(cornerRadius: Design.corner, style: .continuous)
            .fill(.ultraThinMaterial)
            .overlay(RoundedRectangle(cornerRadius: Design.corner, style: .continuous)
                .strokeBorder(Color.white.opacity(0.25), lineWidth: 0.6))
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
                Text(def.title).font(Design.caption)
            }
            .frame(maxWidth: .infinity)
            .frame(minHeight: 50)
        }
        .remoteStyle(def.keycode == Keycode.home, press: homePress)
        .buttonRepeatBehavior(volume ? .enabled : .disabled)
    }

    // MARK: 连接与发送

    private func homePress(_ down: Bool) {
        if down {
            guard homeClient == nil, let client, client.connected, phase == .active else { return }
            homeClient = client
            client.sendKeyDown(Keycode.home)
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        } else {
            homeClient?.sendKeyUp(Keycode.home)
            homeClient = nil
        }
    }

    private func connect() {
        homePress(false)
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
            Task { @MainActor in if let c, client === c { ready = false; connState = reason } }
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
        guard client?.connected == true, phase == .active else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        client?.sendKey(keycode)
    }

    private func sendText(_ text: String) -> Bool {
        client?.sendText(text) == true
    }
}

struct DirectionKeys: View {
    var compactSize: CGFloat? = nil
    let sendKey: (Int) -> Void

    var body: some View {
        VStack(spacing: compactSize == nil ? 6 : 3) {
            arrow("chevron.up", L("arrow_up"), Keycode.dpadUp)
            HStack(spacing: compactSize == nil ? 8 : 3) {
                arrow("chevron.left", L("arrow_left"), Keycode.dpadLeft)
                arrow("checkmark", L("dialog_ok"), Keycode.dpadCenter)
                arrow("chevron.right", L("arrow_right"), Keycode.dpadRight)
            }
            arrow("chevron.down", L("arrow_down"), Keycode.dpadDown)
        }
    }

    private func arrow(_ icon: String, _ label: String, _ key: Int) -> some View {
        Button { sendKey(key) } label: {
            Image(systemName: icon).font(.system(size: 20, weight: .medium))
                .frame(width: compactSize ?? 68, height: compactSize ?? 54)
                .glassEffect(.regular.interactive(), in: .capsule)
                .contentShape(Capsule())
        }.buttonStyle(.plain).accessibilityLabel(label)
            .buttonRepeatBehavior(key == Keycode.dpadCenter ? .disabled : .enabled)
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
                .frame(maxHeight: 300)
                Spacer(minLength: 0)
            }
            .padding(Design.pad)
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

// HOME 只发送一次 DOWN；GestureState 在松开和系统取消手势时都会复位。
private struct HomeHold: PrimitiveButtonStyle {
    let press: (Bool) -> Void
    @GestureState private var held = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .glassEffect(.regular.interactive(), in: .capsule)
            .contentShape(Rectangle())
            .opacity(held ? 0.65 : 1)
            .simultaneousGesture(DragGesture(minimumDistance: 0).updating($held) { _, state, _ in state = true })
            .onChange(of: held) { _, down in press(down) }
            .onDisappear { if held { press(false) } }
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { configuration.trigger() }
    }
}

extension View {
    @ViewBuilder func remoteStyle(_ home: Bool, compact: Bool = false, press: @escaping (Bool) -> Void) -> some View {
        if home { buttonStyle(HomeHold(press: press)) }
        else if compact { buttonStyle(.plain) }
        else { buttonStyle(.glass) }
    }
}

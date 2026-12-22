import SwiftUI
import JmgoRemoteCore
import UIKit

/// 遥控面板：触控板（滑动方向 + 点击确定）+ 玻璃功能键组。
/// 对应 Android 端 `remote/pad/RemotePadActivity.kt`。
struct RemotePadView: View {
    @EnvironmentObject private var device: RemoteDeviceModel
    @State private var client: AnymoteClient?
    @State private var connState = "连接中…"
    @State private var focusSupported = true
    @State private var showTextInput = false

    // 触控板手势状态
    @GestureState private var dragOffset = CGSize.zero
    @State private var dragStart: CGPoint?

    var body: some View {
        VStack(spacing: Design.pad) {
            header
            touchpad
            keypadGrid
        }
        .padding(Design.pad)
        .background(BackgroundMaterial())
        .navigationTitle("遥控面板")
        .toolbar(.hidden, for: .tabBar)
        .onAppear(perform: connect)
        .onDisappear { client?.disconnect() }
        .sheet(isPresented: $showTextInput) { TextInputSheet(onSend: sendText) }
    }

    private var header: some View {
        VStack(spacing: 4) {
            Text(device.name.isEmpty ? device.ip : device.name).font(Design.headline)
            Text(connState).font(Design.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
    }

    // MARK: 触控板（滑动=方向键，点击=确定）

    private var touchpad: some View {
        RoundedRectangle(cornerRadius: Design.corner, style: .continuous)
            .fill(.ultraThinMaterial)
            .frame(height: 180)
            .overlay(RoundedRectangle(cornerRadius: Design.corner, style: .continuous)
                .strokeBorder(Color.white.opacity(0.25), lineWidth: 0.6))
            .overlay(
                VStack(spacing: 4) {
                    Image(systemName: "hand.draw").font(.title3)
                    Text("滑动方向 · 轻点确定").font(Design.caption).foregroundStyle(.secondary)
                }
            )
            .contentShape(RoundedRectangle(cornerRadius: Design.corner, style: .continuous))
            .simultaneousGesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .local)
                    .onChanged { value in
                        if dragStart == nil { dragStart = value.startLocation }
                    }
                    .onEnded { value in
                        handleSwipe(from: dragStart, to: value.location)
                        dragStart = nil
                    }
            )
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
            row([KeyDef(icon: "arrow.uturn.backward", title: "返回", keycode: Keycode.back),
                 KeyDef(icon: "house", title: "主页", keycode: Keycode.home),
                 KeyDef(icon: "line.3.horizontal", title: "菜单", keycode: Keycode.menu)])
            row([KeyDef(icon: "speaker.wave.1", title: "音量-", keycode: Keycode.volumeDown),
                 KeyDef(icon: "speaker.slash", title: "静音", keycode: Keycode.volumeMute),
                 KeyDef(icon: "speaker.wave.3", title: "音量+", keycode: Keycode.volumeUp)])
            row([KeyDef(icon: "keyboard", title: "输入", keycode: nil) { showTextInput = true },
                 KeyDef(icon: "display", title: "坚果键", keycode: Keycode.jianguo),
                 KeyDef(icon: "cube", title: "一键3D", keycode: Keycode.onekey3d)])
            row([KeyDef(icon: "minus.magnifyingglass", title: "对焦-", keycode: Keycode.focusLeft, focusKey: true),
                 KeyDef(icon: "plus.magnifyingglass", title: "对焦+", keycode: Keycode.focusRight, focusKey: true),
                 KeyDef(icon: "gearshape", title: "设置", keycode: Keycode.settings),
                 KeyDef(icon: "power", title: "电源", keycode: Keycode.power)])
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
                keyButton(defs[i])
            }
        }
    }

    private func keyButton(_ def: KeyDef) -> some View {
        let enabled = def.focusKey ? focusSupported : true
        return Button {
            if let action = def.action { action() }
            else if let code = def.keycode { sendKey(code) }
        } label: {
            VStack(spacing: 6) {
                Image(systemName: def.icon).font(.system(size: 24, weight: .medium))
                Text(def.title).font(Design.caption)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 64)
            .glassCard(cornerRadius: Design.buttonCorner)
            .opacity(enabled ? 1 : 0.32)
        }
        .disabled(!enabled)
        .buttonStyle(.plain)
    }

    // MARK: 连接与发送

    private func connect() {
        client?.disconnect()
        guard device.hasDevice else { connState = "未指定设备"; return }
        connState = "连接中…"
        let c = AnymoteClient()
        c.onReady = { Task { @MainActor in self.connState = "已连接" } }
        c.onData = { type, data in
            Task { @MainActor in
                if type == "volume" {
                    self.connState = "音量 \(data)"
                } else if type == "sysconfig" {
                    self.applySysConfig(data)
                }
            }
        }
        c.onClosed = { reason in
            Task { @MainActor in self.connState = reason }
        }
        client = c
        c.connect(ip: device.ip)
    }

    private func applySysConfig(_ json: String) {
        guard let dict = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any] else { return }
        let model = dict["product_model"] as? String
        let dev = dict["device"] as? String
        let supported = RemoteCapabilities.isFocusSupported(model: model, device: dev)
        if supported != focusSupported { focusSupported = supported }
    }

    private func sendKey(_ keycode: Int) {
        client?.sendKey(keycode)
    }

    private func sendText(_ text: String) {
        client?.sendText(text)
    }
}

/// 文本输入弹窗（commitText）。
struct TextInputSheet: View {
    let onSend: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""

    var body: some View {
        NavigationStack {
            VStack {
                TextEditor(text: $text)
                    .frame(minHeight: 120)
                    .glassCard(cornerRadius: Design.corner)
                    .padding(Design.pad)
                Spacer()
            }
            .navigationTitle("文本输入")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("发送") { onSend(text); dismiss() }
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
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

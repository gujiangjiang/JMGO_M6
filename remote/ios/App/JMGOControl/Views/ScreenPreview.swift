import SwiftUI
import JmgoRemoteCore
import UIKit
import CoreVideo
import CoreImage

struct ScreenPreview: View {
    let model: String
    let state: String
    @Binding var expanded: Bool
    let sendKey: (Int) -> Void
    let press: (Int, Bool) -> Void
    @EnvironmentObject private var device: RemoteDeviceModel
    @Environment(\.scenePhase) private var phase
    private enum Mode { case compatible, standard, hd }
    @State private var mode = Mode.compatible
    @State private var direct = false
    @State private var playing = false
    @StateObject private var picture = LivePicture()
    @State private var wide: Bool?
    @State private var controls = true
    @State private var locked = false
    private var visible: Bool { phase == .active || picture.floating }
    @State private var note = ""
    @State private var shooting = false
    @State private var revision = 0
    @State private var monitorRevision: Int?
    @State private var display: ProjectorDisplay?

    var body: some View {
        ZStack {
            if direct { player } else { ProjectorCard(model: model, state: state, start: setup) }
        }
        .onDisappear { picture.reset(keepFrame: true) }
        .task(id: note) {
            guard !note.isEmpty, !shooting, wide != nil else { return }
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled { note = "" }
        }
        .onChange(of: playing) { _, value in picture.playing = value }
        .onChange(of: device.recovery) { _, _ in if playing { revision += 1 } }
        .onChange(of: expanded) { _, _ in locked = false; controls = true }
        .onChange(of: picture.floating) { _, floating in
            if !floating { controls = true }
        }
        .task(id: visible ? monitorRevision : nil) {
            guard let generation = monitorRevision, visible else { return }
            // screenrecord 一段内无法修改编码尺寸。仅在显示尺寸变化时重开视频流。
            while !Task.isCancelled && generation == revision && playing {
                let probe = DirectADB(ip: device.ip)
                defer { probe.cancel() }
                do {
                    while !Task.isCancelled && generation == revision && playing {
                        try await Task.sleep(for: .seconds(3))
                        if let current = try await probe.displaySize(), !Task.isCancelled,
                           generation == revision, current != display {
                            revision += 1
                            return
                        }
                    }
                } catch ADBError.connection {
                    continue
                } catch { return }
            }
        }
        .task(id: shooting) {
            guard shooting else { return }
            // 播放中优先取本地帧（毫秒级）；无本地帧时回退 ADB screencap。
            if playing, let frame = LivePicture.freshFrame(for: device.ip),
               let data = await ScreenshotAlbum.png(frame) {
                guard !Task.isCancelled else { return }
                let result = await ScreenshotAlbum.save(data)
                guard !Task.isCancelled else { return }
                note = result
                shooting = false
                return
            }
            guard !Task.isCancelled else { return }
            let connection = DirectADB(ip: device.ip)
            defer { connection.cancel() }
            do {
                let bytes = try await connection.screenshot()
                guard !Task.isCancelled else { return }
                let result = await ScreenshotAlbum.save(bytes)
                guard !Task.isCancelled else { return }
                note = result
            } catch {
                guard !Task.isCancelled else { return }
                note = L("shot_error")
            }
            shooting = false
        }
        .task(id: visible ? revision : -1) {
            monitorRevision = nil
            guard visible, direct else { return }
            picture.playback = setPlaying
            guard playing else { return }
            let ip = device.ip
            let connection = DirectADB(ip: ip)
            defer { connection.cancel() }
            do {
                if mode == .compatible {
                    let context = CIContext(options: [.cacheIntermediates: false])
                    while !Task.isCancelled {
                        let frame = try await connection.captureFrame(context: context)
                        try Task.checkCancellation()
                        picture.render(frame, ip: ip)
                        wide = CVPixelBufferGetWidth(frame) >= CVPixelBufferGetHeight(frame)
                        try await Task.sleep(for: .milliseconds(1000))
                    }
                    return
                }
                let current = try await connection.displaySize()
                guard !Task.isCancelled else { return }
                display = current
                for try await frame in connection.pixelBuffers(hd: mode == .hd, display: current) {
                    guard !Task.isCancelled else { return }
                    picture.render(frame, ip: ip)
                    let landscape = CVPixelBufferGetWidth(frame) >= CVPixelBufferGetHeight(frame)
                    if wide != landscape { wide = landscape }
                    if monitorRevision == nil && current != nil { monitorRevision = revision }
                }
            } catch {
                guard !Task.isCancelled else { return }
                if ADBLink.shared.blocked { monitorRevision = nil; return }
                monitorRevision = nil; playing = false; expanded = false; shooting = false
                controls = true; picture.reset(); wide = nil
                switch error {
                case ADBError.authorization: note = L("live_denied")
                case ADBError.identity: note = L("live_identity")
                default: note = L("live_error")
                }
            }
        }
    }

    private var player: some View {
        GeometryReader { proxy in
            // 在全屏视图内旋转整个手柄，支持系统方向锁定，退出后面板方向保持不变。
            let landscape = wide ?? true
            let rotate = expanded && landscape != (proxy.size.width >= proxy.size.height)
            let width = rotate ? proxy.size.height : proxy.size.width
            let height = rotate ? proxy.size.width : proxy.size.height
            let size = max(1, min(52, (width - 38) / 6, (height - 82) / 6))
            ZStack {
                LiveSurface(picture: picture).frame(width: width, height: height)
                    .background(.black).allowsHitTesting(false)
                // 仅重建交互层，保留画中画使用的视频图层和解码流。
                playerControls(size: size)
                    .id(picture.floating)
                    .id(phase == .active)
            }
            .environment(\.colorScheme, .dark).foregroundStyle(.white)
            .frame(width: width, height: height)
            .rotationEffect(.degrees(rotate ? (landscape ? 90 : -90) : 0))
            .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
        }
    }

    private func playerControls(size: CGFloat) -> some View {
        ZStack {
            Color.clear.contentShape(Rectangle())
                .accessibilityLabel(L("live_screen"))
                .onTapGesture { if !locked { controls.toggle() } }
            if controls && !locked {
                overlay
                if expanded { remote(size) }
            }
            if expanded && (controls || locked) {
                HStack {
                    Button(locked ? L("live_unlock") : L("live_lock"), systemImage: locked ? "lock.fill" : "lock.open") { locked.toggle() }
                    Spacer()
                    if !locked { capture }
                }.padding(.horizontal, 12).buttonStyle(.glass).controlSize(.large).labelStyle(.iconOnly)
            }
        }
    }

    private var capture: some View {
        Button(L("live_shot"), systemImage: "camera") {
            picture.message = ""; note = L("tb_shot_working"); shooting = true
        }.disabled(shooting || wide == nil)
    }

    private var overlay: some View {
        VStack {
            HStack {
                Group {
                    Button(mode == .compatible ? L("quality_compatible") : (mode == .hd ? L("quality_hd") : L("quality_standard"))) {
                        switch mode {
                        case .compatible: mode = .standard
                        case .standard: mode = .hd
                        case .hd: mode = .compatible
                        }
                        revision += 1
                    }
                    Button(playing ? L("live_pause") : L("live_resume"), systemImage: playing ? "pause" : "play") { setPlaying(!playing) }
                    Button(L("live_pip"), systemImage: "pip.enter") { picture.start() }
                        .disabled(!playing || wide == nil || picture.floating)
                }.disabled(shooting)
                Spacer(minLength: 0)
                if expanded {
                    Button(L("live_exit"), systemImage: "arrow.down.right.and.arrow.up.left") { expanded = false }
                } else {
                    Button(L("live_close"), systemImage: "xmark") {
                        shooting = false; picture.reset(); direct = false; wide = nil; setPlaying(false)
                    }
                }
            }
            Spacer(minLength: 0)
            let message = picture.message.isEmpty ? note : picture.message
            if !message.isEmpty || (playing && wide == nil) {
                Text(message.isEmpty ? L("live_wait") : message)
                    .font(.caption).padding(6).background(.black.opacity(0.65), in: Capsule())
                    .allowsHitTesting(false)
            }
            Spacer(minLength: 0)
            if !expanded {
                HStack {
                    capture
                    Spacer()
                    Button(L("live_full"), systemImage: "arrow.up.left.and.arrow.down.right") { expanded = true }.disabled(wide == nil)
                }
            }
        }.padding(8).buttonStyle(.glass).labelStyle(.iconOnly)
    }

    private func remote(_ size: CGFloat) -> some View {
                VStack {
                    Spacer(minLength: 0)
                    HStack(alignment: .bottom, spacing: 0) {
                        DirectionKeys(compactSize: size, sendKey: sendKey, press: press)
                        Spacer(minLength: 0)
                        VStack(spacing: 8) {
                            HStack(spacing: 3) {
                                action("pad_back", L("key_back"), Keycode.back, size)
                                action("pad_home", L("key_home"), Keycode.home, size)
                                action("pad_menu", L("key_menu"), Keycode.menu, size)
                            }
                            HStack(spacing: 3) {
                                action("pad_vol_down", L("key_vol_down"), Keycode.volumeDown, size)
                                action("pad_mute", L("key_mute"), Keycode.volumeMute, size)
                                action("pad_vol_up", L("key_vol_up"), Keycode.volumeUp, size)
                            }
                        }
                    }
                }.padding(10).environment(\.colorScheme, .dark)
    }

    private func action(_ icon: String, _ label: String, _ key: Int, _ size: CGFloat) -> some View {
        Button { sendKey(key) } label: {
            Image(icon).resizable().frame(width: 22, height: 22)
                .frame(width: size, height: size)
                .glassEffect(.regular.interactive(), in: .circle).contentShape(Circle())
        }
        .remoteStyle(key, compact: true, press: press).accessibilityLabel(label)
        .buttonRepeatBehavior(key == Keycode.volumeDown || key == Keycode.volumeUp ? .enabled : .disabled)
    }

    private func setup() {
        mode = .compatible
        direct = true
        controls = true
        setPlaying(true)
    }

    private func setPlaying(_ value: Bool) {
        guard !shooting else { return }
        if !value { picture.discardSnapshot() }
        playing = value; note = ""; picture.message = ""; revision += 1
    }
}

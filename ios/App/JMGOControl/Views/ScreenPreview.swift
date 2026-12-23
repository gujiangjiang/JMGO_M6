import SwiftUI
import JmgoRemoteCore
import UIKit
import ImageIO

struct ScreenPreview: View {
    let startPreview: Bool
    @Binding var expanded: Bool
    let sendKey: (Int) -> Void
    @EnvironmentObject private var device: RemoteDeviceModel
    @Environment(\.scenePhase) private var phase
    @State private var opened = false
    @State private var original = false
    @State private var direct = false
    @State private var playing = false
    @State private var image: UIImage?
    @State private var note = ""
    @State private var shooting = false
    @State private var revision = 0
    @State private var monitorRevision: Int?
    @State private var display: ProjectorDisplay?

    var body: some View {
        VStack(spacing: 6) {
            if !expanded {
                HStack {
                    if !direct {
                        Button("画面同步", systemImage: "rectangle.on.rectangle") { setup() }
                    } else {
                        Button(original ? "高清" : "标准") { original.toggle(); revision += 1 }
                        Button("关闭画面", systemImage: "xmark") {
                            direct = false; image = nil; playing = false; note = ""; revision += 1
                        }.labelStyle(.iconOnly)
                    }
                }.buttonStyle(.glass).disabled(shooting)
            }
            if direct {
                if let image {
                    if expanded {
                        fullscreen(image)
                    } else {
                        Image(uiImage: image).resizable().scaledToFit()
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                            .contentShape(Rectangle())
                            .onTapGesture(count: 2) { expanded = true }
                            .accessibilityLabel("投影仪画面")
                            .frame(maxWidth: .infinity)
                            .containerRelativeFrame(.vertical) { length, _ in min(172, length * 0.26) }
                    }
                } else if playing { ProgressView("正在连接，请在投影仪上确认调试授权…") }
                if !expanded {
                    HStack {
                        Button(playing ? "暂停" : "继续", systemImage: playing ? "pause" : "play") {
                            playing.toggle(); note = ""; revision += 1
                        }
                        Button("截图", systemImage: "camera") { note = "正在截屏…"; shooting = true; revision += 1 }
                        Button("全屏", systemImage: "arrow.up.left.and.arrow.down.right") { expanded = true }.disabled(image == nil)
                    }.buttonStyle(.glass).disabled(shooting)
                    if !note.isEmpty { Text(note).font(.caption).foregroundStyle(.secondary) }
                }
            }
        }
        .onAppear { if startPreview && !opened { opened = true; setup() } }
        .task(id: phase == .active ? monitorRevision : nil) {
            guard let generation = monitorRevision, phase == .active else { return }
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
        .task(id: phase == .active || shooting ? revision : -1) {
            monitorRevision = nil
            guard (phase == .active || shooting), direct else { return }
            guard playing || shooting else { return }
            let connection = DirectADB(ip: device.ip)
            defer { connection.cancel() }
            do {
                if shooting {
                    let bytes = try await connection.screenshot()
                    guard !Task.isCancelled else { return }
                    image = Self.decode(bytes, original: original) ?? image
                    connection.cancel()
                    note = await ScreenshotAlbum.save(bytes)
                    shooting = false
                    revision += 1
                    return
                }
                let current = try await connection.displaySize()
                guard !Task.isCancelled else { return }
                display = current
                for try await frame in connection.frames(hd: original, display: current) {
                    guard !Task.isCancelled else { return }
                    image = UIImage(cgImage: frame)
                    if monitorRevision == nil && current != nil { monitorRevision = revision }
                }
            } catch {
                guard !Task.isCancelled else { return }
                monitorRevision = nil; playing = false; expanded = false; shooting = false
                switch error {
                case ADBError.authorization: note = "未获得授权，请点继续并在投影仪上确认"
                case ADBError.identity: note = "无法使用手机调试密钥，请解锁后重试"
                default: note = "无法读取画面，请检查网络调试，点继续重试"
                }
            }
        }
    }

    private func fullscreen(_ image: UIImage) -> some View {
        GeometryReader { proxy in
            // 在全屏视图内旋转整个手柄，支持系统方向锁定，退出后面板方向保持不变。
            let wide = image.size.width >= image.size.height
            let rotate = wide != (proxy.size.width >= proxy.size.height)
            let width = rotate ? proxy.size.height : proxy.size.width
            let height = rotate ? proxy.size.width : proxy.size.height
            let size = max(1, min(52, (width - 38) / 6, (height - 24) / 3))
            ZStack {
                Image(uiImage: image).resizable().scaledToFit()
                    .accessibilityLabel("投影仪画面")
                    .onTapGesture(count: 2) { expanded = false }
                VStack {
                    HStack {
                        Spacer()
                        Button("退出全屏", systemImage: "arrow.down.right.and.arrow.up.left") { expanded = false }
                            .labelStyle(.iconOnly).buttonStyle(.glass).controlSize(.large)
                    }
                    Spacer(minLength: 0)
                    HStack(alignment: .bottom, spacing: 0) {
                        DirectionKeys(compactSize: size, sendKey: sendKey)
                        Spacer(minLength: 0)
                        VStack(spacing: 8) {
                            HStack(spacing: 3) {
                                action("arrow.uturn.backward", "返回", Keycode.back, size)
                                action("house", "主页", Keycode.home, size)
                                action("line.3.horizontal", "菜单", Keycode.menu, size)
                            }
                            HStack(spacing: 3) {
                                action("speaker.wave.1", "音量减", Keycode.volumeDown, size)
                                action("speaker.slash", "静音", Keycode.volumeMute, size)
                                action("speaker.wave.3", "音量加", Keycode.volumeUp, size)
                            }
                        }
                    }
                }.padding(10).environment(\.colorScheme, .dark)
            }
            .frame(width: width, height: height)
            .rotationEffect(.degrees(rotate ? (wide ? 90 : -90) : 0))
            .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
        }
    }

    private func action(_ icon: String, _ label: String, _ key: Int, _ size: CGFloat) -> some View {
        Button { sendKey(key) } label: {
            Image(systemName: icon).font(.system(size: 18, weight: .medium))
                .frame(width: size, height: size)
                .glassEffect(.regular.interactive(), in: .circle).contentShape(Circle())
        }
        .buttonStyle(.plain).accessibilityLabel(label)
        .buttonRepeatBehavior(key == Keycode.volumeDown || key == Keycode.volumeUp ? .enabled : .disabled)
    }

    private func setup() {
        direct = true
        playing = true
        revision += 1
    }

    private static func decode(_ data: Data, original: Bool) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: original ? 4096 : 800]
        guard let frame = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return UIImage(cgImage: frame)
    }
}

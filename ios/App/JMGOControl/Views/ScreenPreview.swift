import SwiftUI
import JmgoRemoteCore
import UniformTypeIdentifiers
import UIKit
import ImageIO

private struct Capture: FileDocument {
    static var readableContentTypes: [UTType] { [.png] }
    let bytes: Data
    init(_ data: Data) { bytes = data }
    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
        bytes = data
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: bytes)
    }
}

struct ScreenPreview: View {
    let startPreview: Bool
    @Binding var expanded: Bool
    @EnvironmentObject private var device: RemoteDeviceModel
    @EnvironmentObject private var settings: SettingsStore
    @Environment(\.scenePhase) private var phase
    @State private var opened = false
    @State private var configure = false
    @State private var adb = true
    @State private var original = false
    @State private var draftOriginal = false
    @State private var smooth = true
    @State private var draftSmooth = true
    @State private var fallback = false
    @State private var pin = ""
    @State private var direct = false
    @State private var client: AgentClient?
    @State private var playing = false
    @State private var image: UIImage?
    @State private var note = ""
    @State private var capture: Capture?
    @State private var exporting = false
    @State private var shooting = false
    @State private var revision = 0

    var body: some View {
        VStack(spacing: 6) {
            if !expanded {
                HStack {
                    Button(direct ? "ADB 直连" : client == nil ? "画面同步" : "远程助手", systemImage: "rectangle.on.rectangle") { setup() }
                    if direct || client != nil {
                        Button("关闭画面", systemImage: "xmark") {
                            direct = false; client = nil; image = nil; playing = false; note = ""; revision += 1
                        }.labelStyle(.iconOnly)
                    }
                }.buttonStyle(.glass).disabled(shooting)
            }
            if direct || client != nil {
                if let image {
                    Color.black
                        .containerRelativeFrame(.vertical) { length, _ in expanded ? length : min(172, length * 0.26) }
                        .overlay { Image(uiImage: image).resizable().scaledToFit() }
                        .overlay(alignment: .topTrailing) {
                            if expanded { Button("退出全屏") { expanded = false }.buttonStyle(.glass).padding() }
                        }
                        .contentShape(Rectangle())
                        .onTapGesture { expanded.toggle() }
                        .accessibilityLabel("投影仪画面")
                } else if playing { ProgressView(direct ? "正在连接，请在投影仪上确认调试授权…" : "获取画面…") }
                if !expanded {
                    HStack {
                        Button(playing ? "暂停" : "继续", systemImage: playing ? "pause" : "play") {
                            playing.toggle(); note = ""; fallback = false; revision += 1
                        }
                        Button("截图", systemImage: "camera") { shooting = true; revision += 1 }
                        Button("全屏", systemImage: "arrow.up.left.and.arrow.down.right") { expanded = true }.disabled(image == nil)
                    }.buttonStyle(.glass).disabled(shooting)
                    if !note.isEmpty { Text(note).font(.caption).foregroundStyle(.secondary) }
                    if direct && playing && smooth && image != nil {
                        Text(fallback ? "视频流不可用，已切换到兼容模式" : "流畅模式")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .onAppear { if startPreview && !opened { opened = true; setup() } }
        .sheet(isPresented: $configure) { setupForm }
        .fileExporter(isPresented: $exporting, document: capture, contentType: .png, defaultFilename: "JMGO-\(Int(Date.now.timeIntervalSince1970))") { result in
            switch result {
            case .success: note = "原图已保存"
            case .failure: note = "原图保存失败"
            }
            capture = nil
        }
        .task(id: phase == .active && !configure && !exporting ? revision : -1) {
            guard phase == .active, !configure, !exporting, direct || client != nil else { return }
            if direct && playing && smooth && !fallback && !shooting {
                let live = DirectADB(ip: device.ip)
                defer { live.cancel() }
                do {
                    for try await frame in live.frames(hd: original) {
                        guard !Task.isCancelled else { return }
                        image = UIImage(cgImage: frame)
                    }
                } catch {
                    guard !Task.isCancelled else { return }
                    switch error {
                    case ADBError.authorization, ADBError.identity:
                        playing = false; expanded = false; note = "请检查手机调试密钥和投影仪授权，再点继续"
                        return
                    default: fallback = true
                    }
                }
                guard !Task.isCancelled else { return }
            }
            let connection = direct ? DirectADB(ip: device.ip) : nil
            defer { connection?.cancel() }
            while !Task.isCancelled && (playing || shooting) {
                let full = shooting
                let bytes: Data
                do {
                    if let connection { bytes = try await connection.screenshot() }
                    else if let client {
                        let result = await client.read(full || original ? "/screenshot" : "/screenshot?preview=1")
                        if result.code == 403 { throw ADBError.authorization }
                        guard result.ok else { throw ADBError.response }
                        bytes = result.body
                    } else { return }
                } catch {
                    guard !Task.isCancelled else { return }
                    playing = false; expanded = false; shooting = false
                    switch error {
                    case ADBError.authorization: note = direct ? "未获得授权，请点继续并在投影仪上确认" : "请检查远程助手 PIN"
                    case ADBError.identity: note = "无法使用手机调试密钥，请解锁后重试"
                    case ADBError.connection: note = "请检查网络调试，点继续重试或切换远程助手"
                    default: note = "无法读取画面，请检查截屏权限"
                    }
                    return
                }
                guard !Task.isCancelled else { return }
                shooting = false
                guard let frame = Self.decode(bytes, original: original) else {
                    playing = false; expanded = false
                    note = "无法解析画面，请重试"
                    return
                }
                image = frame
                if full { capture = Capture(bytes); exporting = true; return }
                try? await Task.sleep(for: .milliseconds(200))
            }
        }
    }

    private func setup() {
        pin = settings.agentClientPin
        adb = client == nil
        draftOriginal = original
        draftSmooth = smooth
        configure = true
    }

    private static func decode(_ data: Data, original: Bool) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: original ? 4096 : 800]
        guard let frame = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return UIImage(cgImage: frame)
    }

    private var setupForm: some View {
        NavigationStack {
            Form {
                LabeledContent("投影仪", value: device.name)
                Picker("来源", selection: $adb) { Text("ADB 直连").tag(true); Text("远程助手").tag(false) }.pickerStyle(.segmented)
                if adb {
                    Picker("画面模式", selection: $draftSmooth) {
                        Text("流畅").tag(true); Text("兼容").tag(false)
                    }.pickerStyle(.segmented)
                }
                Picker("预览清晰度", selection: $draftOriginal) {
                    Text("标准").tag(false); Text(adb && draftSmooth ? "高清" : "原图").tag(true)
                }
                if adb {
                    if draftSmooth { Text("视频流不可用时自动切换到连续截图。保存截图始终获取原图。") }
                    Text("仅在可信网络使用。首次连接请在投影仪上允许此手机进行调试。调试授权范围包括设备控制。")
                } else {
                    SecureField("远程助手 PIN", text: $pin).keyboardType(.numberPad)
                    Text("请在投影仪应用设置中开启远程助手并查看 PIN。截屏需要系统权限。")
                }
            }
            .navigationTitle("画面同步")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { configure = false } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("开始") {
                        if !adb { settings.agentClientPin = pin }
                        client = adb ? nil : device.session.client(pin: pin)
                        original = draftOriginal
                        smooth = draftSmooth; fallback = false
                        direct = adb; image = nil; note = ""; playing = true; revision += 1; configure = false
                    }.disabled(!adb && pin.isEmpty)
                }
            }
        }
    }
}

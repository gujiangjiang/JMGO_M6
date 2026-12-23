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
    @Environment(\.scenePhase) private var phase
    @State private var opened = false
    @State private var original = false
    @State private var direct = false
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
                    Color.black
                        .containerRelativeFrame(.vertical) { length, _ in expanded ? length : min(172, length * 0.26) }
                        .overlay { Image(uiImage: image).resizable().scaledToFit() }
                        .overlay(alignment: .topTrailing) {
                            if expanded { Button("退出全屏") { expanded = false }.buttonStyle(.glass).padding() }
                        }
                        .contentShape(Rectangle())
                        .onTapGesture { expanded.toggle() }
                        .accessibilityLabel("投影仪画面")
                } else if playing { ProgressView("正在连接，请在投影仪上确认调试授权…") }
                if !expanded {
                    HStack {
                        Button(playing ? "暂停" : "继续", systemImage: playing ? "pause" : "play") {
                            playing.toggle(); note = ""; revision += 1
                        }
                        Button("截图", systemImage: "camera") { shooting = true; revision += 1 }
                        Button("全屏", systemImage: "arrow.up.left.and.arrow.down.right") { expanded = true }.disabled(image == nil)
                    }.buttonStyle(.glass).disabled(shooting)
                    if !note.isEmpty { Text(note).font(.caption).foregroundStyle(.secondary) }
                    if playing && image != nil {
                        Text("ADB 直连 · 流畅模式")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .onAppear { if startPreview && !opened { opened = true; setup() } }
        .fileExporter(isPresented: $exporting, document: capture, contentType: .png, defaultFilename: "JMGO-\(Int(Date.now.timeIntervalSince1970))") { result in
            switch result {
            case .success: note = "原图已保存"
            case .failure: note = "原图保存失败"
            }
            capture = nil
        }
        .task(id: phase == .active && !exporting ? revision : -1) {
            guard phase == .active, !exporting, direct else { return }
            guard playing || shooting else { return }
            let connection = DirectADB(ip: device.ip)
            defer { connection.cancel() }
            do {
                if shooting {
                    let bytes = try await connection.screenshot()
                    guard !Task.isCancelled else { return }
                    shooting = false
                    image = Self.decode(bytes, original: original) ?? image
                    capture = Capture(bytes)
                    exporting = true
                    return
                }
                for try await frame in connection.frames(hd: original) {
                    guard !Task.isCancelled else { return }
                    image = UIImage(cgImage: frame)
                }
            } catch {
                guard !Task.isCancelled else { return }
                playing = false; expanded = false; shooting = false
                switch error {
                case ADBError.authorization: note = "未获得授权，请点继续并在投影仪上确认"
                case ADBError.identity: note = "无法使用手机调试密钥，请解锁后重试"
                default: note = "无法读取画面，请检查网络调试，点继续重试"
                }
            }
        }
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

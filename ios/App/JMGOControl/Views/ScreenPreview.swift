import SwiftUI
import JmgoRemoteCore
import UniformTypeIdentifiers
import UIKit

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
    @State private var adb = false
    @State private var address = ""
    @State private var token = ""
    @State private var pin = ""
    @State private var relay = false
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
                    Button(client == nil ? "画面同步" : relay ? "ADB 中转" : "远程助手", systemImage: "rectangle.on.rectangle") { setup() }
                    if client != nil {
                        Button("关闭画面", systemImage: "xmark") {
                            client = nil; image = nil; playing = false; note = ""; revision += 1
                        }.labelStyle(.iconOnly)
                    }
                }.buttonStyle(.glass).disabled(shooting)
            }
            if client != nil {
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
                } else if playing { ProgressView("获取画面…") }
                if !expanded {
                    HStack {
                        Button(playing ? "暂停" : "继续", systemImage: playing ? "pause" : "play") {
                            playing.toggle(); note = ""; revision += 1
                        }
                        Button("截图", systemImage: "camera") { shooting = true; revision += 1 }
                        Button("全屏", systemImage: "arrow.up.left.and.arrow.down.right") { expanded = true }.disabled(image == nil)
                    }.buttonStyle(.glass).disabled(shooting)
                    if !note.isEmpty { Text(note).font(.caption).foregroundStyle(.secondary) }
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
            guard phase == .active, !configure, !exporting, let client else { return }
            while !Task.isCancelled && (playing || shooting) {
                let full = shooting
                let result = await client.read(full ? "/screenshot" : "/screenshot?preview=1")
                guard !Task.isCancelled else { return }
                shooting = false
                guard result.ok, let frame = UIImage(data: result.body) else {
                    playing = false; expanded = false
                    note = result.code == 403 ? "请检查 PIN 或中转临时码和手机 IP" : "读取失败，请检查连接和截屏权限"
                    return
                }
                image = frame
                if full { capture = Capture(result.body); exporting = true; return }
                try? await Task.sleep(for: .milliseconds(relay ? 450 : 200))
            }
        }
    }

    private func setup() {
        pin = settings.agentClientPin
        adb = relay
        configure = true
    }

    private var validRelay: Bool {
        let parts = address.split(separator: ".").compactMap { UInt8($0) }
        guard parts.count == 4, parts.map({ String($0) }).joined(separator: ".") == address,
              token.range(of: "^[a-f0-9]{16}$", options: .regularExpression) != nil else { return false }
        return parts[0] == 10 || (parts[0] == 172 && (16...31).contains(parts[1])) || (parts[0] == 192 && parts[1] == 168)
    }

    private var setupForm: some View {
        NavigationStack {
            Form {
                Picker("来源", selection: $adb) { Text("远程助手").tag(false); Text("ADB 中转").tag(true) }.pickerStyle(.segmented)
                if adb {
                    TextField("电脑局域网 IPv4", text: $address).keyboardType(.decimalPad)
                    SecureField("16 位临时码", text: $token).textInputAutocapitalization(.never)
                    Text("在已授权电脑运行 tools/adb_preview.py。请确认画面和遥控对应同一台投影仪，仅在可信局域网使用。")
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
                        client = adb ? AgentClient(ip: address, port: 9400, pin: token) : device.session.client(pin: pin)
                        relay = adb; image = nil; note = ""; playing = true; revision += 1; configure = false
                    }.disabled(adb ? !validRelay : pin.isEmpty)
                }
            }
        }
    }
}

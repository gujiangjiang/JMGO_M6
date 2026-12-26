import SwiftUI
import UIKit
import UniformTypeIdentifiers
import JmgoRemoteCore

/// ADB 数据包可能拆开一个 UTF-8 字符，收齐一行后再解码。
private final class LogBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var partial = Data()
    private var lines: [String] = []

    func append(_ chunk: Data) {
        lock.lock(); defer { lock.unlock() }
        for byte in chunk {
            if byte == 10 {
                lines.append(String(decoding: partial, as: UTF8.self))
                partial.removeAll(keepingCapacity: true)
            } else if partial.count < 4096 { partial.append(byte) }
        }
        if lines.count > 400 { lines.removeFirst(lines.count - 400) }
    }

    func snapshot() -> [String] {
        lock.lock(); defer { lock.unlock() }
        return lines
    }

    func clear() {
        lock.lock(); defer { lock.unlock() }
        lines.removeAll(); partial.removeAll()
    }
}

/// 在同一轮布局里完成排版和定位，避免 SwiftUI 更新正文后再异步滚动。
private struct LogOutput: UIViewRepresentable {
    let text: String
    let live: Bool

    final class TailView: UITextView {
        var live = true
        override func layoutSubviews() {
            super.layoutSubviews()
            guard live, bounds.width > 0, bounds.height > 0 else { return }
            layoutManager.ensureLayout(for: textContainer)
            let bottom = max(0, contentSize.height - bounds.height)
            if abs(contentOffset.y - bottom) > 0.5 {
                setContentOffset(CGPoint(x: 0, y: bottom), animated: false)
            }
        }
    }

    func makeUIView(context: Context) -> TailView {
        let view = TailView(frame: .zero, textContainer: nil)
        view.backgroundColor = .clear
        view.isEditable = false
        view.contentInsetAdjustmentBehavior = .never
        view.font = .monospacedSystemFont(ofSize: UIFont.preferredFont(forTextStyle: .caption1).pointSize, weight: .regular)
        view.adjustsFontForContentSizeCategory = true
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return view
    }

    func updateUIView(_ view: TailView, context: Context) {
        guard view.live != live || view.text != text || view.isSelectable == live else { return }
        UIView.performWithoutAnimation {
            view.live = live
            view.panGestureRecognizer.isEnabled = !live
            view.isSelectable = !live
            if view.text != text { view.text = text }
            view.setNeedsLayout()
            view.layoutIfNeeded()
        }
    }
}

struct AdbLogsView: View {
    @EnvironmentObject private var device: RemoteDeviceModel
    let ip: String
    @Environment(\.scenePhase) private var phase
    @State private var buffer = "main"
    @State private var level = "I"
    @State private var filter = ""
    @State private var running = true
    @State private var failed = false
    @State private var lines: [String] = []
    @State private var active: LogBuffer?
    @State private var document: TransferDocument?
    @State private var exporting = false
    private var visible: String {
        lines.filter { filter.isEmpty || $0.localizedCaseInsensitiveContains(filter) }.joined(separator: "\n")
    }

    var body: some View {
        VStack {
            ViewThatFits(in: .horizontal) {
                HStack { controls }.fixedSize(horizontal: true, vertical: false)
                VStack { controls }
            }
            Text(failed ? L("adb_error") : L("adb_logs_notice")).font(.caption).foregroundStyle(.secondary)
            LogOutput(text: visible, live: running)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(.horizontal)
        .background(BackgroundMaterial())
        .navigationBarTitleDisplayMode(.inline)
        .navigationTitle(L("adb_logs"))
        .toolbar {
            Button(L("adb_erase"), systemImage: "trash") { active?.clear(); lines = [] }
            Button(L("adb_export"), systemImage: "square.and.arrow.up") {
                document = TransferDocument(Data(visible.utf8)); exporting = true
            }.disabled(visible.isEmpty)
        }
        .fileExporter(isPresented: $exporting, document: document, contentType: .plainText,
                      defaultFilename: "jmgo-log.txt") { result in
            document = nil
            if case .failure = result { failed = true }
        }
        .searchable(text: $filter, prompt: L("adb_filter"))
        .task(id: running && phase != .background && device.link == .restored ? buffer + level + String(device.recovery) : "") {
            guard running, phase != .background, device.link == .restored else { return }
            let adb = DirectADB(ip: ip)
            let store = LogBuffer()
            active = store
            failed = false; lines = []
            let refresh = Task { @MainActor in
                while !Task.isCancelled {
                    do { try await Task.sleep(for: .milliseconds(350)) } catch { return }
                    let next = store.snapshot()
                    if active === store && lines != next { lines = next }
                }
            }
            defer { refresh.cancel(); adb.cancel() }
            do { try await adb.logs(buffer: buffer, level: level, consume: store.append) }
            catch { if !Task.isCancelled { failed = true } }
            if !Task.isCancelled {
                lines = store.snapshot()
                if !ADBLink.shared.blocked { running = false }
            }
        }
    }

    @ViewBuilder private var controls: some View {
        Picker(L("adb_buffer"), selection: $buffer) {
            ForEach(DirectADB.buffers, id: \.self) { Text($0).tag($0) }
        }
        Picker(L("adb_priority"), selection: $level) {
            ForEach(DirectADB.levels, id: \.self) { Text($0).tag($0) }
        }
        Button(running ? L("adb_logs_stop") : L("adb_logs_start")) { running.toggle() }
            .buttonStyle(.glass)
    }
}

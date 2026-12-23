import SwiftUI
import UniformTypeIdentifiers
import JmgoRemoteCore

struct TransferDocument: FileDocument {
    static let readableContentTypes = [UTType.data]
    let bytes: Data
    init(_ bytes: Data) { self.bytes = bytes }
    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw CocoaError(.fileReadUnknown) }
        bytes = data
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: bytes)
    }
}

/// 通过已授权的 ADB 连接管理共享存储。
struct RemoteFilesView: View {
    let ip: String
    @State private var folders: [String] = []
    @State private var items: [ProjectorFile] = []
    @State private var busy = false
    @State private var message = ""
    @State private var importing = false
    @State private var pending: URL?
    @State private var confirming = false
    @State private var exporting = false
    @State private var document: TransferDocument?
    @State private var filename = ""
    private var path: String { (["/sdcard"] + folders).joined(separator: "/") }

    var body: some View {
        List {
            Section {
                if !folders.isEmpty {
                    Button(L("fs_up"), systemImage: "arrow.up") { folders.removeLast() }
                }
                Text(L("adb_files_note")).font(.footnote).foregroundStyle(.secondary)
                Button(L("fs_upload"), systemImage: "square.and.arrow.up") { importing = true }
                if busy { ProgressView() }
                if !message.isEmpty { Text(message).foregroundStyle(.secondary) }
            } header: { Text(verbatim: path).textCase(nil) }
            ForEach(items, id: \.name) { item in
                Button {
                    if item.dir { folders.append(item.name) }
                    else { Task { await download(item) } }
                } label: {
                    Label {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(verbatim: item.name)
                            if !item.dir {
                                let date = Date(timeIntervalSince1970: Double(item.mtime) / 1000)
                                Text(ByteCountFormatter.string(fromByteCount: item.size, countStyle: .binary) + " · " + date.formatted())
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    } icon: { Image(systemName: item.dir ? "folder" : "arrow.down.doc") }
                }
            }
        }
        .navigationTitle(L("tb_files"))
        .toolbar {
            Button(L("fs_refresh"), systemImage: "arrow.clockwise") { Task { await load() } }
        }
        .disabled(busy)
        .task(id: path) { await load() }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.data]) { result in
            switch result {
            case .success(let url): pending = url; confirming = true
            case .failure(let error): message = error.localizedDescription
            }
        }
        .alert(L("fs_upload"), isPresented: $confirming, presenting: pending) { url in
            Button(L("dialog_cancel"), role: .cancel) {}
            Button(L("fs_upload")) { Task { await upload(url) } }
        } message: { url in Text(L("adb_upload_confirm", ip, path + "/" + url.lastPathComponent)) }
        .fileExporter(isPresented: $exporting, document: document, contentType: .data,
                      defaultFilename: filename) { result in
            document = nil
            if case .failure(let error) = result { message = error.localizedDescription }
        }
    }

    private func load() async {
        guard !busy else { return }
        busy = true; message = ""; items = []
        defer { busy = false }
        let adb = DirectADB(ip: ip)
        defer { adb.cancel() }
        do {
            items = try await adb.files(path)
            if items.isEmpty { message = L("fs_empty") }
        } catch { message = L("adb_error") }
    }

    private func download(_ item: ProjectorFile) async {
        guard !busy else { return }
        guard item.size <= DirectADB.transferLimit else { message = L("adb_size_error"); return }
        busy = true; message = L("fs_downloading", item.name)
        defer { busy = false }
        let adb = DirectADB(ip: ip)
        defer { adb.cancel() }
        do {
            let bytes = try await adb.download(path + "/" + item.name, size: item.size)
            message = ""; filename = item.name
            document = TransferDocument(bytes)
            exporting = true
        } catch { message = L("adb_error") }
    }

    private func upload(_ url: URL) async {
        guard !busy else { return }
        busy = true; message = L("fs_uploading")
        let adb = DirectADB(ip: ip)
        defer { adb.cancel() }
        do {
            let data = try await transferBytes(url)
            try await adb.upload(data, directory: path, name: url.lastPathComponent)
            busy = false
            await load()
        } catch {
            busy = false; message = error is CocoaError ? error.localizedDescription : L("adb_error")
        }
    }
}

func transferBytes(_ url: URL) async throws -> Data {
    try await Task.detached {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        var data = Data()
        while let part = try file.read(upToCount: 65536), !part.isEmpty {
            guard data.count + part.count <= DirectADB.transferLimit else { throw CocoaError(.fileReadTooLarge) }
            data.append(part)
        }
        return data
    }.value
}

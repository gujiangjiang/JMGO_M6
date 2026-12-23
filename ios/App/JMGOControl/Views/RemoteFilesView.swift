import SwiftUI
import UniformTypeIdentifiers
import JmgoRemoteCore

private struct TransferDocument: FileDocument {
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

/// 通过已配对的助手管理投影仪共享存储。用户显式选择导入、导出位置。
struct RemoteFilesView: View {
    let client: AgentClient
    private struct Listing: Decodable {
        let items: [Item]
    }
    private struct Item: Decodable {
        let name: String
        let dir: Bool
        let size: Int64
        let mtime: Int64
    }
    @State private var folders: [String] = []
    @State private var items: [Item] = []
    @State private var busy = false
    @State private var message = ""
    @State private var importing = false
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
            case .success(let url): Task { await upload(url) }
            case .failure(let error): message = error.localizedDescription
            }
        }
        .fileExporter(isPresented: $exporting, document: document, contentType: .data,
                      defaultFilename: filename) { result in
            document = nil
            if case .failure(let error) = result { message = error.localizedDescription }
        }
    }

    private func encode(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
    }

    private func load() async {
        guard !busy else { return }
        busy = true; message = ""; items = []
        defer { busy = false }
        let response = await client.read("/files?path=" + encode(path))
        guard !Task.isCancelled else { return }
        guard response.ok, let listing = try? JSONDecoder().decode(Listing.self, from: response.body) else {
            message = response.code == 403 ? L("tb_need_pin") : L("read_error")
            return
        }
        items = listing.items.filter { !["", ".", ".."].contains($0.name) && !$0.name.contains("/") }
        if items.isEmpty { message = L("fs_empty") }
    }

    private func download(_ item: Item) async {
        guard !busy else { return }
        busy = true; message = L("fs_downloading", item.name)
        defer { busy = false }
        let response = await client.read("/file?path=" + encode(path + "/" + item.name), timeout: 120)
        guard response.ok else { message = L("fs_fail", response.error ?? String(response.code)); return }
        message = ""; filename = item.name
        document = TransferDocument(response.body)
        exporting = true
    }

    private func upload(_ url: URL) async {
        guard !busy else { return }
        busy = true; message = L("fs_uploading")
        do {
            let data = try await Task.detached {
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                return try Data(contentsOf: url)
            }.value
            let endpoint = "/upload?path=" + encode(path) + "&name=" + encode(url.lastPathComponent)
            let response: AgentClient.Result = await withCheckedContinuation { continuation in
                client.post(endpoint, body: data) { continuation.resume(returning: $0) }
            }
            busy = false
            guard response.ok, response.json()?["ok"] as? Bool == true else {
                message = L("fs_fail", response.error ?? url.lastPathComponent); return
            }
            await load()
        } catch {
            busy = false; message = error.localizedDescription
        }
    }
}

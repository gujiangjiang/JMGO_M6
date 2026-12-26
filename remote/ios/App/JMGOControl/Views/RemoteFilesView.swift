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
    @EnvironmentObject private var device: RemoteDeviceModel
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
    @State private var copied: String?
    @State private var newName = ""
    @State private var renaming: ProjectorFile?
    @State private var deleting: ProjectorFile?
    private var path: String { (["/sdcard"] + folders).joined(separator: "/") }

    var body: some View {
        fileList
        .remoteList()
        .navigationTitle(L("tb_files"))
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(L("fs_refresh"), systemImage: "arrow.clockwise") { Task { await load() } }
            }
            ToolbarItem(placement: .topBarLeading) {
                Button(L("fs_paste"), systemImage: "doc.on.clipboard") {
                    if copied != nil { Task { await paste() } }
                }.disabled(copied == nil)
            }
        }
        .disabled(busy)
        .task(id: path) { await load() }
        .onChange(of: device.recovery) { _, _ in Task { await load() } }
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
        .alert(L("fs_delete"), isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
               presenting: deleting) { item in
            Button(L("dialog_cancel"), role: .cancel) { deleting = nil }
            Button(L("fs_delete"), role: .destructive) {
                let target = item; deleting = nil
                Task { await delete(target) }
            }
        } message: { item in Text(L("fs_confirm_delete", item.name)) }
        .alert(L("fs_rename"), isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } }),
               presenting: renaming) { item in
            TextField(L("fs_rename_hint"), text: $newName)
            Button(L("dialog_cancel"), role: .cancel) { renaming = nil }
            Button(L("fs_rename")) {
                let target = item; let name = newName
                renaming = nil; newName = ""
                Task { await renameTo(target, name: name) }
            }
        } message: { item in Text(L("fs_rename_title", item.name)) }
    }

    private var fileList: some View {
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
                fileRow(item)
            }
        }
    }

    private func metadata(_ item: ProjectorFile) -> String {
        let date = Date(timeIntervalSince1970: Double(item.mtime) / 1000)
        let size = ByteCountFormatter.string(fromByteCount: item.size, countStyle: .binary)
        return "\(size) · \(date.formatted())"
    }

    private func fileRow(_ item: ProjectorFile) -> some View {
        Button {
            if item.dir { folders.append(item.name) }
            else { Task { await download(item) } }
        } label: {
            Label {
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: item.name)
                    if !item.dir {
                        Text(metadata(item)).font(.caption).foregroundStyle(.secondary)
                    }
                }
            } icon: { Image(systemName: item.dir ? "folder" : "doc") }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(L("fs_delete"), systemImage: "trash", role: .destructive) { deleting = item }
            Button(L("fs_rename"), systemImage: "pencil") { rename(item) }
            Button(L("fs_copy"), systemImage: "doc.on.doc") { copy(item) }
        }
    }

    private func rename(_ item: ProjectorFile) {
        newName = item.name
        renaming = item
    }

    private func copy(_ item: ProjectorFile) {
        copied = path + "/" + item.name
        message = L("fs_copy_source", item.name)
    }

    private func renameTo(_ item: ProjectorFile, name: String) async {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != ".", trimmed != "..", !trimmed.contains("/"), trimmed != item.name else { return }
        guard !busy else { return }
        busy = true; message = ""
        let adb = DirectADB(ip: ip)
        defer { busy = false; adb.cancel() }
        do {
            try await adb.rename(path + "/" + item.name, to: path + "/" + trimmed)
            await refresh()
        } catch { message = L("adb_error") }
    }

    private func delete(_ item: ProjectorFile) async {
        guard !busy else { return }
        busy = true; message = ""
        let adb = DirectADB(ip: ip)
        defer { busy = false; adb.cancel() }
        do {
            try await adb.delete(path + "/" + item.name)
            await refresh()
        } catch { message = L("adb_error") }
    }

    private func paste() async {
        guard let src = copied, !busy else { return }
        let name = src.components(separatedBy: "/").last ?? ""
        guard !name.isEmpty else { return }
        busy = true; message = ""
        let adb = DirectADB(ip: ip)
        defer { busy = false; adb.cancel() }
        do {
            let srcDir = src.dropLast(name.count + 1)
            if path == srcDir {
                let dot = name.lastIndex(of: ".").map { name.distance(from: name.startIndex, to: $0) }
                let base = dot.map { String(name.prefix($0)) } ?? name
                let ext = dot.map { String(name.suffix(from: name.index(name.startIndex, offsetBy: $0))) } ?? ""
                var candidate = base + " (copy)" + ext
                var n = 2
                let existing = Set(try await adb.files(path).map(\.name))
                while existing.contains(candidate) {
                    candidate = base + " (copy \(n))" + ext; n += 1
                }
                try await adb.copy(src, to: path + "/" + candidate)
            } else {
                try await adb.copy(src, to: path + "/" + name)
            }
            copied = nil
            await refresh(success: L("fs_paste_done"))
        } catch { message = L("adb_error") }
    }

    private func load() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        await refresh()
    }

    private func refresh(success: String = "") async {
        message = ""; items = []
        let adb = DirectADB(ip: ip)
        defer { adb.cancel() }
        do {
            items = try await adb.files(path)
            message = items.isEmpty ? L("fs_empty") : success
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
            await refresh()
            busy = false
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

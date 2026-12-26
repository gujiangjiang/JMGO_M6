import SwiftUI
import UniformTypeIdentifiers
import JmgoRemoteCore
import UIKit

struct AdbAppsView: View {
    @EnvironmentObject private var device: RemoteDeviceModel
    let ip: String
    @State private var apps: [ProjectorPackage] = []
    @State private var meta: [String: AgentClient.AppMeta] = [:]
    @State private var filter = ""
    @State private var category = 0
    @State private var message = ""
    @State private var busy = false
    @State private var importing = false
    @State private var pending: URL?
    @State private var confirming = false
    @State private var revision = 0
    @EnvironmentObject private var settings: SettingsStore

    private var rows: [ProjectorPackage] {
        apps.filter { app in
            guard filter.isEmpty || app.id.localizedCaseInsensitiveContains(filter) ||
                    meta[app.id]?.label.localizedCaseInsensitiveContains(filter) == true else { return false }
            switch category {
            case 0: return !app.system
            case 1: return app.system
            case 2: return app.disabled
            default: return true
            }
        }
    }

    var body: some View {
        List {
            Picker(L("adb_apps"), selection: $category) {
                Text(L("adb_user")).tag(0)
                Text(L("adb_system")).tag(1)
                Text(L("adb_disabled")).tag(2)
                Text(L("adb_all")).tag(3)
            }.pickerStyle(.menu)
            Button(L("adb_install"), systemImage: "plus") { importing = true }
            if busy { ProgressView() }
            if !message.isEmpty { Text(message).foregroundStyle(.secondary) }
            ForEach(rows) { app in
                NavigationLink {
                    PackageDetails(ip: ip, app: app, meta: meta[app.id]) { revision += 1 }
                } label: {
                    HStack(spacing: 12) {
                        let m = meta[app.id]
                        if let b64 = m?.iconBase64, let data = Data(base64Encoded: b64),
                           let img = UIImage(data: data) {
                            Image(uiImage: img).resizable().frame(width: 34, height: 34)
                                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                        } else {
                            Image(systemName: "app.badge").resizable().frame(width: 34, height: 34)
                                .foregroundStyle(.secondary)
                        }
                        VStack(alignment: .leading) {
                            Text(verbatim: m?.label ?? app.id).lineLimit(1)
                            if m?.label != nil {
                                Text(verbatim: app.id).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                            if app.disabled { Text(L("adb_disabled")).font(.caption).foregroundStyle(.secondary) }
                        }
                    }
                }
            }
        }
        .remoteList()
        .navigationTitle(L("adb_apps"))
        .searchable(text: $filter, prompt: L("adb_filter"))
        .toolbar { Button(L("fs_refresh"), systemImage: "arrow.clockwise") { revision += 1 } }
        .disabled(busy)
        .onChange(of: device.recovery) { _, _ in revision += 1 }
        .task(id: revision) {
            busy = true
            let adb = DirectADB(ip: ip)
            defer { adb.cancel(); busy = false }
            do { apps = try await adb.packages(); if message == L("adb_error") { message = "" } }
            catch { if !Task.isCancelled { message = L("adb_error") } }
            if !Task.isCancelled {
                meta = await AgentClient(ip: ip, pin: settings.agentClientPin).appMeta()
            }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.data]) { result in
            guard let url = try? result.get(), url.pathExtension.lowercased() == "apk" else {
                message = L("tb_pick_fail"); return
            }
            pending = url; confirming = true
        }
        .alert(L("adb_install"), isPresented: $confirming, presenting: pending) { url in
            Button(L("dialog_cancel"), role: .cancel) {}
            Button(L("adb_install")) { Task { await install(url) } }
        } message: { url in Text(L("adb_install_confirm", ip, url.lastPathComponent)) }
    }

    private func install(_ url: URL) async {
        guard !busy else { return }
        busy = true; message = L("install_active", url.lastPathComponent)
        let adb = DirectADB(ip: ip)
        defer { adb.cancel(); busy = false }
        do {
            let data = try await transferBytes(url)
            try await adb.install(data)
            message = L("install_done"); revision += 1
        } catch { message = error is CocoaError ? error.localizedDescription : L("install_error") }
    }
}

private struct PackageDetails: View {
    let ip: String
    let app: ProjectorPackage
    let meta: AgentClient.AppMeta?
    let changed: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var fields: [String: String] = [:]
    @State private var busy = false
    @State private var failed = false
    @State private var action: PackageAction?
    @State private var confirming = false

    private func title(_ action: PackageAction) -> String {
        switch action {
        case .enable: return L("adb_enable")
        case .disable: return L("adb_disable")
        case .clear: return L("adb_clear")
        case .uninstall: return L("adb_uninstall")
        }
    }

    private func control(_ operation: PackageAction) -> some View {
        Button(title(operation), role: operation == .enable ? nil : .destructive) {
            action = operation; confirming = true
        }
    }

    var body: some View {
        List {
            Section {
                if let meta, meta.label != app.id {
                    LabeledContent(L("adb_name"), value: meta.label)
                }
                LabeledContent(L("adb_package"), value: app.id).textSelection(.enabled)
                LabeledContent(L("adb_version"), value: fields["versionName"] ?? "—")
                LabeledContent(L("adb_first"), value: fields["firstInstallTime"] ?? "—")
                LabeledContent(L("adb_updated"), value: fields["lastUpdateTime"] ?? "—")
                LabeledContent(L("adb_size"), value: fields["size"] ?? "—")
            }
            if busy { ProgressView() }
            if failed { Text(L("adb_error")) }
            if app.system || app.id.hasPrefix("com.gujiangjiang.jmgocontrol") {
                Text(L("adb_protected")).foregroundStyle(.secondary)
            } else {
                control(app.disabled ? .enable : .disable)
                control(.clear)
                control(.uninstall)
            }
        }
        .disabled(busy)
        .remoteList()
        .navigationTitle(L("adb_apps"))
        .task {
            busy = true
            let adb = DirectADB(ip: ip)
            defer { busy = false; adb.cancel() }
            do {
                let report = try await adb.details(app)
                var size: Int64 = 0
                for line in report.components(separatedBy: "\n") {
                    let pair = line.trimmingCharacters(in: .whitespaces).split(separator: "=", maxSplits: 1)
                    guard pair.count == 2 else { continue }
                    if pair[0] == "bytes" {
                        if let count = Int64(pair[1]), count > 0, count <= Int64.max - size { size += count }
                    } else { fields[String(pair[0])] = String(pair[1]) }
                }
                if size > 0 { fields["size"] = ByteCountFormatter.string(fromByteCount: size, countStyle: .binary) }
            } catch { failed = true }
        }
        .alert(L("adb_apps"), isPresented: $confirming, presenting: action) { operation in
            Button(L("dialog_cancel"), role: .cancel) {}
            Button(title(operation), role: operation == .enable ? nil : .destructive) {
                Task { await apply(operation) }
            }
        } message: { operation in Text(L("adb_confirm", title(operation), app.id, ip)) }
    }

    private func apply(_ operation: PackageAction) async {
        guard !busy else { return }
        busy = true
        let adb = DirectADB(ip: ip)
        defer { busy = false; adb.cancel() }
        do { try await adb.change(app, action: operation); changed(); dismiss() }
        catch { failed = true }
    }
}

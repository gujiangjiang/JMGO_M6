import Combine
import Foundation
import JmgoRemoteCore

@MainActor
final class RemoteDeviceModel: ObservableObject {
    @Published private(set) var session = RemoteSession(ip: "", name: "")
    @Published private(set) var connected = false
    @Published private(set) var checking = false
    @Published var link: ADBLink.Event = .restored
    @Published var recovery = 0
    @Published var padVisible = false
    @Published var navigationID = UUID()
    private var manualConnect = false

    func exitDevice() {
        revision += 1; manualConnect = true
        connected = false; checking = false; padVisible = false
        session = RemoteSession(ip: "", name: "")
        ADBLink.shared.select("")
        link = .restored; navigationID = UUID()
    }
    var ip: String { session.ip }
    var name: String { session.displayName }
    var hasDevice: Bool { !ip.isEmpty }
    private var revision = 0

    @Published private(set) var saved: [RemoteSession] = {
        let defaults = UserDefaults.standard
        if let data = defaults.data(forKey: "saved_devices"),
           let list = try? JSONDecoder().decode([RemoteSession].self, from: data) { return list }
        let legacy = AppSettings()
        return legacy.lastRemoteIP.isEmpty ? [] : [RemoteSession(ip: legacy.lastRemoteIP, name: legacy.lastRemoteName)]
    }()

    private func persist(_ settings: SettingsStore) {
        UserDefaults.standard.set(try? JSONEncoder().encode(saved), forKey: "saved_devices")
        settings.lastRemoteIP = ip
        settings.lastRemoteName = session.name
    }

    func forget(_ target: RemoteSession, settings: SettingsStore) {
        ADBLink.shared.forget(target.ip)
        saved.removeAll { $0.ip == target.ip }
        if ip == target.ip {
            revision += 1
            checking = false
            connected = false
            settings.agentClientPin = ""
            session = RemoteSession(ip: "", name: "")
        }
        persist(settings)
    }

    func restore(_ settings: SettingsStore) async {
        guard !manualConnect, !connected else { return }
        if !hasDevice, let last = saved.first(where: { $0.ip == settings.lastRemoteIP }) { session = last }
        guard hasDevice else { return }
        checking = true
        let expectedRevision = revision + 1
        let ok = await select(session, settings: settings, restoring: true)
        if checking && revision == expectedRevision {
            checking = false
            if !Task.isCancelled { connected = ok }
        }
    }

    func select(_ target: RemoteSession, settings: SettingsStore, restoring: Bool = false) async -> Bool {
        if !restoring { checking = false }
        revision += 1
        let current = revision
        let model: String? = await withCheckedContinuation { result in
            AnymoteClient.probe(ip: target.ip) { result.resume(returning: $0) }
        }
        guard let model, !Task.isCancelled, revision == current else { return false }
        let identity = await RemoteDiscovery.identify(ip: target.ip)
        guard !Task.isCancelled, revision == current else { return false }
        let name = model.isEmpty ? (identity?.model ?? target.name) : model
        let reported = identity?.sn ?? ""
        let next = RemoteSession(ip: target.ip, name: name, sn: reported.isEmpty ? target.sn : reported)
        // DHCP 将旧地址分配给另一台机器时，不自动切换控制目标。
        if restoring && !target.sn.isEmpty && !next.sn.isEmpty && target.sn != next.sn { return false }
        checking = false
        saved.remember(next)
        let sameDevice = !session.sn.isEmpty && session.sn == saved[0].sn
        if !sameDevice && (ip != next.ip || !session.sn.isEmpty) { settings.agentClientPin = "" }
        if !sameDevice && !session.sn.isEmpty { ADBLink.shared.forget(ip) }
        session = saved[0]
        manualConnect = false; link = .restored
        ADBLink.shared.select(session.ip)
        ADBLink.shared.remoteReady(session.ip)
        persist(settings)
        connected = true
        return true
    }
}

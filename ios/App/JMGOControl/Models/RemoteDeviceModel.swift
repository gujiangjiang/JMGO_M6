import Combine
import Foundation
import JmgoRemoteCore

@MainActor
final class RemoteDeviceModel: ObservableObject {
    @Published private(set) var session = RemoteSession(ip: "", name: "")
    @Published private(set) var connected = false
    @Published private(set) var checking = false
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
        saved.removeAll { $0.ip == target.ip }
        if ip == target.ip {
            revision += 1
            checking = false
            connected = false
            session = RemoteSession(ip: "", name: "")
        }
        persist(settings)
    }

    func restore(_ settings: SettingsStore) async {
        if !hasDevice, let last = saved.first(where: { $0.ip == settings.lastRemoteIP }) { session = last }
        guard hasDevice else { return }
        checking = true
        let current = revision
        let ok = await select(session, settings: settings)
        if current == revision {
            checking = false
            if !Task.isCancelled { connected = ok }
        }
    }

    func select(_ target: RemoteSession, settings: SettingsStore) async -> Bool {
        let current = revision
        let model: String? = await withCheckedContinuation { result in
            AnymoteClient.probe(ip: target.ip) { result.resume(returning: $0) }
        }
        guard let model, !Task.isCancelled else { return false }
        let identity = await RemoteDiscovery.identify(ip: target.ip)
        guard !Task.isCancelled, revision == current else { return false }
        revision += 1
        checking = false
        let name = model.isEmpty ? (identity?.model ?? target.name) : model
        saved.remember(RemoteSession(ip: target.ip, name: name, sn: identity?.sn ?? target.sn))
        session = saved[0]
        persist(settings)
        connected = true
        return true
    }
}

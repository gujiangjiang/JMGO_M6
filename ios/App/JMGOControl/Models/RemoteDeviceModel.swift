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

    func restore(_ settings: SettingsStore) async {
        if !hasDevice {
            session = RemoteSession(ip: settings.lastRemoteIP, name: settings.lastRemoteName)
        }
        guard hasDevice else { return }
        revision += 1
        let current = revision
        checking = true
        let ok = await Self.test(ip)
        guard revision == current else { return }
        checking = false
        if !Task.isCancelled { connected = ok }
    }

    func select(_ target: RemoteSession, settings: SettingsStore) async -> Bool {
        let ok = await Self.test(target.ip)
        guard ok, !Task.isCancelled else { return false }
        revision += 1
        checking = false
        session = target
        settings.lastRemoteIP = target.ip
        settings.lastRemoteName = target.name
        connected = true
        return true
    }

    private static func test(_ ip: String) async -> Bool {
        await withCheckedContinuation { result in
            AnymoteClient.test(ip: ip) { result.resume(returning: $0) }
        }
    }
}

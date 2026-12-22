import SwiftUI

@main
struct JMGOControlApp: App {
    @StateObject private var device = RemoteDeviceModel()
    @StateObject private var settings = SettingsStore(AppSettings())

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(device)
                .environmentObject(settings)
                .tint(Design.accent)
        }
    }
}

/// 轻量包装，把 AppSettings 暴露给 SwiftUI 环境（读写即触发刷新）。
@MainActor
final class SettingsStore: ObservableObject {
    private let base: AppSettings
    init(_ base: AppSettings) { self.base = base }

    var lastRemoteIP: String {
        get { base.lastRemoteIP }
        set { base.lastRemoteIP = newValue; objectWillChange.send() }
    }
    var lastRemoteName: String {
        get { base.lastRemoteName }
        set { base.lastRemoteName = newValue; objectWillChange.send() }
    }
    var agentClientPin: String {
        get { base.agentClientPin }
        set { base.agentClientPin = newValue; objectWillChange.send() }
    }
}

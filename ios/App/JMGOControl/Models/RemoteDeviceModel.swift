import Foundation
import Combine

/// 遥控设备会话状态（ObservableObject，供多个视图共享）。
/// 对应 Android 端 `remote/session/RemoteSession.kt` 与主界面设备状态。
@MainActor
final class RemoteDeviceModel: ObservableObject {

    @Published var ip: String = ""
    @Published var name: String = ""
    @Published var deviceReachable: Bool?
    @Published var checking = false

    /// 便捷：有有效 IP。
    var hasDevice: Bool { !ip.isEmpty }

    /// 生成会话（供工具框使用）。
    var session: RemoteSession { RemoteSession(ip: ip, name: name) }

    func load(from settings: AppSettings) {
        ip = settings.lastRemoteIP
        name = settings.lastRemoteName
    }

    func save(to settings: AppSettings) {
        settings.lastRemoteIP = ip
        settings.lastRemoteName = name
    }

    /// 异步连通性测试（Anymote 端口 9005 收到 sysconfig 即视为可达）。
    func refreshReachability() {
        guard hasDevice, !checking else { return }
        checking = true
        deviceReachable = nil
        Task {
            let ok = await withCheckedContinuation { cont in
                AnymoteClient.test(ip: ip) { cont.resume(returning: $0) }
            }
            checking = false
            deviceReachable = ok
        }
    }
}

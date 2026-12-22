import Foundation

/// 应用级设置（UserDefaults，对应 Android 端 `core/AppPrefs.kt` 的遥控部分）。
final class AppSettings {
    private let defaults = UserDefaults.standard

    /// 最近连接的设备 IP。
    var lastRemoteIP: String {
        get { defaults.string(forKey: "last_remote_ip") ?? "" }
        set { defaults.set(newValue, forKey: "last_remote_ip") }
    }

    /// 最近连接的设备名。
    var lastRemoteName: String {
        get { defaults.string(forKey: "last_remote_name") ?? "" }
        set { defaults.set(newValue, forKey: "last_remote_name") }
    }

    /// 远程助手 PIN（连接投影仪 Agent 时使用，一次保存）。
    var agentClientPin: String {
        get { defaults.string(forKey: "agent_client_pin") ?? "" }
        set { defaults.set(newValue, forKey: "agent_client_pin") }
    }
}

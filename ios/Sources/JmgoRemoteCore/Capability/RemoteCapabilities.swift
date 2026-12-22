import Foundation

/// 投影仪遥控能力探测（基于设备端 GoogleRemote / com.softwinner.tvremoteserver 的判据）。
/// 对应 Android 端 `remote/pad/RemoteCapabilities.kt`。
public enum RemoteCapabilities {

    /// 对焦能力判断。
    /// - Parameters:
    ///   - model: 发现响应中的 model（ro.product.model）或 sysconfig.product_model
    ///   - device: sysconfig.device（ro.product.device）；未知时传 nil/空串
    public static func isFocusSupported(model: String?, device: String?) -> Bool {
        let dev = device?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !dev.isEmpty {
            // 与设备端 isSupportFocus() 对 mDevice + board(mt5863) 的判断保持一致
            if dev.contains("C50") || dev.contains("C30") ||
                dev == "JmGO_M6_INT" || dev == "JmGO_M6" ||
                dev.contains("1895") || dev.contains("P1") ||
                dev.contains("mt5863") {
                return false
            }
            return true
        }
        let m = model?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !m.isEmpty {
            // 尚未收到 sysconfig 时按 model 保守预判（仅精确命中 M6 系列/平台名）
            if m == "JmGO_M6" || m == "JmGO_M6_INT" || m.contains("mt5863") { return false }
        }
        return true
    }
}

package com.gujiangjiang.jmgocontrol.remote.pad

/**
 * 投影仪遥控能力探测（基于设备端 GoogleRemote / com.softwinner.tvremoteserver 的判据）。
 *
 * 设备端 CommandDispatcher.isSupportFocus() 决定是否处理 Anymote 的
 * KEYCODE_FOCUS_LEFT(601) / KEYCODE_FOCUS_RIGHT(602) 对焦键：
 *
 *   support = true
 *   if (ro.product.device 包含 "C50"/"C30"/"1895"/"P1"，或等于 "JmGO_M6_INT"/"JmGO_M6") support = false
 *   if (ro.board.platform 包含 "mt5863") support = false
 *
 * 协议没有直接暴露 ro.board.platform，但 M6 的 sysconfig.device（ro.product.device）为
 * "JmGO_mt5863_64_n"，包含 "mt5863"，可据此判定。
 * 判定原则：只有在能确认命中上述条件时才判定为“不支持”（置灰并拦截）；
 * 未知/其它机型默认按支持处理，避免误伤其他坚果投影仪的手动/电动调焦型号。
 */
object RemoteCapabilities {

    /**
     * 对焦能力判断。
     * @param model  发现响应中的 model（ro.product.model）或 sysconfig.product_model
     * @param device sysconfig.device（ro.product.device）；未知时传 null/空串
     */
    fun isFocusSupported(model: String?, device: String?): Boolean {
        val dev = device?.trim().orEmpty()
        if (dev.isNotEmpty()) {
            // 与设备端 isSupportFocus() 对 mDevice + board(mt5863) 的判断保持一致
            if (dev.contains("C50") || dev.contains("C30") ||
                dev == "JmGO_M6_INT" || dev == "JmGO_M6" ||
                dev.contains("1895") || dev.contains("P1") ||
                dev.contains("mt5863")
            ) {
                return false
            }
            return true
        }
        val m = model?.trim().orEmpty()
        if (m.isNotEmpty()) {
            // 尚未收到 sysconfig 时按 model 保守预判（仅精确命中 M6 系列/平台名）
            if (m == "JmGO_M6" || m == "JmGO_M6_INT" || m.contains("mt5863")) return false
        }
        return true
    }
}

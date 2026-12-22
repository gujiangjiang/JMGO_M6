package com.gujiangjiang.jmgocontrol.systemapi

import android.content.Context
import android.content.ServiceConnection

/**
 * SettingService 动态绑定客户端。
 *
 * 「语言和输入法 / 电源管理 / 系统升级 / 一键清理」四个页面此前各自复制了一份
 * `withSetting { api -> ... }` + `conn` 字段 + `onDestroy` 解绑的样板。这里收拢为
 * 一个可复用的绑定助手：
 *
 * ```
 * val sb = SettingBinder(this)
 * sb.use { api -> api?.hasUpdate() }
 * ...
 * sb.close()   // 通常在 onDestroy 里调用
 * ```
 *
 * `close()` 是幂等的；重复调用不抛异常。
 */
class SettingBinder(context: Context) {

    private var conn: ServiceConnection? = null
    private val ctx = context.applicationContext

    /** 绑定并在回调里拿到 [SettingApi]（失败/断开时为 null）。 */
    fun use(onReady: (SettingApi?) -> Unit) {
        val c = SettingApi.bind(ctx) { api -> onReady(api) }
        conn = c
    }

    /** 幂等解绑。 */
    fun close() {
        val c = conn
        conn = null
        if (c != null) {
            runCatching { ctx.unbindService(c) }
        }
    }
}

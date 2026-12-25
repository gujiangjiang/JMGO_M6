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
    private val ctx by lazy { context.applicationContext }
    private val handler = android.os.Handler(android.os.Looper.getMainLooper())
    private var generation = 0

    /** 绑定并在回调里拿到 [SettingApi]（失败/断开时为 null）。 */
    fun use(onReady: (SettingApi?) -> Unit) {
        close()
        val request = generation
        // 每次绑定只交付一次，服务重连不能重复执行清理、重启或恢复出厂。
        fun complete(api: SettingApi?) {
            if (generation != request) return
            generation++
            handler.removeCallbacksAndMessages(null)
            onReady(api)
        }
        handler.postDelayed({ complete(null) }, 6000)
        conn = SettingApi.bind(ctx) { api -> handler.post { complete(api) } }
    }

    /** 幂等解绑。 */
    fun close() {
        generation++
        handler.removeCallbacksAndMessages(null)
        val c = conn
        conn = null
        if (c != null) {
            runCatching { ctx.unbindService(c) }
        }
    }
}

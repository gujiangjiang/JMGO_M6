package com.gujiangjiang.jmgocontrol.systemapi

import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.ServiceConnection
import android.os.IBinder
import android.os.Parcel
import android.util.Log

/**
 * com.jmgo.systemapi.SettingService（AIDL: com.jmgo.systemapi.ISettings）的动态绑定客户端。
 *
 * 事务码与签名来自 `apks/SystemApi.apk` 反编译的 `ISettings$Stub$Proxy`
 * （逐方法 `transact()` 的 `const/16` 常量，见 docs/settings-inventory.md §4）。
 * 服务端运行在 `sharedUserId=android.uid.system` 进程，清理缓存/清理任务/还原出厂等
 * 由服务端以系统权限执行，调用方（本 App）无需系统权限即可使用。
 */
class SettingApi private constructor(private val binder: IBinder) {

    private fun call(code: Int, writer: (Parcel) -> Unit, reader: (Parcel) -> Unit): Boolean {
        val data = Parcel.obtain()
        val reply = Parcel.obtain()
        return try {
            data.writeInterfaceToken(IFACE)
            writer(data)
            if (!binder.transact(code, data, reply, 0)) return false
            reply.readException()
            reader(reply)
            true
        } catch (t: Throwable) {
            Log.w(TAG, "transact tx$code failed: ${t.message}")
            false
        } finally {
            reply.recycle()
            data.recycle()
        }
    }

    // ---------- 系统升级 / OTA ----------

    /** 在线检测是否有新版本（返回服务器下发的升级信息字符串，无更新则空） */
    fun hasUpdate(): String? {
        var out: String? = null
        call(TX_HAS_UPDATE, {}, { out = it.readString() })
        return out
    }

    /** 用本地升级包路径触发 OTA（返回 int 结果码） */
    fun updateOta(path: String): Int {
        var out = -1
        call(TX_UPDATE_OTA, { it.writeString(path) }, { out = it.readInt() })
        return out
    }

    // ---------- 还原出厂 / 关机 / 重启 ----------

    fun restoreFactory() = call(TX_RESTORE_FACTORY, {}, {})

    fun shutdonw() = call(TX_SHUTDOWN, {}, {})

    fun reStart() = call(TX_RE_START, {}, {})

    // ---------- 一键清理 ----------

    fun clearAllAppCache() = call(TX_CLEAR_ALL_APP_CACHE, {}, {})

    fun cleanAllTask() = call(TX_CLEAN_ALL_TASK, {}, {})

    /** 查询缓存总量（String，由服务端拼接） */
    fun queryToatalCache(): String? {
        var out: String? = null
        call(TX_QUERY_TOTAL_CACHE, {}, { out = it.readString() })
        return out
    }

    /** 需要清理缓存的应用数量（float） */
    fun countNeedClearAppBili(): Float {
        var out = 0f
        call(TX_COUNT_NEED_CLEAR, {}, { out = it.readFloat() })
        return out
    }

    // ---------- 语言 / 输入法 ----------

    fun setLanguage(lang: String, country: String) =
        call(TX_SET_LANGUAGE, { it.writeString(lang); it.writeString(country) }, {})

    fun setInputMethod(pkg: String) = call(TX_SET_INPUT_METHOD, { it.writeString(pkg) }, {})

    // ---------- 其它杂项 ----------

    fun setWifiApEnable(enabled: Boolean): Boolean {
        var out = false
        call(TX_SET_WIFI_AP_ENABLE, { it.writeInt(if (enabled) 1 else 0) }, { out = it.readInt() != 0 })
        return out
    }

    fun enableAdb(): Boolean {
        var out = false
        call(TX_ENABLE_ADB, {}, { out = it.readInt() != 0 })
        return out
    }

    companion object {
        private const val TAG = "SettingApi"
        private const val IFACE = "com.jmgo.systemapi.ISettings"

        // ISettings 事务码（见 docs/settings-inventory.md §4）
        const val TX_SET_LANGUAGE = 1
        const val TX_RESTORE_FACTORY = 2
        const val TX_GET_MAC_ADDRESS = 3
        const val TX_CLEAR_APP_MEMORY = 6
        const val TX_HAS_UPDATE = 7
        const val TX_UPDATE_OTA = 8
        const val TX_SET_INPUT_METHOD = 9
        const val TX_SHUTDOWN = 12
        const val TX_RE_START = 20
        const val TX_SET_TIME_ZONE = 21
        const val TX_KILL_BACKGROUND_PROCESSES = 22
        const val TX_ENABLE_ADB = 23
        const val TX_FORMAT_SDCARD = 24
        const val TX_SET_ETH_ENABLE = 25
        const val TX_SET_COMPONENT_ENABLE = 29
        const val TX_CLEAR_ALL_APP_CACHE = 33
        const val TX_QUERY_TOTAL_CACHE = 34
        const val TX_COUNT_NEED_CLEAR = 35
        const val TX_SET_WIFI_AP_ENABLED = 37
        const val TX_SET_STATIC_IP = 38
        const val TX_CLEAN_ALL_TASK = 42
        const val TX_SET_LAUNCHER = 46
        const val TX_GET_LAUNCHER = 47
        const val TX_SET_DATA_ENABLE = 52
        const val TX_SET_WIFI_AP_ENABLE = 55

        /**
         * 绑定 SettingService。`onReady` 在绑定线程回调；失败或断开回调 null。
         * 返回 ServiceConnection，由调用方在生命周期结束时解绑。
         */
        fun bind(context: Context, onReady: (SettingApi?) -> Unit): ServiceConnection {
            val conn = object : ServiceConnection {
                override fun onServiceConnected(name: ComponentName?, binder: IBinder?) {
                    onReady(if (binder != null) SettingApi(binder) else null)
                }

                override fun onServiceDisconnected(name: ComponentName?) {
                    onReady(null)
                }

                override fun onNullBinding(name: ComponentName) = onReady(null)
                override fun onBindingDied(name: ComponentName) = onReady(null)
            }
            try {
                val ok = context.bindService(
                    Intent("com.jmgo.systemapi.SettingService")
                        .setPackage("com.jmgo.systemapi"),
                    conn,
                    Context.BIND_AUTO_CREATE
                )
                if (!ok) onReady(null)
            } catch (t: Throwable) {
                onReady(null)
            }
            return conn
        }
    }
}

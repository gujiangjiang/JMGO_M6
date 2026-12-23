package com.gujiangjiang.jmgocontrol.holatek

/**
 * android.app.HolatekOSManager 反射封装（坚果定制系统服务）。
 *
 * 注意：系统服务名 "holatekos_mananger" 有一个拼写错误（mananger），
 * 这是官方固件原样，必须照抄。该类位于 boot 类路径（boot.oat），
 * 编译期不可直接引用，因此使用反射。
 *
 * 命令表见仓库 docs/settings-api.md 与 artifacts/settings/holatek-commands.txt。
 */
class HolatekApi private constructor(
    private val svc: Any,
    private val methods: Map<String, java.lang.reflect.Method>
) {

    private fun invoke(name: String, vararg args: Any?): Any? {
        val m = methods[name] ?: return null
        return try {
            m.invoke(svc, *args)
        } catch (t: Throwable) {
            null
        }
    }

    fun get(service: Int, cmd: Int): Int? = invoke("get", service, cmd) as? Int

    fun set(service: Int, cmd: Int, value: Int): Int? {
        if (isM6 && service == HolatekCmd.SVC_DLP && (cmd == HolatekCmd.LUMINANCE || cmd == HolatekCmd.FAN_SPEED)) {
            if (!supportsM6Modes || value !in 0..3 || (get(service, cmd) ?: -1) !in 0..3) return null
        }
        return invoke("set", service, cmd, value) as? Int
    }

    fun getString(service: Int, cmd: Int): String? = invoke("getString", service, cmd) as? String

    fun setString(service: Int, cmd: Int, value: String): Int? =
        invoke("setString", service, cmd, value) as? Int

    fun getArray(service: Int, cmd: Int): IntArray? = invoke("getArray", service, cmd) as? IntArray

    fun setArray(service: Int, cmd: Int, value: IntArray): Int? =
        invoke("setArray", service, cmd, value) as? Int

    fun min(cmd: Int): Int? = invoke("getParametersMin", cmd) as? Int

    fun max(cmd: Int): Int? = invoke("getParametersMax", cmd) as? Int

    companion object {
        val isM6 = android.os.Build.MODEL == "JmGO_M6"
        val supportsM6Modes = isM6 && android.os.Build.VERSION.INCREMENTAL == "1.0.53"
        const val SERVICE_NAME = "holatekos_mananger"

        fun create(context: android.content.Context): HolatekApi? {
            val svc = try {
                context.getSystemService(SERVICE_NAME)
            } catch (t: Throwable) {
                null
            } ?: return null
            val cls = try {
                Class.forName("android.app.HolatekOSManager")
            } catch (t: Throwable) {
                return null
            }
            val map = HashMap<String, java.lang.reflect.Method>()
            fun add(name: String, vararg params: Class<*>) {
                try {
                    map[name] = cls.getMethod(name, *params)
                } catch (t: Throwable) {
                    // 个别方法缺失不影响其它功能
                }
            }
            val i = Int::class.javaPrimitiveType!!
            add("get", i, i)
            add("set", i, i, i)
            add("getString", i, i)
            add("setString", i, i, String::class.java)
            add("getArray", i, i)
            add("setArray", i, i, IntArray::class.java)
            add("getParametersMin", i)
            add("getParametersMax", i)
            if (map.isEmpty()) return null
            return HolatekApi(svc, map)
        }
    }
}

package com.gujiangjiang.jmgocontrol.core

import com.gujiangjiang.jmgocontrol.remote.connect.RemoteDiscovery.RemoteDevice
import org.json.JSONArray
import org.json.JSONObject
import android.content.Context
import android.content.SharedPreferences

class AppPrefs(context: Context) {

    private val sp: SharedPreferences =
        context.getSharedPreferences("jmgo_control", Context.MODE_PRIVATE)

    var mode: String
        get() = sp.getString(KEY_MODE, MODE_UNSET) ?: MODE_UNSET
        set(v) {
            sp.edit().putString(KEY_MODE, v).apply()
        }

    var labUnlocked: Boolean
        get() = sp.getBoolean(KEY_LAB, false)
        set(v) {
            sp.edit().putBoolean(KEY_LAB, v).apply()
        }

    var brightnessFloor: Int
        get() = sp.getInt(KEY_BRI_FLOOR, DEFAULT_BRI_FLOOR)
        set(v) {
            sp.edit().putInt(KEY_BRI_FLOOR, v.coerceIn(0, 50)).apply()
        }

    var agentEnabled: Boolean
        get() = sp.getBoolean(KEY_AGENT, true)
        set(v) {
            sp.edit().putBoolean(KEY_AGENT, v).apply()
        }

    /** 界面语言：system / zh / en */
    var lang: String
        get() = sp.getString(KEY_LANG, LANG_SYSTEM) ?: LANG_SYSTEM
        set(v) {
            sp.edit().putString(KEY_LANG, v).apply()
        }

    var lastRemoteIp: String
        get() = sp.getString(KEY_LAST_IP, "") ?: ""
        set(v) {
            sp.edit().putString(KEY_LAST_IP, v).apply()
        }

    var lastRemoteName: String
        get() = sp.getString(KEY_LAST_NAME, "") ?: ""
        set(v) {
            sp.edit().putString(KEY_LAST_NAME, v).apply()
        }

    val savedDevices: List<RemoteDevice>
        get() {
            val items = runCatching { JSONArray(sp.getString("saved_devices", "[]") ?: "[]") }.getOrDefault(JSONArray())
            return (0 until items.length()).mapNotNull { index ->
                val item = items.optJSONObject(index) ?: return@mapNotNull null
                RemoteDevice(item.optString("ip"), item.optString("model"), "", item.optString("sn"))
            }.ifEmpty {
                if (lastRemoteIp.isBlank()) emptyList() else listOf(RemoteDevice(lastRemoteIp, lastRemoteName, "", ""))
            }
        }

    fun remember(device: RemoteDevice, restoring: Boolean = false): Boolean {
        val saved = savedDevices
        val serial = device.sn.trim().uppercase().takeUnless {
            it in listOf("UNKNOWN", "NULL", "N/A", "-") || it.all { c -> c == '0' }
        } ?: saved.firstOrNull { it.ip == device.ip }?.sn.orEmpty()
        val previous = saved.firstOrNull { it.ip == lastRemoteIp }
        if (previous != null) {
            val sameDevice = if (previous.sn.isNotEmpty()) previous.sn == serial else previous.ip == device.ip
            if (restoring && !sameDevice) return false
            if (!sameDevice) agentClientPin = ""
        }
        val others = saved.filterNot { it.ip == device.ip || (serial.isNotEmpty() && it.sn == serial) }
        store(listOf(device.copy(sn = serial)) + others, device.ip, device.model)
        return true
    }

    fun forget(ip: String) {
        val current = ip == lastRemoteIp
        if (current) agentClientPin = ""
        store(savedDevices.filterNot { it.ip == ip }, if (current) "" else lastRemoteIp, if (current) "" else lastRemoteName)
    }

    private fun store(devices: List<RemoteDevice>, ip: String, name: String) {
        val items = JSONArray()
        devices.forEach { items.put(JSONObject().put("ip", it.ip).put("model", it.model).put("sn", it.sn)) }
        sp.edit().putString("saved_devices", items.toString()).putString(KEY_LAST_IP, ip)
            .putString(KEY_LAST_NAME, name).apply()
    }

    /** 手机端保存的 Agent PIN（连接投影仪远程助手时使用） */
    var agentClientPin: String
        get() = sp.getString(KEY_AGENT_CLIENT_PIN, "") ?: ""
        set(v) {
            sp.edit().putString(KEY_AGENT_CLIENT_PIN, v).apply()
        }

    /** 远程助手 PIN（首次访问时自动生成 6 位数字） */
    val agentPin: String
        get() {
            var p = sp.getString(KEY_AGENT_PIN, "") ?: ""
            if (p.isEmpty()) {
                p = (100000 + (Math.random() * 900000).toInt()).toString()
                sp.edit().putString(KEY_AGENT_PIN, p).apply()
            }
            return p
        }

    fun regenerateAgentPin(): String {
        val p = (100000 + (Math.random() * 900000).toInt()).toString()
        sp.edit().putString(KEY_AGENT_PIN, p).apply()
        return p
    }

    companion object {
        const val MODE_UNSET = "unset"
        const val MODE_LOCAL = "local"
        const val MODE_REMOTE = "remote"
        const val DEFAULT_BRI_FLOOR = 8
        const val LANG_SYSTEM = "system"
        const val LANG_ZH = "zh"
        const val LANG_EN = "en"

        private const val KEY_MODE = "mode"
        private const val KEY_LAB = "lab_unlocked"
        private const val KEY_BRI_FLOOR = "brightness_floor"
        private const val KEY_AGENT = "agent_enabled"
        private const val KEY_LAST_IP = "last_remote_ip"
        private const val KEY_LAST_NAME = "last_remote_name"
        private const val KEY_AGENT_PIN = "agent_pin"
        private const val KEY_AGENT_CLIENT_PIN = "agent_client_pin"
        private const val KEY_LANG = "lang"
    }
}

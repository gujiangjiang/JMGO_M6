package com.gujiangjiang.jmgocontrol.core

import android.content.Context
import android.content.SharedPreferences

class AppPrefs(context: Context) {

    private val sp: SharedPreferences =
        context.getSharedPreferences("jmgo_control", Context.MODE_PRIVATE)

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
        const val DEFAULT_BRI_FLOOR = 8
        const val LANG_SYSTEM = "system"
        const val LANG_ZH = "zh"
        const val LANG_EN = "en"

        private const val KEY_LAB = "lab_unlocked"
        private const val KEY_BRI_FLOOR = "brightness_floor"
        private const val KEY_AGENT = "agent_enabled"
        private const val KEY_AGENT_PIN = "agent_pin"
        private const val KEY_LANG = "lang"
    }
}

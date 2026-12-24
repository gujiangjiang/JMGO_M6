package com.gujiangjiang.jmgocontrol.remote.toolbox

import android.os.Bundle
import android.widget.*
import androidx.appcompat.app.AlertDialog
import com.gujiangjiang.jmgocontrol.R
import com.gujiangjiang.jmgocontrol.core.AppPrefs
import com.gujiangjiang.jmgocontrol.core.BaseActivity
import com.gujiangjiang.jmgocontrol.remote.adb.AdbCommands
import com.gujiangjiang.jmgocontrol.remote.adb.AdbTool
import com.gujiangjiang.jmgocontrol.remote.adb.DirectAdb
import com.gujiangjiang.jmgocontrol.remote.session.RemoteSession
import com.gujiangjiang.jmgocontrol.threading.onUi

class ProjectorSettingsActivity : BaseActivity() {
    private lateinit var ip: String
    private lateinit var rows: LinearLayout
    private lateinit var status: TextView
    private var busy = false
    private var values = emptyMap<String, Int>()
    private var boot = emptyMap<String, Boolean>()

    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        ip = RemoteSession.fromExtras(intent.getStringExtra("ip"), intent.getStringExtra("name"), AppPrefs(this)).ip
        val root = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        val pad = (16 * resources.displayMetrics.density).toInt()
        root.setPadding(pad, pad, pad, pad)
        root.addView(TextView(this).apply { text = getString(R.string.m6_controls) + " · " + ip; textSize = 18f })
        status = TextView(this)
        root.addView(status)
        rows = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        root.addView(ScrollView(this).apply { addView(rows) })
        setContentView(root)
        render(); request()
    }

    /**
     * 单个 ADB 连接内完成「写入 + 按需回读」，避免每次修改都重开连接与全量读取：
     * - 写设置项后只回读 settings（不再顺带读取自启动列表，后者依赖慢速 dumpsys）；
     * - 切换自启动项后只回读自启动列表；
     * - 打开页面不读任何状态。
     */
    private fun request(refreshSettings: Boolean = true, refreshBoot: Boolean = false, action: (DirectAdb) -> Unit = {}) {
        if (busy) return
        busy = true; status.setText(R.string.tb_working)
        Thread {
            val outcome = runCatching {
                DirectAdb(ip).use { adb ->
                    val actionError = runCatching { action(adb) }.exceptionOrNull()
                    val settings = if (refreshSettings) runCatching { AdbTool.settings(adb) }.getOrNull() else null
                    val boot = if (refreshBoot) runCatching { AdbTool.startup(adb) }.getOrNull() else null
                    Triple(actionError, settings, boot)
                }
            }
            onUi(this) {
                busy = false
                val t = outcome.getOrNull()
                val ok = t != null && (t.second != null || !refreshSettings) && (t.third != null || !refreshBoot)
                if (ok) {
                    if (t!!.second != null) values = t.second
                    if (t.third != null) this.boot = t.third
                }
                status.setText(if (ok && t!!.first == null) R.string.adb_done else R.string.m6_failed)
                render()
            }
        }.start()
    }

    private fun render() {
        rows.removeAllViews()
        fun note(label: Int) = rows.addView(TextView(this).apply {
            setText(label); setTextColor(getColor(R.color.text_secondary)); setPadding(0, 18, 0, 10)
        })
        fun button(label: String, click: () -> Unit) = rows.addView(Button(this).apply {
            text = label; isAllCaps = false; setOnClickListener { if (!busy) click() }
        })
        fun confirm(message: String, action: (DirectAdb) -> Unit) {
            AlertDialog.Builder(this).setTitle(ip).setMessage(message).setNegativeButton(R.string.dialog_cancel, null)
                .setPositiveButton(R.string.dialog_ok) { _, _ -> request(action = action) }.show()
        }
        button(getString(R.string.fs_refresh)) { request() }
        note(R.string.m6_read)
        val toggle = listOf(getString(R.string.off), getString(R.string.on))
        fun control(key: String, name: String, labels: List<String>) {
            val value = values[key] ?: return
            val options = AdbCommands.controls.getValue(key).second
            val index = options.indexOf(value)
            if (index < 0 || labels.size != options.size) {
                rows.addView(TextView(this).apply { text = "$name · $value" })
                return
            }
            button("$name · ${labels.getOrNull(index) ?: value}") {
                AlertDialog.Builder(this).setTitle(name).setSingleChoiceItems(labels.toTypedArray(), index) { d, i ->
                    d.dismiss()
                    if (i != index) confirm("$name → ${labels[i]}") { AdbTool.adjust(it, key, options[i]) }
                }.setNegativeButton(R.string.dialog_cancel, null).show()
            }
        }
        control("lamp", getString(R.string.tb_brightness), getString(R.string.m6_lamp_modes).split('|'))
        control("fan", getString(R.string.sys_fan), listOf(getString(R.string.fan_auto)) + (1..3).map { getString(R.string.fan_level, it) })
        control("sound", getString(R.string.m6_sound), getString(R.string.m6_modes).split('|'))
        control("spdif", "SPDIF", listOf("PCM", "RAW", "SPDIF", "HDMI"))
        control("output", getString(R.string.m6_output), getString(R.string.m6_channels).split('|'))
        control("source", getString(R.string.m6_source), getString(R.string.m6_sources).split('|'))
        control("dream", getString(R.string.m6_dream), toggle)
        control("sleep", getString(R.string.m6_sleep), toggle)
        control("dock", getString(R.string.m6_dock), toggle)
        note(R.string.m6_theme_note)
        note(R.string.m6_boot); note(R.string.m6_boot_note)
        for ((id, enabled) in boot.toSortedMap()) {
            button("$id · ${toggle[if (enabled) 1 else 0]}") {
                confirm("${getString(R.string.m6_boot)} → ${toggle[if (enabled) 0 else 1]}\n$id\n${getString(R.string.m6_boot_note)}") {
                    AdbTool.setStartup(it, id, !enabled)
                }
            }
        }
        note(R.string.m6_pages); note(R.string.m6_pages_note)
        for ((key, label) in mapOf("update" to R.string.sys_update, "wifi" to R.string.sys_wifi,
            "pair" to R.string.m6_pair, "launcher" to R.string.m6_launcher, "cast" to R.string.m6_cast,
            "language" to R.string.m6_language, "keyboard" to R.string.m6_keyboard)) {
            button(getString(label)) { request(refreshSettings = false, refreshBoot = false) { AdbTool.openPage(it, key) } }
        }
    }
}

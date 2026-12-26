package com.gujiangjiang.jmgocontrol.remote.toolbox

import com.google.android.material.dialog.MaterialAlertDialogBuilder
import android.os.Bundle
import android.widget.LinearLayout
import android.widget.TextView
import com.gujiangjiang.jmgocontrol.R
import com.gujiangjiang.jmgocontrol.core.AppPrefs
import com.gujiangjiang.jmgocontrol.core.BaseActivity
import com.gujiangjiang.jmgocontrol.remote.adb.AdbCommands
import com.gujiangjiang.jmgocontrol.remote.adb.AdbTool
import com.gujiangjiang.jmgocontrol.remote.adb.DirectAdb
import com.gujiangjiang.jmgocontrol.remote.session.RemoteSession
import com.gujiangjiang.jmgocontrol.threading.onUi
import com.gujiangjiang.jmgocontrol.ui.RowBuilder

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
        root.addView(TextView(this).apply {
            text = getString(R.string.m6_controls) + " · " + ip
            setTextColor(getColor(R.color.text_primary))
            textSize = 22f; typeface = android.graphics.Typeface.DEFAULT_BOLD
            setPadding(0, 0, 0, (4 * resources.displayMetrics.density).toInt())
        })
        status = TextView(this).apply {
            setTextColor(getColor(R.color.text_secondary)); textSize = 12f
            setPadding(0, 0, 0, (8 * resources.displayMetrics.density).toInt())
        }
        root.addView(status)
        rows = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        root.addView(android.widget.ScrollView(this).apply { addView(rows) })
        setContentView(root)
        render(); request(refreshBoot = true)
    }

    private fun request(refreshSettings: Boolean = true, refreshBoot: Boolean = false,
                        change: Pair<String, Int>? = null, action: (DirectAdb) -> Unit = {}) {
        if (busy) return
        busy = true; status.setText(R.string.tb_working)
        Thread {
            val outcome = runCatching {
                DirectAdb(ip).use { adb ->
                    val actionError = runCatching { action(adb) }.exceptionOrNull()
                    val settings = if (refreshSettings) runCatching { AdbTool.settings(adb) }.getOrNull() else null
                    val receivers = if (refreshBoot) runCatching { AdbTool.startup(adb) }.getOrNull() else null
                    Triple(actionError, settings, receivers)
                }
            }
            onUi(this) {
                busy = false
                val t = outcome.getOrNull()
                val ok = t != null && t.first == null && (t.second != null || !refreshSettings) && (t.third != null || !refreshBoot)
                // 两组数据独立展示，某一项读取失败时移除它的旧值。
                if (refreshSettings) values = t?.second.orEmpty()
                // adjust 已核对目标档位；失败时清除该项，避免显示过期值。
                if (change != null) values = if (ok) values + change else values - change.first
                if (refreshBoot) boot = t?.third.orEmpty()
                status.setText(if (ok) R.string.adb_done else R.string.m6_failed)
                render()
            }
        }.start()
    }

    private fun render() {
        rows.removeAllViews()
        val builder = RowBuilder(this, rows)
        fun note(label: Int) = rows.addView(TextView(this).apply {
            text = getString(label); setTextColor(getColor(R.color.text_secondary))
            setTextSize(12f); setPadding(0, (16 * resources.displayMetrics.density).toInt(), 0, (8 * resources.displayMetrics.density).toInt())
        })
        fun confirm(message: String, change: Pair<String, Int>? = null, action: (DirectAdb) -> Unit) {
            MaterialAlertDialogBuilder(this).setTitle(ip).setMessage(message).setNegativeButton(R.string.dialog_cancel, null)
                .setPositiveButton(R.string.dialog_ok) { _, _ -> request(false, change == null, change, action) }.show()
        }
        builder.addRow(R.drawable.ic_sync, getString(R.string.fs_refresh), null, onClick = { request(refreshBoot = true) })
        note(R.string.m6_read)
        val toggle = listOf(getString(R.string.off), getString(R.string.on))
        fun control(key: String, name: String, labels: List<String>, icon: Int) {
            val value = values[key] ?: return
            val options = AdbCommands.controls.getValue(key).second
            val index = options.indexOf(value)
            if (index < 0 || labels.size != options.size) {
                builder.addRow(icon, "$name · $value", null, null)
                return
            }
            builder.addRow(icon, name, labels[index], onClick = {
                MaterialAlertDialogBuilder(this).setTitle(name).setSingleChoiceItems(labels.toTypedArray(), index) { d, i ->
                    d.dismiss()
                    if (i != index) confirm("$name → ${labels[i]}", key to options[i]) { AdbTool.adjust(it, key, options[i]) }
                }.setNegativeButton(R.string.dialog_cancel, null).show()
            })
        }
        control("lamp", getString(R.string.tb_brightness), getString(R.string.m6_lamp_modes).split('|'), R.drawable.ic_projector)
        control("fan", getString(R.string.sys_fan), listOf(getString(R.string.fan_auto)) + (1..3).map { getString(R.string.fan_level, it) }, R.drawable.ic_fan)
        control("sound", getString(R.string.m6_sound), getString(R.string.m6_modes).split('|'), R.drawable.ic_speaker)
        control("spdif", "SPDIF", listOf("PCM", "RAW", "SPDIF", "HDMI"), R.drawable.ic_vol_up)
        control("output", getString(R.string.m6_output), getString(R.string.m6_channels).split('|'), R.drawable.ic_vol_up)
        control("source", getString(R.string.m6_source), getString(R.string.m6_sources).split('|'), R.drawable.ic_cast)
        control("dream", getString(R.string.m6_dream), toggle, R.drawable.ic_appearance)
        control("sleep", getString(R.string.m6_sleep), toggle, R.drawable.ic_power)
        control("dock", getString(R.string.m6_dock), toggle, R.drawable.ic_clean)
        note(R.string.m6_theme_note)
        note(R.string.m6_boot); note(R.string.m6_boot_note)
        for ((id, enabled) in boot.toSortedMap()) {
            val label = id.substringAfterLast('/')
            builder.addRow(R.drawable.ic_sync, label, id, toggle[if (enabled) 1 else 0], onClick = {
                confirm("${getString(R.string.m6_boot)} → ${toggle[if (enabled) 0 else 1]}\n$id\n${getString(R.string.m6_boot_note)}") {
                    AdbTool.setStartup(it, id, !enabled)
                }
            })
        }
        note(R.string.m6_pages); note(R.string.m6_pages_note)
        for ((key, label, icon) in listOf(
            Triple("update", R.string.sys_update, R.drawable.ic_sync),
            Triple("wifi", R.string.sys_wifi, R.drawable.ic_wifi),
            Triple("pair", R.string.m6_pair, R.drawable.ic_bluetooth),
            Triple("launcher", R.string.m6_launcher, R.drawable.ic_appearance),
            Triple("cast", R.string.m6_cast, R.drawable.ic_cast),
            Triple("language", R.string.m6_language, R.drawable.ic_keyboard),
            Triple("keyboard", R.string.m6_keyboard, R.drawable.ic_keyboard),
        )) {
            builder.addRow(icon, getString(label), null, null, onClick = {
                request(refreshSettings = false, refreshBoot = false) { AdbTool.openPage(it, key) }
            })
        }
    }
}

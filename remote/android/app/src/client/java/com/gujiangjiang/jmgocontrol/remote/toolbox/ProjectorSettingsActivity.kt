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
    private val dreamKeys = setOf("dream", "sleep", "dock")
    private var session: DirectAdb? = null
    private var dreams: DirectAdb? = null
    private var startup: DirectAdb? = null
    private var bootStatus = ""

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
        request()
    }

    override fun onDestroy() {
        session?.close(); dreams?.close(); startup?.close()
        super.onDestroy()
    }

    private fun request(change: Pair<String, Int>? = null, page: String? = null) {
        if (busy) return
        val refresh = change == null && page == null
        if (refresh) {
            session?.close(); session = null
            dreams?.close(); dreams = null
            values = emptyMap()
        }
        val adb = session ?: DirectAdb(ip).also { session = it }
        busy = true; status.setText(R.string.tb_working)
        render()
        Thread {
            val outcome = runCatching {
                when {
                    change != null -> { AdbTool.adjust(adb, change.first, change.second); mapOf(change) }
                    page != null -> { AdbTool.openPage(adb, page); emptyMap() }
                    else -> AdbTool.settings(adb, AdbCommands.queries.keys - dreamKeys)
                }
            }
            onUi(this) {
                busy = false
                if (outcome.isFailure) {
                    adb.close(); session = null
                    if (change != null) values = values - change.first
                } else {
                    values = values + outcome.getOrThrow()
                    if (refresh) loadDreams()
                }
                status.setText(if (outcome.isSuccess) R.string.adb_done else R.string.m6_failed)
                render()
            }
        }.start()
    }

    // 等首个连接授权通过后再查屏保，避免慢速 settings 拖住亮度和风扇。
    private fun loadDreams() {
        val connection = DirectAdb(ip)
        dreams = connection
        Thread {
            val result = runCatching { connection.use { AdbTool.settings(it, dreamKeys) } }
            onUi(this) {
                if (dreams !== connection) return@onUi
                dreams = null
                values = values + result.getOrNull().orEmpty()
                render()
            }
        }.start()
    }

    private fun loadBoot(action: (DirectAdb) -> Map<String, Boolean> = { AdbTool.startup(it) }) {
        if (startup != null) return
        val connection = DirectAdb(ip)
        startup = connection
        bootStatus = getString(R.string.tb_working)
        render()
        Thread {
            val result = runCatching { connection.use(action) }
            onUi(this) {
                startup = null
                boot = result.getOrNull().orEmpty()
                bootStatus = if (result.isSuccess) boot.size.toString() else getString(R.string.m6_failed)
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
        fun confirm(message: String, action: () -> Unit) {
            MaterialAlertDialogBuilder(this).setTitle(ip).setMessage(message).setNegativeButton(R.string.dialog_cancel, null)
                .setPositiveButton(R.string.dialog_ok) { _, _ -> action() }.show()
        }
        builder.addRow(R.drawable.ic_sync, getString(R.string.fs_refresh), null, onClick = { request() }, enabled = !busy)
        note(R.string.m6_read)
        val toggle = listOf(getString(R.string.off), getString(R.string.on))
        fun control(key: String, name: String, labels: List<String>, icon: Int) {
            val value = values[key]
            if (value == null) {
                val waiting = (busy && values.isEmpty()) || (key in dreamKeys && dreams != null)
                builder.addRow(icon, name, null, if (waiting) "…" else "—", enabled = false)
                return
            }
            val options = AdbCommands.controls.getValue(key).second
            val index = options.indexOf(value)
            if (index < 0 || labels.size != options.size) {
                builder.addRow(icon, "$name · $value", null, null)
                return
            }
            builder.addRow(icon, name, null, labels[index], enabled = !busy, onClick = {
                MaterialAlertDialogBuilder(this).setTitle(name).setSingleChoiceItems(labels.toTypedArray(), index) { d, i ->
                    d.dismiss()
                    if (i != index) confirm("$name → ${labels[i]}") { request(key to options[i]) }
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
        builder.addRow(R.drawable.ic_sync, getString(R.string.m6_boot), bootStatus.ifEmpty { null },
            getString(R.string.fs_refresh), enabled = startup == null, onClick = { loadBoot() })
        note(R.string.m6_boot_note)
        for ((id, enabled) in boot.toSortedMap()) {
            val label = id.substringAfterLast('/')
            builder.addRow(R.drawable.ic_sync, label, id, toggle[if (enabled) 1 else 0], enabled = startup == null, onClick = {
                confirm("${getString(R.string.m6_boot)} → ${toggle[if (enabled) 0 else 1]}\n$id\n${getString(R.string.m6_boot_note)}") {
                    loadBoot { AdbTool.setStartup(it, id, !enabled) }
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
            builder.addRow(icon, getString(label), null, enabled = !busy, onClick = { request(page = key) })
        }
    }
}

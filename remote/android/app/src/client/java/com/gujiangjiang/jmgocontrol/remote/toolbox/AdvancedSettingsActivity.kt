package com.gujiangjiang.jmgocontrol.remote.toolbox

import android.os.Bundle
import android.view.View
import com.gujiangjiang.jmgocontrol.R
import com.gujiangjiang.jmgocontrol.core.AppPrefs
import com.gujiangjiang.jmgocontrol.core.BaseActivity
import com.gujiangjiang.jmgocontrol.databinding.ActivityAdvancedSettingsBinding
import com.gujiangjiang.jmgocontrol.remote.agent.AgentClient
import com.gujiangjiang.jmgocontrol.remote.session.RemoteSession
import com.gujiangjiang.jmgocontrol.threading.onUi

class AdvancedSettingsActivity : BaseActivity() {

    private lateinit var b: ActivityAdvancedSettingsBinding
    private lateinit var prefs: AppPrefs
    private lateinit var session: RemoteSession
    private var pinAsked = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        b = ActivityAdvancedSettingsBinding.inflate(layoutInflater)
        setContentView(b.root)
        prefs = AppPrefs(this)
        session = RemoteSession.fromExtras(
            intent.getStringExtra(EXTRA_IP),
            intent.getStringExtra(EXTRA_NAME),
            prefs
        )

        b.tbDevice.text = getString(R.string.tb_device_line, session.displayName, session.ip)
        b.tbState.text = getString(R.string.advanced_guide)
        b.connectAssistant.setOnClickListener { refreshInfo() }
    }

    private fun showPages(display: Boolean) {
        b.pages.removeAllViews()
        val rows = com.gujiangjiang.jmgocontrol.ui.RowBuilder(this, b.pages)
        fun group(title: Int, icon: Int, entries: Map<String, Int>) {
            b.pages.addView(android.widget.TextView(this).apply {
                setText(title); textSize = 17f; setTextColor(getColor(R.color.accent))
                setPadding(0, (16 * resources.displayMetrics.density).toInt(), 0, 0)
            })
            for ((key, label) in entries) rows.addRow(icon, getString(label), null, onClick = { openPage(key) })
        }
        if (display) {
            group(R.string.panel_image, R.drawable.ic_projector, mapOf(
                "image&focus=luminance" to R.string.tb_brightness, "image&focus=aspect" to R.string.panel_aspect,
                "image&focus=digital_zoom" to R.string.panel_zoom, "image&focus=trap_auto" to R.string.panel_auto,
                "image&focus=trap_hand" to R.string.panel_manual, "image&focus=proj_mode" to R.string.panel_projection))
            group(R.string.panel_signal, R.drawable.ic_cast, mapOf(
                "signal&focus=input_source" to R.string.panel_current, "signal&focus=boot_source" to R.string.m6_source))
        }
        group(R.string.m6_pages, R.drawable.ic_settings, mapOf("general" to R.string.m6_general, "advanced" to R.string.m6_picture,
            "bluetooth" to R.string.sys_bluetooth, "power" to R.string.sys_power,
            "clean" to R.string.sys_clean, "device" to R.string.sys_about))
    }

    private fun client(): AgentClient = session.client(prefs.agentClientPin)

    private fun status(s: String) {
        onUi(this) { b.tbStatus.text = s }
    }

    private fun refreshInfo() {
        if (prefs.agentClientPin.isBlank()) { askPin(); return }
        if (!b.connectAssistant.isEnabled) return
        b.connectAssistant.isEnabled = false
        status(getString(R.string.tb_connecting))
        Thread {
            val ping = session.client("").get("/ping", 6000)
            if (!ping.ok) {
                onUi(this) { b.connectAssistant.isEnabled = true }
                onUi(this) {
                    b.tbState.setText(R.string.advanced_guide)
                    status(getString(R.string.tb_offline_hint))
                }
                return@Thread
            }
            val info = client().get("/info")
            onUi(this) { b.connectAssistant.isEnabled = true }
            if (info.code == 403) {
                onUi(this) {
                    status(getString(R.string.tb_need_pin))
                    askPin()
                }
                return@Thread
            }
            if (!info.ok) {
                onUi(this) {
                    b.tbState.setText(R.string.advanced_guide)
                    status(info.error ?: info.text())
                }
                return@Thread
            }
            if (info.json()?.optBoolean("settingsPages") != true) {
                status(getString(R.string.m6_agent_note)); return@Thread
            }
            onUi(this) {
                b.tbState.setText(R.string.m6_agent_note)
                showPages(info.json()?.optBoolean("displayPages") == true)
                b.connectAssistant.visibility = View.GONE
                b.pages.visibility = View.VISIBLE
                status("")
            }
        }.apply { isDaemon = true }.start()
    }

    private fun askPin() {
        if (pinAsked) return
        pinAsked = true
        showPinPad({ pinAsked = false }) { pin ->
            prefs.agentClientPin = pin
            refreshInfo()
        }
    }

    private fun openPage(key: String) {
        status(getString(R.string.tb_working))
        Thread {
            val result = client().post("/settings/open?page=$key", ByteArray(0), 10000)
            if (result.code == 403) {
                onUi(this) {
                    b.pages.visibility = View.GONE
                    b.connectAssistant.visibility = View.VISIBLE
                    b.tbState.setText(R.string.advanced_guide)
                    status(getString(R.string.tb_need_pin))
                    askPin()
                }
                return@Thread
            }
            status(getString(if (result.ok && result.json()?.optBoolean("ok") == true) R.string.adb_done else R.string.m6_failed))
        }.apply { isDaemon = true }.start()
    }


    companion object {
        const val EXTRA_IP = "ip"
        const val EXTRA_NAME = "name"
    }
}

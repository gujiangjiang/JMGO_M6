package com.gujiangjiang.jmgocontrol.remote.toolbox

import android.os.Bundle
import android.view.View
import com.google.android.material.button.MaterialButton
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
        val pages = mapOf("general" to R.string.m6_general, "advanced" to R.string.m6_picture,
            "bluetooth" to R.string.sys_bluetooth, "power" to R.string.sys_power,
            "clean" to R.string.sys_clean, "device" to R.string.sys_about)
        for ((key, label) in pages) b.pages.addView(MaterialButton(this).apply {
            isAllCaps = false
            setText(label)
            setOnClickListener { openPage(key) }
        })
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

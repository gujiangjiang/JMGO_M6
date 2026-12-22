package com.gujiangjiang.jmgocontrol.settings.system.wifi

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.net.wifi.ScanResult
import android.net.wifi.WifiConfiguration
import android.net.wifi.WifiManager
import android.os.Bundle
import android.text.InputType
import android.widget.EditText
import android.widget.FrameLayout
import android.widget.Toast
import androidx.appcompat.app.AlertDialog
import com.gujiangjiang.jmgocontrol.R
import com.gujiangjiang.jmgocontrol.core.BaseActivity
import com.gujiangjiang.jmgocontrol.databinding.ActivitySettingsSimpleBinding
import com.gujiangjiang.jmgocontrol.ui.RowBuilder

/**
 * 无线网络设置（对应官方桌面「Wi-Fi」）。
 * 标准 WifiManager：开关、扫描、连接/保存、添加网络。
 */
class WifiSettingsActivity : BaseActivity() {

    private lateinit var b: ActivitySettingsSimpleBinding
    private lateinit var wm: WifiManager
    private var results: List<ScanResult> = emptyList()

    private val receiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            when (intent?.action) {
                WifiManager.NETWORK_STATE_CHANGED_ACTION,
                WifiManager.WIFI_STATE_CHANGED_ACTION -> render()
                WifiManager.SCAN_RESULTS_AVAILABLE_ACTION -> {
                    results = wm.scanResults
                    render()
                }
            }
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        b = ActivitySettingsSimpleBinding.inflate(layoutInflater)
        setContentView(b.root)
        b.title.text = getString(R.string.sys_wifi)
        wm = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
        render()
    }

    override fun onResume() {
        super.onResume()
        val f = IntentFilter().apply {
            addAction(WifiManager.NETWORK_STATE_CHANGED_ACTION)
            addAction(WifiManager.WIFI_STATE_CHANGED_ACTION)
            addAction(WifiManager.SCAN_RESULTS_AVAILABLE_ACTION)
        }
        registerReceiver(receiver, f)
    }

    override fun onPause() {
        super.onPause()
        runCatching { unregisterReceiver(receiver) }
    }

    private fun render() {
        b.container.removeAllViews()
        val rows = RowBuilder(this, b.container)

        val enabled = wm.isWifiEnabled
        rows.addRow(
            R.drawable.ic_wifi_settings, getString(R.string.wifi_on), null,
            if (enabled) getString(R.string.on) else getString(R.string.off),
            onClick = {
                wm.setWifiEnabled(!enabled)
                Unit
            }
        )
        rows.addRow(R.drawable.ic_sync, getString(R.string.wifi_scan), null, null, onClick = {
            if (!wm.isWifiEnabled) {
                Toast.makeText(this, R.string.wifi_disabled_hint, Toast.LENGTH_SHORT).show()
            } else {
                wm.startScan()
                Toast.makeText(this, R.string.wifi_scanning, Toast.LENGTH_SHORT).show()
            }
        })

        val info = wm.connectionInfo
        val current = if (enabled && info?.ssid != null && info.ssid.isNotBlank() && info.ssid != "<unknown ssid>") {
            info.ssid.trim('"')
        } else null
        rows.addRow(
            R.drawable.ic_info_settings,
            getString(R.string.wifi_current, current ?: getString(R.string.wifi_none)),
            null, null, null, false
        )

        if (enabled) {
            if (results.isEmpty()) {
                rows.addRow(R.drawable.ic_info_settings, getString(R.string.wifi_no_net), null, null, null, false)
            } else {
                for (r in results) {
                    val ssid = r.SSID
                    val caps = r.capabilities
                    val label = ssid.ifBlank { getString(R.string.wifi_none) }
                    val value = securityLabel(caps)
                    rows.addRow(R.drawable.ic_wifi, label, null, value, onClick = {
                        connectTo(ssid, caps)
                    })
                }
            }
        } else {
            rows.addRow(R.drawable.ic_info_settings, getString(R.string.wifi_disabled_hint), null, null, null, false)
        }

        rows.addRow(R.drawable.ic_chevron, getString(R.string.wifi_add), null, null, onClick = {
            showAddDialog()
        })
    }

    private fun securityLabel(caps: String): String = when {
        caps.contains("WPA3") -> "WPA3"
        caps.contains("WPA2") -> "WPA2"
        caps.contains("WPA") -> "WPA"
        caps.contains("WEP") -> "WEP"
        else -> getString(R.string.wifi_open)
    }

    private fun connectTo(ssid: String, caps: String) {
        if (ssid.isBlank()) return
        val existing = wm.configuredNetworks?.firstOrNull {
            it.SSID == "\"$ssid\"" || it.SSID == ssid
        }
        if (existing != null) {
            wm.disconnect()
            wm.enableNetwork(existing.networkId, true)
            wm.reconnect()
            Toast.makeText(this, getString(R.string.wifi_connecting, ssid), Toast.LENGTH_SHORT).show()
            return
        }
        if (caps.contains("WPA") || caps.contains("WEP")) {
            showPasswordDialog(ssid)
            return
        }
        val conf = WifiConfiguration().apply {
            this.SSID = "\"$ssid\""
            allowedKeyManagement.set(WifiConfiguration.KeyMgmt.NONE)
        }
        addAndConnect(conf, ssid)
    }

    private fun showAddDialog() {
        val et = EditText(this).apply {
            hint = getString(R.string.wifi_add_hint)
            inputType = InputType.TYPE_CLASS_TEXT
        }
        val pad = (16 * resources.displayMetrics.density).toInt()
        val box = FrameLayout(this).apply {
            setPadding(pad, pad / 2, pad, 0)
            addView(et)
        }
        AlertDialog.Builder(this)
            .setTitle(R.string.wifi_add)
            .setView(box)
            .setPositiveButton(R.string.dialog_ok) { _, _ ->
                val ssid = et.text.toString().trim()
                if (ssid.isNotEmpty()) showPasswordDialog(ssid)
            }
            .setNegativeButton(R.string.dialog_cancel, null)
            .show()
    }

    private fun showPasswordDialog(ssid: String) {
        val et = EditText(this).apply {
            hint = getString(R.string.wifi_connect_pwd)
            inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_PASSWORD
        }
        val pad = (16 * resources.displayMetrics.density).toInt()
        val box = FrameLayout(this).apply {
            setPadding(pad, pad / 2, pad, 0)
            addView(et)
        }
        AlertDialog.Builder(this)
            .setTitle(ssid)
            .setView(box)
            .setPositiveButton(R.string.dialog_ok) { _, _ ->
                val conf = WifiConfiguration().apply {
                    this.SSID = "\"$ssid\""
                    preSharedKey = "\"${et.text.toString()}\""
                }
                addAndConnect(conf, ssid)
            }
            .setNegativeButton(R.string.dialog_cancel, null)
            .show()
    }

    private fun addAndConnect(conf: WifiConfiguration, ssid: String) {
        val netId = wm.addNetwork(conf)
        if (netId >= 0) {
            wm.enableNetwork(netId, true)
            wm.reconnect()
            Toast.makeText(this, getString(R.string.wifi_connecting, ssid), Toast.LENGTH_SHORT).show()
        } else {
            Toast.makeText(this, R.string.wifi_fail_hint, Toast.LENGTH_SHORT).show()
        }
    }
}

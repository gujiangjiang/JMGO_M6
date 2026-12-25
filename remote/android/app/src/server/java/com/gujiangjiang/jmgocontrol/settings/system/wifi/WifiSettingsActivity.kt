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
import android.widget.LinearLayout
import android.widget.Toast
import com.google.android.material.dialog.MaterialAlertDialogBuilder
import com.gujiangjiang.jmgocontrol.R
import com.gujiangjiang.jmgocontrol.core.BaseActivity
import com.gujiangjiang.jmgocontrol.databinding.ActivitySettingsSimpleBinding
import com.gujiangjiang.jmgocontrol.databinding.ItemWifiNetworkBinding
import com.gujiangjiang.jmgocontrol.settings.section
import com.gujiangjiang.jmgocontrol.ui.RowBuilder

import android.Manifest
import android.content.pm.PackageManager
import android.location.LocationManager
import android.os.Build
import android.provider.Settings
import androidx.activity.result.contract.ActivityResultContracts
import com.gujiangjiang.jmgocontrol.settings.system.openSettings

@Suppress("DEPRECATION")
class WifiSettingsActivity : BaseActivity() {
    private lateinit var b: ActivitySettingsSimpleBinding
    private val wifi by lazy { applicationContext.getSystemService(WifiManager::class.java) }
    private val modern get() = Build.VERSION.SDK_INT >= 29
    private var results = emptyList<ScanResult>()
    private var scanning = false
    private var status = R.string.wifi_scan_hint
    private val timeout = Runnable { finishScan(false) }
    private val permissions = registerForActivityResult(ActivityResultContracts.RequestMultiplePermissions()) {
        if (permitted()) scan() else {
            status = R.string.wifi_location
            render()
        }
    }

    private fun permitted() = checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED
    private fun locationOn() = Build.VERSION.SDK_INT < 28 ||
        getSystemService(LocationManager::class.java)?.isLocationEnabled == true
    private fun enabled() = runCatching { wifi?.isWifiEnabled == true }.getOrDefault(false)
    private fun systemWifi() = openSettings(Settings.ACTION_WIFI_SETTINGS)

    private val receiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            if (intent?.action == WifiManager.SCAN_RESULTS_AVAILABLE_ACTION) {
                finishScan(intent.getBooleanExtra(WifiManager.EXTRA_RESULTS_UPDATED, true))
            } else render()
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        b = ActivitySettingsSimpleBinding.inflate(layoutInflater)
        setContentView(b.root)
        b.title.text = getString(R.string.sys_wifi)
    }

    override fun onStart() {
        super.onStart()
        registerReceiver(receiver, IntentFilter().apply {
            addAction(WifiManager.NETWORK_STATE_CHANGED_ACTION)
            addAction(WifiManager.WIFI_STATE_CHANGED_ACTION)
            addAction(WifiManager.SCAN_RESULTS_AVAILABLE_ACTION)
            addAction(LocationManager.MODE_CHANGED_ACTION)
        })
    }

    override fun onResume() {
        super.onResume()
        render()
    }

    override fun onStop() {
        unregisterReceiver(receiver)
        b.root.removeCallbacks(timeout)
        if (scanning) status = R.string.wifi_scan_hint
        scanning = false
        super.onStop()
    }

    private fun scan() {
        if (scanning) return
        when {
            !enabled() -> systemWifi()
            !permitted() -> permissions.launch(arrayOf(Manifest.permission.ACCESS_COARSE_LOCATION, Manifest.permission.ACCESS_FINE_LOCATION))
            !locationOn() -> openSettings(Settings.ACTION_LOCATION_SOURCE_SETTINGS)
            else -> {
                scanning = runCatching { wifi?.startScan() == true }.getOrDefault(false)
                if (!scanning) return finishScan(false)
                status = R.string.wifi_scanning
                b.root.postDelayed(timeout, 15000)
                render()
            }
        }
    }

    private fun finishScan(updated: Boolean) {
        scanning = false
        b.root.removeCallbacks(timeout)
        val list = if (enabled() && permitted() && locationOn()) runCatching { wifi?.scanResults }.getOrNull() else null
        results = list.orEmpty().filter { !it.SSID.isNullOrBlank() }.sortedByDescending { it.level }
            .distinctBy { it.SSID to securityLabel(it.capabilities.orEmpty()) }
        status = when {
            !updated || list == null -> R.string.wifi_stale
            results.isEmpty() -> R.string.wifi_no_net
            else -> R.string.wifi_fresh
        }
        render()
    }

    private fun render() {
        val focusedNetwork = b.container.findFocus()?.tag as? Pair<*, *>
        val focus = b.container.indexOfChild(b.container.focusedChild)
        b.container.removeAllViews()
        val rows = RowBuilder(this, b.container)
        val active = enabled()
        val current = runCatching { wifi?.connectionInfo?.ssid }.getOrNull()?.trim('"')
            ?.takeUnless { it.isBlank() || it == WifiManager.UNKNOWN_SSID }
        rows.addRow(R.drawable.ic_wifi_settings, getString(R.string.sys_wifi),
            current?.let { getString(R.string.wifi_current, it) }, getString(if (active) R.string.on else R.string.off), onClick = {
                if (modern || !runCatching { wifi?.setWifiEnabled(!active) == true }.getOrDefault(false)) systemWifi()
            })
        val hint = when {
            !active -> R.string.wifi_disabled_hint
            !permitted() -> R.string.wifi_location
            !locationOn() -> R.string.wifi_location_off
            else -> status
        }
        if (!active || !permitted() || !locationOn()) {
            results = emptyList()
            status = R.string.wifi_scan_hint
        }
        rows.addRow(R.drawable.ic_sync, getString(R.string.wifi_scan), getString(hint), onClick = ::scan)
        if (active && !permitted()) {
            rows.addRow(R.drawable.ic_settings, getString(R.string.wifi_permissions), null, onClick = {
                runCatching { startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                    android.net.Uri.parse("package:$packageName"))) }.onFailure { systemWifi() }
            })
        }
        rows.addRow(R.drawable.ic_settings, getString(if (modern) R.string.platform_settings else R.string.wifi_add),
            if (modern) getString(R.string.wifi_system) else null, onClick = {
                if (modern || !active) systemWifi() else showAddDialog()
            })
        if (results.isEmpty()) {
            if (focus >= 0) b.container.getChildAt(focus)?.requestFocus()
            return
        }
        b.container.section(R.string.wifi_nearby)
        val networks = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundResource(R.drawable.bg_entry)
            val inset = (6 * resources.displayMetrics.density).toInt()
            setPadding(inset, inset, inset, inset)
        }
        b.container.addView(networks, LinearLayout.LayoutParams(-1, -2).apply { topMargin = networks.paddingTop })
        for ((index, r) in results.withIndex()) {
            val caps = r.capabilities.orEmpty()
            val security = securityLabel(caps)
            if (index > 0) networks.addView(android.view.View(this).apply {
                setBackgroundColor(getColor(R.color.divider))
            }, -1, 1)
            val row = ItemWifiNetworkBinding.inflate(layoutInflater, networks, false)
            row.root.tag = r.SSID to security
            row.ssid.text = r.SSID
            row.security.text = security
            row.signal.text = "${r.level} dBm"
            row.root.setOnClickListener {
                if (modern || listOf("EAP", "WEP", "SAE", "OWE", "WAPI").any { it in caps }) systemWifi()
                else runCatching { connectTo(r.SSID, caps) }.onFailure { systemWifi() }
            }
            networks.addView(row.root)
        }
        if (focusedNetwork != null) {
            (networks.findViewWithTag<android.view.View>(focusedNetwork) ?: networks.getChildAt(0)).requestFocus()
        } else if (focus >= 0) b.container.getChildAt(focus)?.requestFocus()
    }

    private fun securityLabel(caps: String): String = when {
        "EAP" in caps -> "Enterprise"
        "OWE" in caps -> "OWE"
        "WAPI" in caps -> "WAPI"
        "SAE" in caps || caps.contains("WPA3") -> "WPA3"
        caps.contains("WPA2") -> "WPA2"
        caps.contains("WPA") -> "WPA"
        caps.contains("WEP") -> "WEP"
        else -> getString(R.string.wifi_open)
    }

    private fun connectTo(ssid: String, caps: String) {
        if (ssid.isBlank()) return
        val wm = wifi ?: return systemWifi()
        val existing = wm.configuredNetworks?.firstOrNull {
            it.SSID == "\"$ssid\"" || it.SSID == ssid
        }
        if (existing != null) {
            if (!wm.enableNetwork(existing.networkId, true) || !wm.reconnect()) return systemWifi()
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
        MaterialAlertDialogBuilder(this)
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
        MaterialAlertDialogBuilder(this)
            .setTitle(ssid)
            .setView(box)
            .setPositiveButton(R.string.dialog_ok) { _, _ ->
                val conf = WifiConfiguration().apply {
                    this.SSID = "\"$ssid\""
                    allowedKeyManagement.set(WifiConfiguration.KeyMgmt.WPA_PSK)
                    preSharedKey = "\"${et.text.toString()}\""
                }
                addAndConnect(conf, ssid)
            }
            .setNegativeButton(R.string.dialog_cancel, null)
            .show()
    }

    private fun addAndConnect(conf: WifiConfiguration, ssid: String) {
        val wm = wifi ?: return systemWifi()
        val started = runCatching {
            val id = wm.addNetwork(conf)
            id >= 0 && wm.enableNetwork(id, true) && wm.reconnect()
        }.getOrDefault(false)
        if (started) {
            Toast.makeText(this, getString(R.string.wifi_connecting, ssid), Toast.LENGTH_SHORT).show()
        } else {
            Toast.makeText(this, R.string.wifi_fail_hint, Toast.LENGTH_SHORT).show()
        }
    }
}

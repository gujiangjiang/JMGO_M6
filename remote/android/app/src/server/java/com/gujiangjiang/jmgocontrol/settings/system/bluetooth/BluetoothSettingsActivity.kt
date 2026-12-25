package com.gujiangjiang.jmgocontrol.settings.system.bluetooth

import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.Bundle
import android.os.Build
import android.provider.Settings
import com.gujiangjiang.jmgocontrol.settings.system.openSettings
import androidx.activity.result.contract.ActivityResultContracts
import android.widget.Toast
import com.gujiangjiang.jmgocontrol.R
import com.gujiangjiang.jmgocontrol.core.BaseActivity
import com.gujiangjiang.jmgocontrol.databinding.ActivitySettingsSimpleBinding
import com.gujiangjiang.jmgocontrol.ui.RowBuilder

/**
 * 蓝牙设置（对应官方桌面「蓝牙」）。
 * 标准 BluetoothAdapter：开关、扫描、配对（createBond）。
 */
// Android 12+ 不获取适配器、不注册发现广播，所有操作委托系统页面。
@android.annotation.SuppressLint("MissingPermission")
class BluetoothSettingsActivity : BaseActivity() {

    private lateinit var b: ActivitySettingsSimpleBinding
    private var adapter: BluetoothAdapter? = null
    private var discovered: MutableList<BluetoothDevice> = mutableListOf()

    private val systemManaged get() = Build.VERSION.SDK_INT >= 31
    private fun systemBluetooth() = openSettings(Settings.ACTION_BLUETOOTH_SETTINGS)
    private val permission = registerForActivityResult(ActivityResultContracts.RequestPermission()) {
        if (it) startDiscovery() else systemBluetooth()
    }

    private val receiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            when (intent?.action) {
                BluetoothAdapter.ACTION_STATE_CHANGED -> {
                    discovered.clear()
                    render()
                }
                BluetoothDevice.ACTION_FOUND -> {
                    val device = intent.getParcelableExtra<BluetoothDevice>(BluetoothDevice.EXTRA_DEVICE)
                    if (device != null) {
                        if (discovered.none { it.address == device.address }) discovered.add(device)
                        render()
                    }
                }
                BluetoothDevice.ACTION_BOND_STATE_CHANGED -> render()
                BluetoothAdapter.ACTION_DISCOVERY_FINISHED -> {
                    render()
                }
            }
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        b = ActivitySettingsSimpleBinding.inflate(layoutInflater)
        setContentView(b.root)
        b.title.text = getString(R.string.sys_bluetooth)
        if (!systemManaged) adapter = BluetoothAdapter.getDefaultAdapter()
    }

    override fun onResume() {
        super.onResume()
        render()
        if (systemManaged) return
        val f = IntentFilter().apply {
            addAction(BluetoothAdapter.ACTION_STATE_CHANGED)
            addAction(BluetoothDevice.ACTION_FOUND)
            addAction(BluetoothDevice.ACTION_BOND_STATE_CHANGED)
            addAction(BluetoothAdapter.ACTION_DISCOVERY_FINISHED)
        }
        registerReceiver(receiver, f)
    }

    override fun onPause() {
        super.onPause()
        if (systemManaged) return
        runCatching { adapter?.cancelDiscovery() }
        runCatching { unregisterReceiver(receiver) }
    }

    private fun render() {
        b.container.removeAllViews()
        val rows = RowBuilder(this, b.container)
        val bt = adapter

        if (systemManaged || bt == null) {
            rows.addRow(R.drawable.ic_bluetooth, getString(R.string.platform_settings), getString(R.string.sys_bluetooth_sub), onClick = ::systemBluetooth)
            return
        }

        val enabled = bt.isEnabled
        rows.addRow(
            R.drawable.ic_bluetooth, getString(R.string.bt_enable), null,
            if (enabled) getString(R.string.on) else getString(R.string.off),
            onClick = {
                if (!runCatching { if (enabled) bt.disable() else bt.enable() }.getOrDefault(false)) systemBluetooth()
                Unit
            }
        )

        if (!enabled) {
            rows.addRow(R.drawable.ic_info_settings, getString(R.string.bt_disabled_hint), null, null, null, false)
            return
        }

        // 已配对设备
        val paired = bt.bondedDevices?.toList() ?: emptyList()
        if (paired.isNotEmpty()) {
            rows.addRow(R.drawable.ic_info_settings, getString(R.string.bt_paired), null, null, null, false)
            for (d in paired) {
                rows.addRow(R.drawable.ic_bluetooth, deviceName(d), null, getString(R.string.bt_paired_already), null, false)
            }
        }

        rows.addRow(R.drawable.ic_sync, getString(R.string.bt_discover), null, null, onClick = {
            permission.launch(android.Manifest.permission.ACCESS_FINE_LOCATION)
        })

        val nearby = discovered.filterNot { it in paired }
        if (nearby.isNotEmpty()) {
            for (d in nearby) {
                rows.addRow(R.drawable.ic_bluetooth, deviceName(d), null, null, onClick = {
                    Toast.makeText(this, getString(R.string.bt_pairing, deviceName(d)), Toast.LENGTH_SHORT).show()
                    if (!runCatching { d.createBond() }.getOrDefault(false)) systemBluetooth()
                    Unit
                })
            }
        } else if (adapter?.isDiscovering == false) {
            rows.addRow(R.drawable.ic_info_settings, getString(R.string.bt_no_devices), null, null, null, false)
        }
    }

    private fun startDiscovery() {
        if (systemManaged) return systemBluetooth()
        discovered.clear()
        val started = runCatching {
            adapter?.cancelDiscovery()
            adapter?.startDiscovery() == true
        }.getOrDefault(false)
        if (!started) return systemBluetooth()
        Toast.makeText(this, R.string.bt_searching, Toast.LENGTH_SHORT).show()
    }

    private fun deviceName(d: BluetoothDevice): String =
        d.name?.takeIf { it.isNotBlank() } ?: d.address
}

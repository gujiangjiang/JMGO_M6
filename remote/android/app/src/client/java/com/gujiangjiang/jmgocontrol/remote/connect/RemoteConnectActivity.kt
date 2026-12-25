package com.gujiangjiang.jmgocontrol.remote.connect

import com.google.android.material.dialog.MaterialAlertDialogBuilder
import android.os.Bundle
import android.view.LayoutInflater
import android.view.ViewGroup
import android.widget.Toast
import androidx.recyclerview.widget.GridLayoutManager
import androidx.recyclerview.widget.RecyclerView
import com.gujiangjiang.jmgocontrol.R
import com.gujiangjiang.jmgocontrol.core.AppPrefs
import com.gujiangjiang.jmgocontrol.core.BaseActivity
import com.gujiangjiang.jmgocontrol.databinding.ActivityRemoteConnectBinding
import com.gujiangjiang.jmgocontrol.databinding.ItemRemoteDeviceBinding
import com.gujiangjiang.jmgocontrol.remote.protocol.AnymoteClient

class RemoteConnectActivity : BaseActivity() {

    private lateinit var b: ActivityRemoteConnectBinding
    private lateinit var prefs: AppPrefs
    private var discovery: RemoteDiscovery? = null
    private val devices = ArrayList<RemoteDiscovery.RemoteDevice>()
    private lateinit var adapter: DeviceAdapter
    private var checking = false
    private var generation = 0
    private val scanTimeout = Runnable {
        stopDiscovery()
        refreshStatus()
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        b = ActivityRemoteConnectBinding.inflate(layoutInflater)
        setContentView(b.root)
        val metrics = resources.displayMetrics
        window.setLayout(minOf((metrics.widthPixels * 0.92f).toInt(), (480 * metrics.density).toInt()),
            ViewGroup.LayoutParams.WRAP_CONTENT)
        setFinishOnTouchOutside(true)
        prefs = AppPrefs(this)

        adapter = DeviceAdapter(devices) { connect(it) }
        b.deviceList.layoutManager = GridLayoutManager(this, 1)
        b.deviceList.adapter = adapter
        b.btnScan.setOnClickListener { restartDiscovery() }
        b.btnCancel.setOnClickListener { finish() }
        b.btnReconnect.setOnClickListener { manualConnect() }
        b.ipInput.setOnEditorActionListener { _, action, _ ->
            if (action != android.view.inputmethod.EditorInfo.IME_ACTION_DONE) false
            else b.btnReconnect.performClick()
        }
        renderSaved()

        b.btnScan.setText(R.string.search_start)
    }

    private fun renderSaved() {
        b.savedList.removeAllViews()
        val saved = prefs.savedDevices
        if (saved.isEmpty()) b.savedList.addView(android.widget.TextView(this).apply { setText(R.string.saved_empty) })
        for (item in saved) {
            val title = if (item.model.isBlank() || item.model == item.ip) item.ip else "${item.ip}（${item.model}）"
            b.savedList.addView(com.google.android.material.button.MaterialButton(this).apply {
                text = title
                isAllCaps = false
                setOnClickListener { connect(item) }
                setOnLongClickListener {
                    if (!checking) MaterialAlertDialogBuilder(this@RemoteConnectActivity)
                        .setTitle(title).setNegativeButton(R.string.dialog_cancel, null)
                        .setPositiveButton(R.string.forget_projector) { _, _ ->
                            prefs.forget(item.ip)
                            renderSaved()
                            if (prefs.savedDevices.isEmpty()) restartDiscovery()
                        }.show()
                    true
                }
            })
        }
    }

    override fun onResume() {
        super.onResume()
        if (prefs.savedDevices.isEmpty()) restartDiscovery()
    }

    override fun onPause() {
        super.onPause()
        stopDiscovery()
        setChecking(false)
    }

    private fun stopDiscovery() {
        generation++
        b.root.removeCallbacks(scanTimeout)
        discovery?.stop()
        discovery = null
    }

    private fun restartDiscovery() {
        stopDiscovery()
        val current = generation
        b.btnScan.setText(R.string.connect_scan)
        devices.clear()
        adapter.notifyDataSetChanged()
        discovery = RemoteDiscovery(this) { dev ->
            runOnUiThread {
                if (isFinishing || isDestroyed || current != generation) return@runOnUiThread
                val old = prefs.savedDevices.firstOrNull { it.ip == dev.ip }
                if (old != null && (old.sn.isEmpty() || dev.sn.isEmpty() || old.sn.equals(dev.sn, true))) return@runOnUiThread
                if (devices.none { it.ip == dev.ip }) {
                    devices.add(dev)
                    adapter.notifyItemInserted(devices.size - 1)
                    refreshStatus()
                }
            }
        }
        discovery?.start()
        b.root.postDelayed(scanTimeout, 9000)
        refreshStatus()
    }

    private fun refreshStatus() {
        b.scanStatus.text = when {
            devices.isNotEmpty() -> getString(R.string.connect_found, devices.size)
            discovery != null -> getString(R.string.connect_scanning)
            else -> getString(R.string.connect_none)
        }
        b.scanProgress.visibility = if (discovery != null) android.view.View.VISIBLE else android.view.View.INVISIBLE
    }

    private fun setChecking(value: Boolean) {
        checking = value
        b.btnScan.isEnabled = !value
        b.btnReconnect.isEnabled = !value
        b.ipInput.isEnabled = !value
        b.scanProgress.visibility = if (value) android.view.View.VISIBLE else android.view.View.INVISIBLE
    }

    private fun manualConnect() {
        val ip = b.ipInput.text.toString().trim()
        if (!isValidIp(ip)) {
            Toast.makeText(this, R.string.connect_bad_ip, Toast.LENGTH_SHORT).show()
            return
        }
        connect(RemoteDiscovery.RemoteDevice(ip = ip, model = ip, mac = "", sn = ""))
    }

    /** 测试通过后保存设备，通知调用方进入或更新遥控面板。 */
    private fun connect(dev: RemoteDiscovery.RemoteDevice) {
        if (checking) return
        stopDiscovery()
        val current = generation
        setChecking(true)
        val name = if (dev.model.isNotEmpty()) dev.model else dev.ip
        b.scanStatus.text = getString(R.string.connect_testing, name)
        Thread {
            val model = AnymoteClient.probe(dev.ip)
            val identity = if (model != null) RemoteDiscovery.identify(dev.ip) else null
            runOnUiThread {
                if (isFinishing || isDestroyed || generation != current) return@runOnUiThread
                setChecking(false)
                if (model != null) {
                    prefs.remember(dev.copy(model = model.ifBlank { identity?.model ?: name }, sn = identity?.sn?.ifBlank { dev.sn } ?: dev.sn))
                    setResult(RESULT_OK)
                    finish()
                } else {
                    b.scanStatus.text = getString(R.string.connect_test_fail)
                }
            }
        }.apply { isDaemon = true }.start()
    }

    private fun isValidIp(ip: String): Boolean {
        if (ip.isEmpty() || ip.length > 15) return false
        val parts = ip.split(".")
        if (parts.size != 4) return false
        return parts.all { p ->
            p.isNotEmpty() && p.length <= 3 && p.all { it in '0'..'9' } &&
                (p.toIntOrNull() ?: 999) in 0..255
        }
    }

    private class DeviceAdapter(
        private val items: List<RemoteDiscovery.RemoteDevice>,
        private val onClick: (RemoteDiscovery.RemoteDevice) -> Unit
    ) : RecyclerView.Adapter<DeviceAdapter.VH>() {

        class VH(val b: ItemRemoteDeviceBinding) : RecyclerView.ViewHolder(b.root)

        override fun onCreateViewHolder(parent: ViewGroup, viewType: Int): VH {
            return VH(ItemRemoteDeviceBinding.inflate(LayoutInflater.from(parent.context), parent, false))
        }

        override fun getItemCount(): Int = items.size

        override fun onBindViewHolder(holder: VH, position: Int) {
            val d = items[position]
            holder.b.deviceModel.text = d.model
            val info = buildString {
                append(d.ip)
                if (d.sn.isNotEmpty()) {
                    append(" · SN ")
                    append(d.sn)
                }
            }
            holder.b.deviceInfo2.text = info
            holder.b.root.setOnClickListener { onClick(d) }
        }
    }
}

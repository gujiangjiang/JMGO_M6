package com.gujiangjiang.jmgocontrol.remote.status

import android.os.Bundle
import android.widget.ProgressBar
import android.widget.TextView
import android.widget.Button
import com.gujiangjiang.jmgocontrol.R
import com.gujiangjiang.jmgocontrol.core.AppPrefs
import com.gujiangjiang.jmgocontrol.core.BaseActivity
import com.gujiangjiang.jmgocontrol.databinding.ActivitySettingsSimpleBinding
import com.gujiangjiang.jmgocontrol.remote.adb.DirectAdb
import com.gujiangjiang.jmgocontrol.remote.adb.AdbStats
import com.gujiangjiang.jmgocontrol.ui.Formatters
import org.json.JSONObject
import java.text.DateFormat
import java.util.Date

class StatusActivity : BaseActivity() {
    private lateinit var b: ActivitySettingsSimpleBinding
    private val prefs by lazy { AppPrefs(this) }
    private val labels = mutableMapOf<String, TextView>()
    private val bars = mutableMapOf<String, ProgressBar>()
    private var revision = 0
    private val poll = Runnable { refresh() }
    private val snapshot = JSONObject()
    private var lastUpdate: String? = null
    private var failures = 0
    private var adb: DirectAdb? = null
    private val stats = AdbStats()

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        b = ActivitySettingsSimpleBinding.inflate(layoutInflater)
        setContentView(b.root)
        b.title.setText(R.string.remote_status)
        val pad = (14 * resources.displayMetrics.density).toInt()
        fun row(key: String, title: String, meter: Boolean = false) {
            val label = TextView(this).apply {
                textSize = 15f
                setTextColor(getColor(R.color.text_primary))
                setPadding(pad, pad, pad, pad)
                tag = title
            }
            labels[key] = label
            b.container.addView(label)
            if (meter) {
                val bar = ProgressBar(this, null, android.R.attr.progressBarStyleHorizontal)
                bars[key] = bar
                b.container.addView(bar)
            }
        }
        row("time", "")
        b.container.addView(Button(this).apply {
            setText(R.string.retry_adb)
            setOnClickListener {
                adb?.close(); adb = null
                failures = 0
                b.root.removeCallbacks(poll)
                refresh()
            }
        })
        row("cpu", "CPU", true)
        row("ram", getString(R.string.remote_memory), true)
        row("rom", getString(R.string.remote_storage), true)
        row("model", getString(R.string.about_model))
        row("ip", "IP")
        row("sn", getString(R.string.about_sn))
        row("android", "Android")
        row("firmware", getString(R.string.remote_fw))
        render(JSONObject(), getString(R.string.status_checking))
    }

    override fun onStart() { super.onStart(); refresh() }
    override fun onStop() {
        adb?.close(); adb = null
        revision++
        b.root.removeCallbacks(poll)
        super.onStop()
    }

    private fun refresh() {
        val current = ++revision
        val connection = adb ?: DirectAdb(prefs.lastRemoteIp).also {
            adb = it
            if (lastUpdate == null) render(snapshot, getString(R.string.live_wait))
        }
        Thread {
            val result = runCatching { connection.statistics() }
            runOnUiThread {
                if (revision != current) return@runOnUiThread
                val sample = result.getOrNull()?.let { stats.sample(it) }
                if (sample == null || !(sample.has("ramTotal") || sample.has("cpuPercent") || sample.has("cpuState"))) {
                    connection.close(); adb = null
                    val error = result.exceptionOrNull()
                    render(snapshot, lastUpdate?.let { getString(R.string.stale_adb, it) }
                        ?: getString(R.string.live_connect_error))
                    if (error !is DirectAdb.Authorization && error !is DirectAdb.Identity) {
                        b.root.postDelayed(poll, if (++failures == 1) 0L else 5000L)
                    }
                    return@runOnUiThread
                }
                failures = 0
                sample.keys().forEach { key -> snapshot.put(key, sample.get(key)) }
                lastUpdate = DateFormat.getTimeInstance().format(Date())
                render(snapshot, getString(R.string.live_adb) + " · " + lastUpdate)
                b.root.postDelayed(poll, 2000)
            }
        }.start()
    }

    private fun render(data: JSONObject, note: String) {
        for ((key, label) in labels) {
            val value = when (key) {
                "time" -> note
                "ip" -> prefs.lastRemoteIp
                "cpu" -> {
                    val percent = data.optInt("cpuPercent", -1)
                    bars[key]?.progress = percent.coerceAtLeast(0)
                    when {
                        percent >= 0 -> "$percent%"
                        data.optString("cpuState") == "sampling" -> getString(R.string.status_checking)
                        data.optString("cpuState") == "unavailable" -> getString(R.string.cpu_unavailable)
                        else -> "—"
                    }
                }
                "ram", "rom" -> {
                    val used = data.optLong(key + "Used")
                    val total = data.optLong(key + "Total")
                    val percent = if (total > 0) (used * 100 / total).toInt() else 0
                    bars[key]?.progress = percent
                    if (total > 0) "${Formatters.size(used)} / ${Formatters.size(total)}  ·  $percent%" else "—"
                }
                else -> if (!data.isNull(key)) data.optString(key) else if (key == "model") prefs.lastRemoteName else "—"
            }
            label.text = if (key == "time") value else "${label.tag}    $value"
        }
    }
}

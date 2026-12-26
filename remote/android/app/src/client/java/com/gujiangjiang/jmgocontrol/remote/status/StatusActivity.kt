package com.gujiangjiang.jmgocontrol.remote.status

import android.os.Bundle
import android.widget.ProgressBar
import android.widget.TextView
import android.widget.ImageButton
import android.widget.LinearLayout
import android.view.Gravity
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
    private var stats = AdbStats()

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        b = ActivitySettingsSimpleBinding.inflate(layoutInflater)
        setContentView(b.root)
        b.title.setText(R.string.remote_status)
        val pad = (14 * resources.displayMetrics.density).toInt()
        val header = LinearLayout(this).apply { gravity = Gravity.CENTER_VERTICAL }
        b.root.removeView(b.title)
        header.addView(b.title, LinearLayout.LayoutParams(0, -2, 1f))
        header.addView(ImageButton(this).apply {
            setImageResource(R.drawable.pad_refresh)
            setBackgroundResource(R.drawable.bg_key)
            contentDescription = getString(R.string.fs_refresh)
            setOnClickListener {
                adb?.close(); adb = null
                failures = 0
                b.root.removeCallbacks(poll)
                render(snapshot, getString(R.string.status_checking))
                refresh()
            }
        }, LinearLayout.LayoutParams(pad * 4, pad * 4).apply { marginEnd = pad })
        b.root.addView(header, 0)
        fun card() = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundResource(R.drawable.bg_entry)
            setPadding(pad, pad / 2, pad, pad)
            b.container.addView(this, LinearLayout.LayoutParams(-1, -2).apply { topMargin = pad })
        }
        var panel = card()
        fun row(key: String, title: String, meter: Boolean = false) {
            val line = LinearLayout(this).apply {
                gravity = Gravity.CENTER_VERTICAL
                setPadding(0, pad, 0, pad / 2)
            }
            if (title.isNotEmpty()) line.addView(TextView(this).apply {
                text = title
                textSize = 14f
                setTextColor(getColor(R.color.text_secondary))
            }, LinearLayout.LayoutParams(0, -2, 2f))
            val label = TextView(this).apply {
                if (meter || key == "time") typeface = android.graphics.Typeface.MONOSPACE
                textSize = if (key == "time") 13f else 15f
                gravity = if (key == "time") Gravity.START else Gravity.END
                setTextColor(getColor(if (key == "time") R.color.teal else R.color.text_primary))
                setTextIsSelectable(!meter && key != "time")
            }
            labels[key] = label
            line.addView(label, LinearLayout.LayoutParams(0, -2, 3f))
            panel.addView(line)
            if (meter) {
                val bar = ProgressBar(this, null, android.R.attr.progressBarStyleHorizontal)
                bar.progressTintList = android.content.res.ColorStateList.valueOf(getColor(R.color.teal))
                bars[key] = bar
                panel.addView(bar, -1, pad)
            }
        }
        row("time", "")
        row("cpu", "CPU", true)
        row("ram", getString(R.string.remote_memory), true)
        row("rom", getString(R.string.remote_storage), true)
        panel = card()
        panel.addView(TextView(this).apply {
            setText(R.string.sys_about)
            setTextColor(getColor(R.color.text_primary))
            textSize = 18f
            setCompoundDrawablesWithIntrinsicBounds(R.drawable.ic_projector, 0, 0, 0)
            compoundDrawablePadding = pad
            setPadding(0, pad, 0, pad / 2)
        })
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

    internal fun recovered() {
        b.root.removeCallbacks(poll)
        adb?.close(); adb = null
        refresh()
    }

    private fun refresh() {
        val current = ++revision
        val connection = adb ?: DirectAdb(prefs.lastRemoteIp).also {
            stats = AdbStats()
            adb = it
            if (lastUpdate == null) render(snapshot, getString(R.string.live_wait))
        }
        Thread {
            val result = runCatching { connection.statistics() }
            runOnUiThread {
                if (revision != current) return@runOnUiThread
                val sample = result.getOrNull()?.let { stats.sample(it) }
                if (sample == null || !(sample.has("ramTotal") || sample.has("romTotal") || sample.has("cpuPercent") || sample.has("cpuState"))) {
                    connection.close(); adb = null
                    val error = result.exceptionOrNull()
                    render(snapshot, when (error) {
                        is DirectAdb.Authorization -> getString(R.string.status_authorize)
                        is DirectAdb.Identity -> getString(R.string.status_unlock)
                        else -> lastUpdate?.let { getString(R.string.stale_adb, it) }
                            ?: getString(R.string.live_connect_error)
                    })
                    if (error !is DirectAdb.Authorization && error !is DirectAdb.Identity) {
                        b.root.postDelayed(poll, if (++failures == 1) 0L else 5000L)
                    }
                    return@runOnUiThread
                }
                failures = 0
                snapshot.remove("cpuPercent")
                snapshot.remove("cpuState")
                if (!sample.has("cpuPercent") && !sample.has("cpuState")) snapshot.put("cpuState", "unavailable")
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
            label.text = value
        }
    }
}

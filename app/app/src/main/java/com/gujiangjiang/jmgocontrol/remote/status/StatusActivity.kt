package com.gujiangjiang.jmgocontrol.remote.status

import android.os.Bundle
import android.widget.ProgressBar
import android.widget.TextView
import android.widget.EditText
import android.widget.Button
import androidx.appcompat.app.AlertDialog
import com.gujiangjiang.jmgocontrol.R
import com.gujiangjiang.jmgocontrol.core.AppPrefs
import com.gujiangjiang.jmgocontrol.core.BaseActivity
import com.gujiangjiang.jmgocontrol.databinding.ActivitySettingsSimpleBinding
import com.gujiangjiang.jmgocontrol.remote.agent.AgentClient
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
    private var direct = false
    private var adb: DirectAdb? = null
    private var stats = AdbStats()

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
            setText(R.string.live_adb)
            setOnClickListener {
                AlertDialog.Builder(this@StatusActivity).setMessage(R.string.live_tip)
                    .setNegativeButton(R.string.dialog_cancel, null)
                    .setPositiveButton(R.string.dialog_ok) { _, _ -> switchSource(true) }.show()
            }
        })
        b.container.addView(Button(this).apply {
            setText(R.string.tb_pin_title)
            setOnClickListener { editPin() }
        })
        row("cpu", "CPU", true)
        row("ram", getString(R.string.remote_memory), true)
        row("rom", getString(R.string.remote_storage), true)
        row("model", getString(R.string.about_model))
        row("ip", "IP")
        row("sn", getString(R.string.about_sn))
        row("android", "Android")
        row("firmware", getString(R.string.remote_fw))
        row("dlp", getString(R.string.about_dlp))
        row("mcu", getString(R.string.about_mcu))
        row("dmdType", getString(R.string.remote_dmd))
        row("dmdVersion", getString(R.string.dmd_version))
        render(JSONObject(), getString(R.string.status_checking))
    }

    override fun onStart() { super.onStart(); refresh() }
    override fun onStop() {
        adb?.close(); adb = null
        revision++
        b.root.removeCallbacks(poll)
        super.onStop()
    }

    private fun editPin() {
        val field = EditText(this).apply {
            inputType = android.text.InputType.TYPE_CLASS_NUMBER or android.text.InputType.TYPE_NUMBER_VARIATION_PASSWORD
            setHint(R.string.tb_pin_hint)
            setText(prefs.agentClientPin)
        }
        AlertDialog.Builder(this).setTitle(R.string.tb_pin_title).setMessage(R.string.tb_pin_msg)
            .setView(field).setNegativeButton(R.string.dialog_cancel, null)
            .setPositiveButton(R.string.dialog_ok) { _, _ ->
                prefs.agentClientPin = field.text.toString().trim()
                switchSource(false)
            }.show()
    }

    private fun switchSource(useAdb: Boolean) {
        adb?.close(); adb = null
        b.root.removeCallbacks(poll)
        direct = useAdb
        refresh()
    }

    private fun refresh() {
        val current = ++revision
        if (direct) {
            val connection = adb ?: DirectAdb(prefs.lastRemoteIp).also {
                adb = it
                stats = AdbStats()
                render(JSONObject(), getString(R.string.live_wait))
            }
            val sampler = stats
            Thread {
                val data = runCatching { sampler.sample(connection.statistics()) }.getOrNull()
                runOnUiThread {
                    if (revision != current) return@runOnUiThread
                    if (data == null) {
                        connection.close(); adb = null
                        render(JSONObject(), getString(R.string.live_connect_error))
                    } else {
                        render(data, getString(R.string.live_adb) + " · " + DateFormat.getTimeInstance().format(Date()))
                        b.root.postDelayed(poll, 2000)
                    }
                }
            }.start()
            return
        }
        if (prefs.agentClientPin.isBlank()) {
            render(JSONObject(), getString(R.string.live_adb) + " / " + getString(R.string.tb_pin_title))
            return
        }
        val client = AgentClient(prefs.lastRemoteIp, pin = prefs.agentClientPin)
        Thread {
            val result = client.get("/status", 4000)
            val json = if (result.code == 404) client.get("/info", 4000).json() else result.json()
            runOnUiThread {
                if (revision != current) return@runOnUiThread
                val note = when {
                    result.code == 403 -> getString(R.string.remote_pin_error)
                    result.code == 404 -> getString(R.string.remote_old_agent)
                    !result.ok || json == null -> getString(R.string.remote_agent_error)
                    else -> getString(R.string.remote_updated, DateFormat.getTimeInstance().format(Date()))
                }
                render(json ?: JSONObject(), note)
                if (result.code !in listOf(403, 404)) b.root.postDelayed(poll, 2000)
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

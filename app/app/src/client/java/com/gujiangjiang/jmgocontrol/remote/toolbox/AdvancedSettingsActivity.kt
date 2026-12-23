package com.gujiangjiang.jmgocontrol.remote.toolbox

import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.provider.OpenableColumns
import android.view.View
import android.widget.SeekBar
import android.widget.Toast
import androidx.appcompat.app.AlertDialog
import com.gujiangjiang.jmgocontrol.R
import com.gujiangjiang.jmgocontrol.core.AppPrefs
import com.gujiangjiang.jmgocontrol.core.BaseActivity
import com.gujiangjiang.jmgocontrol.databinding.ActivityAdvancedSettingsBinding
import com.gujiangjiang.jmgocontrol.holatek.HolatekCmd
import com.gujiangjiang.jmgocontrol.remote.agent.AgentClient
import com.gujiangjiang.jmgocontrol.remote.session.RemoteSession
import com.gujiangjiang.jmgocontrol.threading.onUi
import java.net.URLEncoder

class AdvancedSettingsActivity : BaseActivity() {

    private lateinit var b: ActivityAdvancedSettingsBinding
    private lateinit var prefs: AppPrefs
    private lateinit var session: RemoteSession
    private var maxBright = 100
    private var floorBright = 8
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
        b.brightnessCard.visibility = View.GONE
        b.rowInstall.visibility = View.GONE
        b.rowPkgReset.visibility = View.GONE

        b.rowInstall.setOnClickListener { pickApk() }
        b.rowPkgReset.setOnClickListener { confirmPkgReset() }

        b.tbBright.setOnSeekBarChangeListener(object : SeekBar.OnSeekBarChangeListener {
            override fun onProgressChanged(seekBar: SeekBar?, progress: Int, fromUser: Boolean) {
                if (fromUser) b.tbBrightValue.text = (progress + floorBright).toString()
            }

            override fun onStartTrackingTouch(seekBar: SeekBar?) {}

            override fun onStopTrackingTouch(seekBar: SeekBar?) {
                val v = (seekBar?.progress ?: 0) + floorBright
                setBrightness(v)
            }
        })

    }

    private fun client(): AgentClient = session.client(prefs.agentClientPin)

    private fun status(s: String) {
        onUi(this) { b.tbStatus.text = s }
    }

    private fun refreshInfo() {
        if (prefs.agentClientPin.isBlank()) { askPin(); return }
        status(getString(R.string.tb_connecting))
        Thread {
            val ping = session.client("").get("/ping", 6000)
            if (!ping.ok) {
                onUi(this) {
                    b.tbState.setText(R.string.advanced_guide)
                    status(getString(R.string.tb_offline_hint))
                }
                return@Thread
            }
            val info = client().get("/info")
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
            val j = info.json() ?: return@Thread
            maxBright = j.optInt("brightnessMax", 100).coerceAtLeast(1)
            floorBright = j.optInt("brightnessFloor", 8).coerceIn(0, maxBright / 2)
            val cur = j.optInt("brightness", floorBright)
            onUi(this) {
                b.tbState.text = getString(R.string.tb_ready)
                b.connectAssistant.visibility = View.GONE
                b.brightnessCard.visibility = View.VISIBLE
                b.rowInstall.visibility = View.VISIBLE
                b.rowPkgReset.visibility = View.VISIBLE
                status("")
                b.tbBright.max = (maxBright - floorBright).coerceAtLeast(1)
                b.tbBright.progress = (cur - floorBright).coerceIn(0, b.tbBright.max)
                b.tbBrightValue.text = cur.toString()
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

    private fun setBrightness(v: Int) {
        b.tbBrightValue.text = v.toString()
        Thread {
            val r = client().get(
                "/settings/set?service=${HolatekCmd.SVC_DLP}&cmd=${HolatekCmd.LUMINANCE}&value=$v"
            )
            status(
                if (r.ok) getString(R.string.tb_brightness_set, v)
                else getString(R.string.tb_fail, r.error ?: r.text())
            )
        }.apply { isDaemon = true }.start()
    }

    private fun pickApk() {
        try {
            val i = Intent(Intent.ACTION_GET_CONTENT).apply {
                type = "application/vnd.android.package-archive"
                addCategory(Intent.CATEGORY_OPENABLE)
            }
            startActivityForResult(i, REQ_APK)
        } catch (t: Throwable) {
            Toast.makeText(this, R.string.tb_pick_fail, Toast.LENGTH_SHORT).show()
        }
    }

    private fun confirmPkgReset() {
        AlertDialog.Builder(this)
            .setTitle(R.string.tb_pkgreset)
            .setMessage(R.string.tb_pkgreset_msg)
            .setPositiveButton(R.string.dialog_ok) { _, _ ->
                status(getString(R.string.tb_working))
                Thread {
                    val r = client().post("/pkgreset", ByteArray(0), 30000)
                    val j = r.json()
                    val ok = j?.optBoolean("ok") ?: false
                    status(getString(if (ok) R.string.tb_pkgreset_ok else R.string.tb_fail, j?.optString("message") ?: (r.error ?: "")))
                }.apply { isDaemon = true }.start()
            }
            .setNegativeButton(R.string.dialog_cancel, null)
            .show()
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != REQ_APK || resultCode != RESULT_OK) return
        val uri: Uri = data?.data ?: return
        val fileName = runCatching {
            contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use {
                if (it.moveToFirst()) it.getString(0) else null
            }
        }.getOrNull()
        if (fileName == null || !fileName.endsWith(".apk", true)) {
            status(getString(R.string.tb_pick_fail)); return
        }
        AlertDialog.Builder(this).setTitle(R.string.adb_install)
            .setMessage(getString(R.string.adb_install_confirm, session.ip, fileName))
            .setNegativeButton(R.string.dialog_cancel, null)
            .setPositiveButton(R.string.adb_install) { _, _ -> install(uri, fileName) }.show()
    }

    private fun install(uri: Uri, fileName: String) {
        status(getString(R.string.tb_install_working))
        Thread {
            try {
                val bytes = checkNotNull(contentResolver.openInputStream(uri)).use {
                    com.gujiangjiang.jmgocontrol.remote.adb.AdbTool.readFile(it)
                }
                val enc = URLEncoder.encode(fileName, "UTF-8")
                val r = client().post("/install?name=" + enc, bytes)
                val j = r.json()
                val ok = j?.optBoolean("ok") ?: false
                val msg = j?.optString("message") ?: (r.error ?: "")
                status(getString(if (ok) R.string.tb_install_ok else R.string.tb_fail, msg.take(300)))
            } catch (t: Throwable) {
                status(getString(R.string.tb_fail, t.message ?: t.javaClass.simpleName))
            }
        }.apply { isDaemon = true }.start()
    }

    companion object {
        const val EXTRA_IP = "ip"
        const val EXTRA_NAME = "name"
        private const val REQ_APK = 2101
    }
}

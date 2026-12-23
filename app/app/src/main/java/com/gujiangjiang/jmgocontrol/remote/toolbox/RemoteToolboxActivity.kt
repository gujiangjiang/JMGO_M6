package com.gujiangjiang.jmgocontrol.remote.toolbox

import android.content.Intent
import android.graphics.BitmapFactory
import android.net.Uri
import android.os.Bundle
import android.provider.OpenableColumns
import android.view.View
import android.widget.ImageView
import android.widget.SeekBar
import android.widget.Toast
import androidx.appcompat.app.AlertDialog
import com.gujiangjiang.jmgocontrol.R
import com.gujiangjiang.jmgocontrol.core.AppPrefs
import com.gujiangjiang.jmgocontrol.core.BaseActivity
import com.gujiangjiang.jmgocontrol.databinding.ActivityRemoteToolboxBinding
import com.gujiangjiang.jmgocontrol.holatek.HolatekCmd
import com.gujiangjiang.jmgocontrol.remote.agent.AgentClient
import com.gujiangjiang.jmgocontrol.remote.session.RemoteSession
import com.gujiangjiang.jmgocontrol.remote.adb.DirectAdb
import com.gujiangjiang.jmgocontrol.threading.onUi
import com.gujiangjiang.jmgocontrol.remote.ScreenshotAlbum
import java.net.URLEncoder

class RemoteToolboxActivity : BaseActivity() {

    private lateinit var b: ActivityRemoteToolboxBinding
    private lateinit var prefs: AppPrefs
    private lateinit var session: RemoteSession
    private var maxBright = 100
    private var floorBright = 8
    private var pinAsked = false
    private val album = ScreenshotAlbum(this, ::doScreenshot)

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        b = ActivityRemoteToolboxBinding.inflate(layoutInflater)
        setContentView(b.root)
        prefs = AppPrefs(this)
        session = RemoteSession.fromExtras(
            intent.getStringExtra(EXTRA_IP),
            intent.getStringExtra(EXTRA_NAME),
            prefs
        )

        b.tbDevice.text = getString(R.string.tb_device_line, session.displayName, session.ip)
        b.tbState.text = getString(R.string.live_adb)
        b.connectAssistant.setOnClickListener { refreshInfo() }
        b.tbBright.isEnabled = false
        b.rowInstall.visibility = View.GONE
        b.rowFiles.visibility = View.GONE
        b.rowPkgReset.visibility = View.GONE

        b.rowShot.setOnClickListener { album.requestCapture() }
        b.rowInstall.setOnClickListener { pickApk() }
        b.rowPkgReset.setOnClickListener { confirmPkgReset() }
        b.rowFiles.setOnClickListener { openFiles() }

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
                    b.tbState.text = getString(R.string.tb_offline)
                    status(getString(R.string.tb_offline_hint))
                }
                return@Thread
            }
            val info = client().get("/info")
            if (info.code == 403) {
                onUi(this) {
                    b.tbState.text = getString(R.string.tb_need_pin)
                    askPin()
                }
                return@Thread
            }
            if (!info.ok) {
                onUi(this) {
                    b.tbState.text = getString(R.string.tb_offline)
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
                b.tbBright.isEnabled = true
                b.rowInstall.visibility = View.VISIBLE
                b.rowFiles.visibility = View.VISIBLE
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
        val context = this
        val dp = resources.displayMetrics.density
        val layout = android.widget.LinearLayout(this).apply {
            orientation = android.widget.LinearLayout.VERTICAL
            gravity = android.view.Gravity.CENTER
        }
        val dots = android.widget.TextView(this).apply {
            textSize = 24f
            gravity = android.view.Gravity.CENTER
            setTextColor(getColor(R.color.text_primary))
        }
        layout.addView(dots, -1, (60 * dp).toInt())
        var pin = ""
        fun render() {
            dots.text = (0 until 6).joinToString("  ") { if (it < pin.length) "●" else "○" }
            dots.contentDescription = getString(R.string.pin_count, pin.length)
        }
        render()
        val dialog = AlertDialog.Builder(this).setTitle(R.string.tb_pin_title).setMessage(R.string.tb_pin_msg)
            .setView(android.widget.ScrollView(this).apply { addView(layout) })
            .setOnDismissListener { pinAsked = false }.create()
        for (group in listOf(1,2,3,4,5,6,7,8,9,-1,0,-2).chunked(3)) {
            val row = android.widget.LinearLayout(this)
            layout.addView(row)
            for (key in group) {
                val button = com.google.android.material.button.MaterialButton(context).apply {
                    cornerRadius = (36 * dp).toInt()
                    insetTop = 0; insetBottom = 0
                    setPadding(0, 0, 0, 0)
                    isAllCaps = false
                    textSize = if (key < 0) 13f else 25f
                    text = when (key) {
                        -1 -> getString(R.string.dialog_cancel)
                        -2 -> getString(R.string.pin_back)
                        else -> key.toString()
                    }
                    setOnClickListener {
                        when (key) {
                            -1 -> dialog.dismiss()
                            -2 -> pin = pin.dropLast(1)
                            else -> pin += key.toString()
                        }
                        render()
                        if (pin.length == 6) {
                            prefs.agentClientPin = pin
                            dialog.dismiss()
                            refreshInfo()
                        }
                    }
                }
                val size = minOf(68, (resources.displayMetrics.widthPixels / dp / 4.5).toInt())
                row.addView(button, android.widget.LinearLayout.LayoutParams((size * dp).toInt(), (size * dp).toInt()).apply {
                    val margin = (5 * dp).toInt()
                    setMargins(margin, margin, margin, margin)
                })
            }
        }
        dialog.show()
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

    private fun doScreenshot() {
        status(getString(R.string.tb_shot_working))
        Thread {
            val bytes = runCatching { DirectAdb(session.ip).use { it.screenshot() } }.getOrNull()
            if (bytes == null) {
                status(getString(R.string.live_connect_error))
                return@Thread
            }
            val bmp = BitmapFactory.decodeByteArray(bytes, 0, bytes.size)
            val saved = bmp != null && album.save(bytes)
            onUi(this) {
                status(getString(if (saved) R.string.live_saved else R.string.live_failed))
                if (bmp != null) {
                    val iv = ImageView(this)
                    iv.setImageBitmap(bmp)
                    AlertDialog.Builder(this)
                        .setTitle(R.string.tb_shot_preview)
                        .setView(iv)
                        .setPositiveButton(R.string.dialog_ok, null)
                        .show()
                }
            }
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

    private fun openFiles() {
        startActivity(
            Intent(this, RemoteFilesActivity::class.java)
                .putExtra(RemoteFilesActivity.EXTRA_IP, session.ip)
                .putExtra(RemoteFilesActivity.EXTRA_NAME, session.name)
        )
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != REQ_APK || resultCode != RESULT_OK) return
        val uri: Uri = data?.data ?: return
        status(getString(R.string.tb_install_working))
        Thread {
            try {
                val resolver = contentResolver
                val bytes = resolver.openInputStream(uri)?.use { it.readBytes() } ?: ByteArray(0)
                var fileName = "push.apk"
                resolver.query(uri, null, null, null, null)?.use { c ->
                    val idx = c.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                    if (idx >= 0 && c.moveToFirst()) fileName = c.getString(idx) ?: fileName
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

package com.gujiangjiang.jmgocontrol.remote.toolbox

import android.content.Intent
import android.graphics.BitmapFactory
import android.os.Bundle
import android.widget.ImageView
import androidx.appcompat.app.AlertDialog
import com.gujiangjiang.jmgocontrol.R
import com.gujiangjiang.jmgocontrol.core.AppPrefs
import com.gujiangjiang.jmgocontrol.core.BaseActivity
import com.gujiangjiang.jmgocontrol.databinding.ActivityRemoteToolboxBinding
import com.gujiangjiang.jmgocontrol.remote.session.RemoteSession
import com.gujiangjiang.jmgocontrol.remote.adb.DirectAdb
import com.gujiangjiang.jmgocontrol.remote.adb.AdbTool
import com.gujiangjiang.jmgocontrol.threading.onUi
import com.gujiangjiang.jmgocontrol.remote.ScreenshotAlbum

class RemoteToolboxActivity : BaseActivity() {

    private lateinit var b: ActivityRemoteToolboxBinding
    private lateinit var prefs: AppPrefs
    private lateinit var session: RemoteSession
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
        b.tbState.text = "ADB"
        b.tbStatus.setText(R.string.adb_guide)
        b.rowShot.setOnClickListener { album.requestCapture() }
        b.rowControls.setOnClickListener { open(ProjectorSettingsActivity::class.java) }
        b.rowFiles.setOnClickListener { open(RemoteFilesActivity::class.java) }
        b.rowLogs.setOnClickListener { open(AdbLogsActivity::class.java) }
        b.rowApps.setOnClickListener { open(AdbAppsActivity::class.java) }
        b.rowPkgReset.setOnClickListener {
            AlertDialog.Builder(this).setTitle(R.string.tb_pkgreset)
                .setMessage("${session.ip}\n${getString(R.string.tb_pkgreset_msg)}")
                .setNegativeButton(R.string.dialog_cancel, null)
                .setPositiveButton(R.string.dialog_ok) { _, _ ->
                    b.rowPkgReset.isEnabled = false
                    status(getString(R.string.tb_working))
                    Thread {
                        val ok = runCatching { DirectAdb(session.ip).use { AdbTool.resetInstaller(it) } }.isSuccess
                        onUi(this) {
                            b.rowPkgReset.isEnabled = true
                            b.tbStatus.setText(if (ok) R.string.adb_done else R.string.adb_error)
                        }
                    }.start()
                }.show()
        }
    }

    private fun open(type: Class<*>) = startActivity(Intent(this, type)
        .putExtra(EXTRA_IP, session.ip).putExtra(EXTRA_NAME, session.name))

    private fun status(s: String) {
        onUi(this) { b.tbStatus.text = s }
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

    companion object {
        const val EXTRA_IP = "ip"
        const val EXTRA_NAME = "name"
    }
}

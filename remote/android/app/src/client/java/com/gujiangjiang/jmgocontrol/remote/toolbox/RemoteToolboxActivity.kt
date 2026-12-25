package com.gujiangjiang.jmgocontrol.remote.toolbox

import com.google.android.material.dialog.MaterialAlertDialogBuilder
import androidx.appcompat.app.AlertDialog
import android.content.Intent
import android.graphics.BitmapFactory
import android.os.Bundle
import android.view.View
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.TextView
import com.gujiangjiang.jmgocontrol.R
import com.gujiangjiang.jmgocontrol.core.AppPrefs
import com.gujiangjiang.jmgocontrol.core.BaseActivity
import com.gujiangjiang.jmgocontrol.databinding.ActivityRemoteToolboxBinding
import com.gujiangjiang.jmgocontrol.remote.session.RemoteSession
import com.gujiangjiang.jmgocontrol.remote.pad.PreviewFrames
import com.gujiangjiang.jmgocontrol.remote.adb.DirectAdb
import com.gujiangjiang.jmgocontrol.remote.adb.AdbTool
import com.gujiangjiang.jmgocontrol.threading.onUi
import com.gujiangjiang.jmgocontrol.remote.ScreenshotAlbum

class RemoteToolboxActivity : BaseActivity() {

    private lateinit var b: ActivityRemoteToolboxBinding
    private lateinit var prefs: AppPrefs
    private lateinit var session: RemoteSession
    private val album = ScreenshotAlbum(this, ::doScreenshot)
    private var captureDialog: AlertDialog? = null
    private var capture: DirectAdb? = null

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
            MaterialAlertDialogBuilder(this).setTitle(R.string.tb_pkgreset)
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
        if (!b.rowShot.isEnabled) return
        b.rowShot.isEnabled = false
        status(getString(R.string.tb_shot_working))
        val shared = PreviewFrames.take(session.ip)
        if (shared != null) {
            Thread {
                val saved = album.saveFrame(shared)
                onUi(this) {
                    b.rowShot.isEnabled = true
                    status(getString(if (saved) R.string.live_saved else R.string.live_failed))
                    if (saved) showPreview(shared)
                }
            }.apply { isDaemon = true }.start()
            return
        }
        val connection = DirectAdb(session.ip)
        capture = connection
        captureDialog = MaterialAlertDialogBuilder(this)
            .setTitle(R.string.tb_shot_working)
            .setView(android.widget.ProgressBar(this, null, android.R.attr.progressBarStyleHorizontal).apply {
                isIndeterminate = true
                val pad = (24 * resources.displayMetrics.density).toInt()
                setPadding(pad, pad / 2, pad, pad / 2)
            })
            .setNegativeButton(R.string.dialog_cancel) { _, _ -> cancelCapture() }
            .setOnCancelListener { cancelCapture() }
            .show()
        Thread {
            val bytes = runCatching { connection.use { it.screenshot() } }.getOrNull()
            val bmp = bytes?.let {
                val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
                BitmapFactory.decodeByteArray(it, 0, it.size, bounds)
                if (bounds.outWidth in 1..4096 && bounds.outHeight in 1..4096)
                    BitmapFactory.decodeByteArray(it, 0, it.size) else null
            }
            onUi(this) {
                if (capture !== connection) return@onUi
                captureDialog?.dismiss(); captureDialog = null
                capture = null
                if (bytes == null || bmp == null) {
                    b.rowShot.isEnabled = true
                    status(getString(R.string.live_connect_error))
                    return@onUi
                }
                Thread {
                    val saved = album.save(bytes)
                    onUi(this) {
                        b.rowShot.isEnabled = true
                        status(getString(if (saved) R.string.live_saved else R.string.live_failed))
                        if (saved) showPreview(bmp)
                    }
                }.apply { isDaemon = true }.start()
            }
        }.apply { isDaemon = true }.start()
    }

    private fun cancelCapture() {
        capture?.close()
        capture = null
        captureDialog = null
        b.rowShot.isEnabled = true
        b.tbStatus.setText(R.string.adb_guide)
    }

    override fun onDestroy() {
        capture?.close()
        captureDialog?.dismiss()
        super.onDestroy()
    }

    /** 美化预览：自适应缩放 + 圆角 + 背景卡片。 */
    private fun showPreview(bmp: android.graphics.Bitmap) {
        val density = resources.displayMetrics.density
        val box = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = android.view.Gravity.CENTER_HORIZONTAL
            setPadding((16 * density).toInt(), (16 * density).toInt(), (16 * density).toInt(), (8 * density).toInt())
        }
        val maxW = (280 * density).toInt()
        val scale = minOf(1f, maxW.toFloat() / bmp.width)
        val w = (bmp.width * scale).toInt().coerceAtLeast(1)
        val h = (bmp.height * scale).toInt().coerceAtLeast(1)
        val preview = android.graphics.Bitmap.createScaledBitmap(bmp, w, h, true)
        val iv = ImageView(this).apply {
            setImageBitmap(preview)
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT
            )
            clipToOutline = true
            outlineProvider = android.view.ViewOutlineProvider.BACKGROUND
            setBackgroundResource(R.drawable.bg_entry)
            importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO
        }
        box.addView(iv)
        box.addView(TextView(this).apply {
            text = getString(R.string.tb_shot_preview)
            setTextColor(getColor(R.color.text_primary))
            textSize = 14f
            gravity = android.view.Gravity.CENTER
            setPadding(0, (8 * density).toInt(), 0, 0)
        })
        MaterialAlertDialogBuilder(this)
            .setView(android.widget.ScrollView(this).apply { addView(box) })
            .setPositiveButton(R.string.about_done, null)
            .show()
    }

    companion object {
        const val EXTRA_IP = "ip"
        const val EXTRA_NAME = "name"
    }
}

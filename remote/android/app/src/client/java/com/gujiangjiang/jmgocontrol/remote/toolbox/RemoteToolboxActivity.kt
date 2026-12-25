package com.gujiangjiang.jmgocontrol.remote.toolbox

import com.google.android.material.dialog.MaterialAlertDialogBuilder
import android.app.ProgressDialog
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
    private var captureDialog: ProgressDialog? = null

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

    /** 截图：优先取全局预览帧（遥控页播放时共享），否则走 ADB screencap + 进度弹窗。 */
    private fun doScreenshot() {
        if (captureDialog != null) return
        val shared = PreviewFrames.take()
        if (shared != null) {
            status(getString(R.string.tb_shot_working))
            Thread {
                val saved = runCatching { album.saveFrame(shared) }.getOrDefault(false)
                onUi(this) {
                    status(getString(if (saved) R.string.live_saved else R.string.live_failed))
                    if (saved) showPreview(shared)
                }
            }.apply { isDaemon = true }.start()
            return
        }
        status(getString(R.string.tb_shot_working))
        val dialog = ProgressDialog(this).apply {
            setMessage(getString(R.string.tb_shot_working))
            setIndeterminate(true)
            setCancelable(true)
            setOnCancelListener { }
            show()
        }
        captureDialog = dialog
        Thread {
            val bytes = runCatching { DirectAdb(session.ip).use { it.screenshot() } }.getOrNull()
            onUi(this) {
                captureDialog?.dismiss(); captureDialog = null
                if (bytes == null) {
                    status(getString(R.string.live_connect_error))
                    return@onUi
                }
                val bmp = BitmapFactory.decodeByteArray(bytes, 0, bytes.size)
                val saved = bmp != null && album.save(bytes)
                status(getString(if (saved) R.string.live_saved else R.string.live_failed))
                if (bmp != null) showPreview(bmp)
            }
        }.apply { isDaemon = true }.start()
    }

    /** 美化预览：自适应缩放 + 圆角 + 背景卡片。 */
    private fun showPreview(bmp: android.graphics.Bitmap) {
        val density = resources.displayMetrics.density
        val box = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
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
            .setView(box)
            .setPositiveButton(R.string.about_done, null)
            .show()
    }

    companion object {
        const val EXTRA_IP = "ip"
        const val EXTRA_NAME = "name"
    }
}

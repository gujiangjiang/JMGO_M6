package com.gujiangjiang.jmgocontrol.remote.adb

import android.app.Activity
import android.app.Dialog
import android.content.Intent
import android.os.Build
import android.view.Gravity
import android.view.View
import android.widget.LinearLayout
import android.widget.ProgressBar
import android.widget.TextView
import com.google.android.material.dialog.MaterialAlertDialogBuilder
import com.gujiangjiang.jmgocontrol.R
import com.gujiangjiang.jmgocontrol.home.MainActivity
import com.gujiangjiang.jmgocontrol.remote.pad.RemotePadActivity
import com.gujiangjiang.jmgocontrol.remote.status.StatusActivity
import com.gujiangjiang.jmgocontrol.remote.toolbox.*

/** A modal window also intercepts hardware keys and touches over an existing confirmation. */
internal class RecoveryOverlay {
    private var dialog: Dialog? = null
    private var root: View? = null
    private var owner: Activity? = null
    private var message = 0

    fun dismiss() {
        dialog?.dismiss(); dialog = null
        root?.apply {
            alpha = 1f
            if (Build.VERSION.SDK_INT >= 31) setRenderEffect(null)
        }
        root = null; owner = null
    }

    fun render(activity: Activity?, blocked: Boolean, error: Int) {
        if (blocked && owner === activity && message == error && dialog != null) return
        val restore = owner === activity && !blocked
        dismiss()
        if (activity == null || activity.isFinishing || activity.isDestroyed) return
        if (!blocked) {
            if (restore) android.widget.Toast.makeText(activity, R.string.adb_restored, android.widget.Toast.LENGTH_SHORT).show()
            if (restore) when (activity) {
                is RemoteFilesActivity -> activity.recovered()
                is AdbAppsActivity -> activity.recovered()
                is RemotePadActivity -> activity.recovered()
                is AdbLogsActivity -> activity.recovered()
                is ProjectorSettingsActivity -> activity.recovered()
                is StatusActivity -> activity.recovered()
            }
            return
        }
        val pad = activity is RemotePadActivity
        if (!pad && activity !is StatusActivity && activity !is ToolPage &&
            activity !is RemoteToolboxActivity && activity !is RemoteFilesActivity &&
            activity !is ProjectorSettingsActivity) return
        if (activity is RemotePadActivity) activity.stopRepeat()
        owner = activity; message = error
        root = activity.findViewById<View>(android.R.id.content).apply {
            alpha = 0.45f
            if (!pad && Build.VERSION.SDK_INT >= 31) {
                setRenderEffect(android.graphics.RenderEffect.createBlurEffect(12f, 12f, android.graphics.Shader.TileMode.CLAMP))
            }
        }
        val builder = MaterialAlertDialogBuilder(activity).setCancelable(false)
        if (error == 0) {
            val gap = (20 * activity.resources.displayMetrics.density).toInt()
            builder.setView(LinearLayout(activity).apply {
                gravity = Gravity.CENTER
                setPadding(gap, gap, gap, gap)
                addView(ProgressBar(activity), gap, gap)
                addView(TextView(activity).apply {
                    setPadding(gap, 0, 0, 0); textSize = 16f; setText(R.string.adb_reconnecting)
                })
            })
        } else {
            builder.setTitle(R.string.adb_retry_failed).setMessage(error)
                .setPositiveButton(R.string.adb_retry) { _, _ -> AdbLink.retry() }
                .setNegativeButton(R.string.live_exit) { _, _ ->
                    dismiss()
                    AdbLink.select(activity.application, "")
                    activity.startActivity(Intent(activity, MainActivity::class.java)
                        .putExtra("manualConnect", true)
                        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK))
                }
        }
        dialog = builder.show().also {
            if (pad && error == 0) it.window?.setGravity(Gravity.TOP)
        }
    }
}

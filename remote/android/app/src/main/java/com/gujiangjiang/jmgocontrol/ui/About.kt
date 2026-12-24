package com.gujiangjiang.jmgocontrol.ui

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.view.View
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.TextView
import android.widget.Toast
import androidx.appcompat.app.AlertDialog
import com.gujiangjiang.jmgocontrol.BuildConfig
import com.gujiangjiang.jmgocontrol.R

object About {

    private const val REPO_URL = "https://github.com/gujiangjiang/JMGO_M6"

    fun show(activity: Activity) {
        val dp = activity.resources.displayMetrics.density
        val pad = (20 * dp).toInt()
        val box = LinearLayout(activity).apply {
            orientation = LinearLayout.VERTICAL
            gravity = android.view.Gravity.CENTER_HORIZONTAL
            setPadding(pad, (12 * dp).toInt(), pad, 0)
        }

        val logoWrap = androidx.appcompat.widget.AppCompatImageView(activity).apply {
            setImageResource(R.drawable.ic_app_logo)
            layoutParams = LinearLayout.LayoutParams(
                (72 * dp).toInt(), (72 * dp).toInt()
            )
            clipToOutline = true
            outlineProvider = android.view.ViewOutlineProvider.BACKGROUND
            setBackgroundResource(R.drawable.bg_hero_circle)
            importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO
        }
        box.addView(logoWrap)

        box.addView(TextView(activity).apply {
            text = activity.getString(R.string.about_title)
            setTextColor(activity.getColor(R.color.text_primary))
            textSize = 18f
            typeface = android.graphics.Typeface.DEFAULT_BOLD
            gravity = android.view.Gravity.CENTER
            setPadding(0, (14 * dp).toInt(), 0, 0)
        })

        box.addView(TextView(activity).apply {
            text = activity.getString(
                R.string.about_msg_short,
                BuildConfig.VERSION_NAME,
                BuildConfig.VERSION_CODE
            ) + "\n\n" + activity.getString(R.string.feature_title) + "\n" + activity.getString(R.string.feature_summary)
            setTextColor(activity.getColor(R.color.text_secondary))
            textSize = 13f
            setLineSpacing((4 * dp).toFloat(), 1.0f)
            gravity = android.view.Gravity.CENTER
            setPadding(0, (8 * dp).toInt(), 0, 0)
        })

        AlertDialog.Builder(activity)
            .setView(android.widget.ScrollView(activity).apply { addView(box) })
            .setPositiveButton(R.string.about_repo) { _, _ -> openRepo(activity) }
            .setNegativeButton(R.string.dialog_ok, null)
            .show()
    }

    fun openRepo(context: Context) {
        try {
            context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(REPO_URL)))
        } catch (t: Throwable) {
            Toast.makeText(context, R.string.no_browser, Toast.LENGTH_SHORT).show()
        }
    }
}

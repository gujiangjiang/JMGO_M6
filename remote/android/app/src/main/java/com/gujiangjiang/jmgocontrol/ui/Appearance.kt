package com.gujiangjiang.jmgocontrol.ui

import com.google.android.material.dialog.MaterialAlertDialogBuilder
import android.content.Context
import android.view.View
import android.widget.TextView
import androidx.appcompat.app.AppCompatDelegate
import com.gujiangjiang.jmgocontrol.R

object Appearance {
    private val modes = listOf(AppCompatDelegate.MODE_NIGHT_FOLLOW_SYSTEM,
        AppCompatDelegate.MODE_NIGHT_NO, AppCompatDelegate.MODE_NIGHT_YES)
    private val titles = listOf(R.string.lang_system, R.string.theme_light, R.string.theme_dark)
    private fun prefs(context: Context) = context.getSharedPreferences("jmgo_control", Context.MODE_PRIVATE)
    private fun selected(context: Context) = modes.indexOf(prefs(context).getInt("appearance", modes.first())).coerceAtLeast(0)

    fun applyToApp(context: Context) = AppCompatDelegate.setDefaultNightMode(modes[selected(context)])

    fun bind(row: View, value: TextView) {
        val context = row.context
        value.setText(titles[selected(context)])
        row.setOnClickListener {
            MaterialAlertDialogBuilder(context).setTitle(R.string.appearance)
                .setSingleChoiceItems(titles.map { context.getString(it) }.toTypedArray(), selected(context)) { dialog, index ->
                    dialog.dismiss()
                    value.setText(titles[index])
                    prefs(context).edit().putInt("appearance", modes[index]).apply()
                    applyToApp(context)
                }.setNegativeButton(R.string.dialog_cancel, null).show()
        }
    }
}

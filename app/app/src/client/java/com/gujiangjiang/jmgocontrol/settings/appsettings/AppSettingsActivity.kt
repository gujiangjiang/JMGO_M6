package com.gujiangjiang.jmgocontrol.settings.appsettings

import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import com.gujiangjiang.jmgocontrol.remote.toolbox.showPinPad
import android.widget.Toast
import androidx.appcompat.app.AlertDialog
import com.gujiangjiang.jmgocontrol.BuildConfig
import com.gujiangjiang.jmgocontrol.R
import com.gujiangjiang.jmgocontrol.App
import com.gujiangjiang.jmgocontrol.core.AppPrefs
import com.gujiangjiang.jmgocontrol.core.BaseActivity
import com.gujiangjiang.jmgocontrol.databinding.ActivityAppSettingsBinding
import com.gujiangjiang.jmgocontrol.ui.About

class AppSettingsActivity : BaseActivity() {

    private lateinit var b: ActivityAppSettingsBinding
    private lateinit var prefs: AppPrefs

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        b = ActivityAppSettingsBinding.inflate(layoutInflater)
        setContentView(b.root)
        prefs = AppPrefs(this)

        b.rowPin.setOnClickListener {
            showPinPad { pin -> prefs.agentClientPin = pin; render() }
        }
        b.rowRepo.setOnClickListener { openRepo() }
        b.rowAbout.setOnClickListener { showAboutDialog() }
        b.rowLang.setOnClickListener { showLangDialog() }
        render()
    }

    private fun showLangDialog() {
        val values = arrayOf(AppPrefs.LANG_SYSTEM, AppPrefs.LANG_ZH, AppPrefs.LANG_EN)
        val labels = arrayOf(
            getString(R.string.lang_system),
            getString(R.string.lang_zh),
            getString(R.string.lang_en)
        )
        val pad = (8 * resources.displayMetrics.density).toInt()
        val box = android.widget.LinearLayout(this).apply {
            orientation = android.widget.LinearLayout.VERTICAL
            setPadding(pad, pad, pad, pad)
        }
        val dialog = AlertDialog.Builder(this)
            .setTitle(R.string.as_lang)
            .setView(box)
            .setNegativeButton(R.string.dialog_cancel, null)
            .create()
        for (i in values.indices) {
            val tv = android.widget.TextView(this).apply {
                text = labels[i]
                textSize = 16f
                val selected = prefs.lang == values[i]
                setTextColor(getColor(if (selected) R.color.accent else R.color.text_primary))
                setPadding(pad * 2, pad * 2, pad * 2, pad * 2)
                isClickable = true
                isFocusable = true
                setOnClickListener {
                    dialog.dismiss()
                    prefs.lang = values[i]
                    App.applyLang(values[i])
                    Toast.makeText(this@AppSettingsActivity, R.string.lang_switched, Toast.LENGTH_SHORT)
                        .show()
                    recreate()
                }
            }
            box.addView(tv)
        }
        dialog.show()
    }

    private fun showAboutDialog() {
        About.show(this)
    }

    private fun render() {
        b.pinValue.text = if (prefs.agentClientPin.isBlank()) getString(R.string.tb_pin_hint) else "••••••"
        b.versionValue.text = getString(
            R.string.build_info,
            BuildConfig.VERSION_NAME,
            BuildConfig.VERSION_CODE
        )
        val langLabel = when (prefs.lang) {
            AppPrefs.LANG_ZH -> getString(R.string.lang_zh)
            AppPrefs.LANG_EN -> getString(R.string.lang_en)
            else -> getString(R.string.lang_system)
        }
        val resolved = androidx.core.os.ConfigurationCompat
            .getLocales(resources.configuration).get(0)
        b.langValue.text =
            if (resolved == null) langLabel else "$langLabel · ${resolved.language}"
    }

    private fun openRepo() {
        try {
            startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(REPO_URL)))
        } catch (e: ActivityNotFoundException) {
            Toast.makeText(this, R.string.no_browser, Toast.LENGTH_SHORT).show()
        }
    }

    companion object {
        private const val REPO_URL = "https://github.com/gujiangjiang/JMGO_M6"
    }
}

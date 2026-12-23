package com.gujiangjiang.jmgocontrol.settings.appsettings

import android.os.Bundle
import com.gujiangjiang.jmgocontrol.remote.toolbox.showPinPad
import com.gujiangjiang.jmgocontrol.BuildConfig
import com.gujiangjiang.jmgocontrol.R
import com.gujiangjiang.jmgocontrol.core.AppPrefs
import com.gujiangjiang.jmgocontrol.core.BaseActivity
import com.gujiangjiang.jmgocontrol.databinding.ActivityAppSettingsBinding
import com.gujiangjiang.jmgocontrol.ui.About
import com.gujiangjiang.jmgocontrol.ui.chooseLanguage
import com.gujiangjiang.jmgocontrol.ui.languageLabel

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
        b.rowRepo.setOnClickListener { About.openRepo(this) }
        b.rowAbout.setOnClickListener { About.show(this) }
        com.gujiangjiang.jmgocontrol.ui.Appearance.bind(b.rowAppearance, b.appearanceValue)
        b.rowLang.setOnClickListener { chooseLanguage(prefs) }
        render()
    }

    private fun render() {
        b.pinValue.text = if (prefs.agentClientPin.isBlank()) getString(R.string.tb_pin_hint) else "••••••"
        b.versionValue.text = getString(
            R.string.build_info,
            BuildConfig.VERSION_NAME,
            BuildConfig.VERSION_CODE
        )
        b.langValue.setText(languageLabel(prefs.lang))
    }
}

package com.gujiangjiang.jmgocontrol.settings.appsettings

import android.content.Intent
import android.os.Bundle
import android.text.InputType
import android.widget.EditText
import android.widget.FrameLayout
import android.widget.Toast
import com.google.android.material.dialog.MaterialAlertDialogBuilder
import com.gujiangjiang.jmgocontrol.BuildConfig
import com.gujiangjiang.jmgocontrol.R
import com.gujiangjiang.jmgocontrol.agent.AgentService
import com.gujiangjiang.jmgocontrol.core.AppPrefs
import com.gujiangjiang.jmgocontrol.core.BaseActivity
import com.gujiangjiang.jmgocontrol.databinding.ActivityAppSettingsBinding
import com.gujiangjiang.jmgocontrol.home.AboutManagerActivity
import com.gujiangjiang.jmgocontrol.ui.About
import com.gujiangjiang.jmgocontrol.ui.chooseLanguage
import com.gujiangjiang.jmgocontrol.ui.languageLabel

class AppSettingsActivity : BaseActivity() {

    private lateinit var b: ActivityAppSettingsBinding
    private lateinit var prefs: AppPrefs
    private val projector by lazy { com.gujiangjiang.jmgocontrol.holatek.HolatekApi.create(this) != null }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        b = ActivityAppSettingsBinding.inflate(layoutInflater)
        setContentView(b.root)
        prefs = AppPrefs(this)

        if (!projector || com.gujiangjiang.jmgocontrol.holatek.HolatekApi.isM6) b.rowBriFloor.visibility = android.view.View.GONE
        else b.rowBriFloor.setOnClickListener { editBrightnessFloor() }
        b.rowAgent.setOnClickListener {
            prefs.agentEnabled = !prefs.agentEnabled
            if (prefs.agentEnabled) {
                AgentService.start(this)
            } else {
                AgentService.stop(this)
            }
            render()
        }
        b.rowAgent.setOnLongClickListener {
            showPinDialog()
            true
        }
        b.rowRepo.setOnClickListener { About.openRepo(this) }
        b.rowAbout.setOnClickListener { startActivity(Intent(this, AboutManagerActivity::class.java)) }
        com.gujiangjiang.jmgocontrol.ui.Appearance.bind(b.rowAppearance, b.appearanceValue)
        b.rowLang.setOnClickListener { chooseLanguage(prefs) }
        render()
    }

    private fun render() {
        b.briFloorValue.text = prefs.brightnessFloor.toString()
        b.agentValue.text = getString(if (prefs.agentEnabled) R.string.on else R.string.off)
        b.agentSub.text = if (prefs.agentEnabled) {
            getString(R.string.agent_sub_on, prefs.agentPin)
        } else {
            getString(R.string.as_agent_sub)
        }
        b.versionValue.text = getString(
            R.string.build_info,
            BuildConfig.VERSION_NAME,
            BuildConfig.VERSION_CODE
        )
        b.langValue.setText(languageLabel(prefs.lang))
    }

    private fun editBrightnessFloor() {
        val et = EditText(this).apply {
            inputType = InputType.TYPE_CLASS_NUMBER
            setText(prefs.brightnessFloor.toString())
            setSelection(text.length)
        }
        val pad = (16 * resources.displayMetrics.density).toInt()
        val wrap = FrameLayout(this).apply {
            setPadding(pad, pad / 2, pad, 0)
            addView(et)
        }
        MaterialAlertDialogBuilder(this)
            .setTitle(R.string.bri_floor_title)
            .setView(wrap)
            .setPositiveButton(R.string.dialog_ok) { _, _ ->
                val v = et.text.toString().toIntOrNull() ?: prefs.brightnessFloor
                prefs.brightnessFloor = v
                render()
            }
            .setNegativeButton(R.string.dialog_cancel, null)
            .show()
    }

    private fun showPinDialog() {
        MaterialAlertDialogBuilder(this)
            .setTitle(R.string.agent_pin_title)
            .setMessage(getString(R.string.agent_pin_msg, prefs.agentPin))
            .setPositiveButton(R.string.agent_regen) { _, _ ->
                val newPin = prefs.regenerateAgentPin()
                if (prefs.agentEnabled) {
                    AgentService.stop(this)
                    AgentService.start(this)
                }
                Toast.makeText(
                    this,
                    getString(R.string.agent_pin_new, newPin),
                    Toast.LENGTH_LONG
                ).show()
                render()
            }
            .setNegativeButton(R.string.dialog_cancel, null)
            .show()
    }
}

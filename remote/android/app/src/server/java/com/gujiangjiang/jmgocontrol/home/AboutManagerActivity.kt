package com.gujiangjiang.jmgocontrol.home

import android.os.Bundle
import android.os.SystemClock
import android.widget.Toast
import com.gujiangjiang.jmgocontrol.BuildConfig
import com.gujiangjiang.jmgocontrol.R
import com.gujiangjiang.jmgocontrol.core.BaseActivity
import com.gujiangjiang.jmgocontrol.databinding.ActivityManagerDetailBinding
import com.gujiangjiang.jmgocontrol.holatek.HolatekApi
import com.gujiangjiang.jmgocontrol.settings.LocalSettingsActivity
import com.gujiangjiang.jmgocontrol.ui.About

class AboutManagerActivity : BaseActivity() {
    private var taps = 0
    private var lastTap = 0L
    private var hint: Toast? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val page = ActivityManagerDetailBinding.inflate(layoutInflater)
        setContentView(page.root)
        page.heading.setText(R.string.about_title)
        page.detail.text = getString(R.string.about_msg_short, BuildConfig.VERSION_NAME, BuildConfig.VERSION_CODE)
        page.detail.isFocusable = true
        page.detail.foreground = getDrawable(R.drawable.fg_about_button)
        page.detail.setOnClickListener { onVersionClick() }
        page.description.setText(R.string.feature_summary)
        page.status.text = packageName
        page.action.setText(R.string.about_repo)
        page.action.setOnClickListener { About.openRepo(this) }
    }

    private fun onVersionClick() {
        val now = SystemClock.elapsedRealtime()
        if (now - lastTap > 2000) resetTaps()
        lastTap = now
        taps++
        if (taps < 4) return
        if (taps == 8) {
            resetTaps()
            if (HolatekApi.create(this) == null) {
                LocalSettingsActivity.showUnsupportedDevice(this)
            } else {
                startActivity(LocalSettingsActivity.labIntent(this))
            }
            return
        }
        hint?.cancel()
        hint = Toast.makeText(this, getString(R.string.lab_remaining, 8 - taps), Toast.LENGTH_SHORT)
        hint?.show()
    }

    private fun resetTaps() {
        taps = 0
        hint?.cancel()
        hint = null
    }

    override fun onPause() {
        resetTaps()
        super.onPause()
    }
}

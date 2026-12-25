package com.gujiangjiang.jmgocontrol.home

import android.os.Bundle
import com.gujiangjiang.jmgocontrol.BuildConfig
import com.gujiangjiang.jmgocontrol.R
import com.gujiangjiang.jmgocontrol.core.BaseActivity
import com.gujiangjiang.jmgocontrol.databinding.ActivityManagerDetailBinding
import com.gujiangjiang.jmgocontrol.ui.About

class AboutManagerActivity : BaseActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val page = ActivityManagerDetailBinding.inflate(layoutInflater)
        setContentView(page.root)
        page.heading.setText(R.string.about_title)
        page.detail.text = getString(R.string.about_msg_short, BuildConfig.VERSION_NAME, BuildConfig.VERSION_CODE)
        page.description.setText(R.string.feature_summary)
        page.status.text = packageName
        page.action.setText(R.string.about_repo)
        page.action.setOnClickListener { About.openRepo(this) }
    }
}

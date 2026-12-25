package com.gujiangjiang.jmgocontrol.settings.system.device

import android.os.Build
import android.os.Bundle
import android.provider.Settings
import com.gujiangjiang.jmgocontrol.settings.system.*
import android.os.Environment
import android.os.StatFs
import com.gujiangjiang.jmgocontrol.R
import com.gujiangjiang.jmgocontrol.core.BaseActivity
import com.gujiangjiang.jmgocontrol.databinding.ActivitySettingsSimpleBinding
import com.gujiangjiang.jmgocontrol.holatek.HolatekApi
import com.gujiangjiang.jmgocontrol.holatek.HolatekCmd
import com.gujiangjiang.jmgocontrol.ui.Formatters
import com.gujiangjiang.jmgocontrol.ui.RowBuilder

class AboutDeviceActivity : BaseActivity() {

    private lateinit var b: ActivitySettingsSimpleBinding
    private var api: HolatekApi? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        b = ActivitySettingsSimpleBinding.inflate(layoutInflater)
        setContentView(b.root)
        b.title.text = getString(R.string.sys_about)
        api = HolatekApi.create(this)

        val rows = RowBuilder(this, b.container)
        rows.addRow(R.drawable.ic_info_settings, getString(R.string.about_model), Build.MODEL, null, null, false)
        rows.addRow(R.drawable.ic_info_settings, getString(R.string.about_fw), "Android ${Build.VERSION.RELEASE} · ${Build.DISPLAY}", null, null, false)
        api?.getString(HolatekCmd.SVC_DLP, HolatekCmd.VERSION_DLP)?.takeIf { it.isNotBlank() }?.let {
            rows.addRow(R.drawable.ic_info_settings, getString(R.string.about_dlp), it, null, null, false)
        }
        api?.getString(HolatekCmd.SVC_DLP, HolatekCmd.VERSION_MCU)?.takeIf { it.isNotBlank() }?.let {
            rows.addRow(R.drawable.ic_info_settings, getString(R.string.about_mcu), it, null, null, false)
        }
        api?.getString(HolatekCmd.SVC_DLP, HolatekCmd.SN)?.takeIf { it.isNotBlank() }?.let {
            rows.addRow(R.drawable.ic_info_settings, getString(R.string.about_sn), it, null, null, false)
        }

        runCatching {
            val mem = android.app.ActivityManager.MemoryInfo()
            getSystemService(android.app.ActivityManager::class.java)?.getMemoryInfo(mem) ?: return@runCatching
            rows.addRow(R.drawable.ic_info_settings, getString(R.string.about_ram),
                "${Formatters.storage(mem.availMem)} / ${Formatters.storage(mem.totalMem)}")
        }
        runCatching {
            val stat = StatFs(Environment.getDataDirectory().absolutePath)
            rows.addRow(R.drawable.ic_info_settings, getString(R.string.about_storage),
                "${Formatters.storage(stat.availableBytes)} / ${Formatters.storage(stat.totalBytes)}")
        }
        rows.addRow(R.drawable.ic_settings, getString(R.string.platform_settings), null, onClick = {
            openSettings(Settings.ACTION_DEVICE_INFO_SETTINGS)
        })
    }
}

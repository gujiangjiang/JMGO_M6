package com.gujiangjiang.jmgocontrol.settings.system.clean

import android.os.Bundle
import android.provider.Settings
import com.gujiangjiang.jmgocontrol.settings.system.*
import com.gujiangjiang.jmgocontrol.R
import com.gujiangjiang.jmgocontrol.core.BaseActivity
import com.gujiangjiang.jmgocontrol.databinding.ActivitySettingsSimpleBinding
import com.gujiangjiang.jmgocontrol.systemapi.SettingBinder
import com.gujiangjiang.jmgocontrol.ui.RowBuilder

/**
 * 一键清理（对应官方桌面「一键优化」）。
 * SettingApi：clearAllAppCache(33) / cleanAllTask(42)。
 */
class CleanSettingsActivity : BaseActivity() {

    private lateinit var b: ActivitySettingsSimpleBinding
    private val binder = SettingBinder(this)

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        b = ActivitySettingsSimpleBinding.inflate(layoutInflater)
        setContentView(b.root)
        b.title.text = getString(R.string.sys_clean)

    }

    private var working = false
    private var status: String? = null

    override fun onResume() {
        super.onResume()
        render()
    }

    private fun render() {
        b.container.removeAllViews()
        val rows = RowBuilder(this, b.container)
        val disk = android.os.Environment.getDataDirectory()
        val size = com.gujiangjiang.jmgocontrol.ui.Formatters
        val available = hasSettingService()
        rows.addRow(R.drawable.ic_clean, getString(R.string.about_storage),
            "${size.size(disk.usableSpace)} / ${size.size(disk.totalSpace)}")
        if (available) {
            rows.addRow(R.drawable.ic_clean, getString(R.string.clean_run), status, enabled = !working, onClick = {
                com.gujiangjiang.jmgocontrol.ui.Dialogs.confirm(this, getString(R.string.clean_run), R.string.clean_confirm) {
                    runClean()
                }
            })
        }
        rows.addRow(R.drawable.ic_settings, getString(R.string.system_storage),
            if (available) null else getString(R.string.system_only), onClick = {
                openSettings(Settings.ACTION_INTERNAL_STORAGE_SETTINGS)
            })
    }

    private fun runClean() {
        if (working) return
        working = true
        status = getString(R.string.clean_working, getString(R.string.sys_clean))
        render()
        binder.use { api ->
            kotlin.concurrent.thread(isDaemon = true) {
                val tasks = api?.cleanAllTask() == true
                val cleared = api?.clearAllAppCache() == true
                runOnUiThread {
                    if (isDestroyed || isFinishing) return@runOnUiThread
                    working = false
                    status = if (tasks && cleared) getString(R.string.clean_sent) else getString(R.string.m6_failed)
                    render()
                }
            }
        }
    }

    override fun onDestroy() {
        super.onDestroy()
        binder.close()
    }
}

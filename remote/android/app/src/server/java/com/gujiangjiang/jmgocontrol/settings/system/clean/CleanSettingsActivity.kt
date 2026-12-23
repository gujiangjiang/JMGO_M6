package com.gujiangjiang.jmgocontrol.settings.system.clean

import android.os.Bundle
import android.widget.Toast
import com.gujiangjiang.jmgocontrol.R
import com.gujiangjiang.jmgocontrol.core.BaseActivity
import com.gujiangjiang.jmgocontrol.databinding.ActivitySettingsSimpleBinding
import com.gujiangjiang.jmgocontrol.systemapi.SettingBinder
import com.gujiangjiang.jmgocontrol.ui.RowBuilder

/**
 * 一键清理（对应官方桌面「一键优化」）。
 * SettingApi：clearAllAppCache(33) / cleanAllTask(42) / queryToatalCache(34) /
 * countNeedClearAppBili(35)。
 */
class CleanSettingsActivity : BaseActivity() {

    private lateinit var b: ActivitySettingsSimpleBinding
    private val binder = SettingBinder(this)

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        b = ActivitySettingsSimpleBinding.inflate(layoutInflater)
        setContentView(b.root)
        b.title.text = getString(R.string.sys_clean)

        val rows = RowBuilder(this, b.container)
        rows.addRow(R.drawable.ic_clean, getString(R.string.clean_run), null, null, onClick = {
            runClean()
        })
        rows.addRow(R.drawable.ic_info_settings, getString(R.string.clean_mem), null, null, null, false)
        rows.addRow(R.drawable.ic_info_settings, getString(R.string.clean_cache), null, null, null, false)
        rows.addRow(R.drawable.ic_info_settings, getString(R.string.clean_pkg), null, null, null, false)
    }

    private fun runClean() {
        binder.use { api ->
            if (api == null) {
                runOnUiThread {
                    Toast.makeText(this, getString(R.string.clean_working, "—"), Toast.LENGTH_SHORT).show()
                }
                return@use
            }
            Thread {
                val cache = api.queryToatalCache() ?: ""
                val count = api.countNeedClearAppBili().toInt()
                runOnUiThread {
                    Toast.makeText(
                        this,
                        getString(R.string.clean_need, count) + " · " + cache,
                        Toast.LENGTH_SHORT
                    ).show()
                }
                api.cleanAllTask()
                api.clearAllAppCache()
                runOnUiThread { Toast.makeText(this, R.string.clean_done, Toast.LENGTH_LONG).show() }
            }.apply { isDaemon = true }.start()
        }
    }

    override fun onDestroy() {
        super.onDestroy()
        binder.close()
    }
}

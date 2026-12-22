package com.gujiangjiang.jmgocontrol

import android.content.ComponentName
import android.content.Intent
import android.os.Bundle
import android.widget.Toast
import androidx.appcompat.app.AlertDialog
import com.gujiangjiang.jmgocontrol.core.BaseActivity
import com.gujiangjiang.jmgocontrol.core.SettingApi
import com.gujiangjiang.jmgocontrol.databinding.ActivitySettingsSimpleBinding
import com.gujiangjiang.jmgocontrol.ui.RowBuilder

/**
 * 系统升级（对应官方桌面「版本升级 → 系统升级 / 还原出厂」）。
 * - 检查更新：SettingApi.hasUpdate()（事务码 7）
 * - 在线升级 / 本地升级：打开官方 com.jmgo.update.HolaUpdateActivity（含下载 ROM）
 * - 还原出厂：SettingApi.restoreFactory()（事务码 2）
 */
class UpdateSettingsActivity : BaseActivity() {

    private lateinit var b: ActivitySettingsSimpleBinding
    private var conn: android.content.ServiceConnection? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        b = ActivitySettingsSimpleBinding.inflate(layoutInflater)
        setContentView(b.root)
        b.title.text = getString(R.string.sys_update)

        val rows = RowBuilder(this, b.container)
        rows.addRow(R.drawable.ic_sync, getString(R.string.up_check), null, null, onClick = {
            checkUpdate()
        })
        rows.addRow(R.drawable.ic_info_settings, getString(R.string.up_current), null, null, null, false)
        rows.addRow(R.drawable.ic_sync, getString(R.string.up_open_official), getString(R.string.up_open_official_sub), null, onClick = {
            openOfficialUpdate()
        })
        rows.addRow(R.drawable.ic_power_settings, getString(R.string.up_restore), null, null, onClick = {
            confirmRestore()
        })
    }

    private fun withSetting(onReady: (SettingApi?) -> Unit) {
        conn = SettingApi.bind(this) { api -> onReady(api) }
    }

    private fun checkUpdate() {
        Toast.makeText(this, R.string.up_checking, Toast.LENGTH_SHORT).show()
        withSetting { api ->
            if (api == null) {
                runOnUiThread { Toast.makeText(this, R.string.up_check_fail, Toast.LENGTH_SHORT).show() }
                return@withSetting
            }
            Thread {
                val info = api.hasUpdate()
                runOnUiThread {
                    if (info.isNullOrBlank()) {
                        Toast.makeText(this, R.string.up_current, Toast.LENGTH_LONG).show()
                    } else {
                        Toast.makeText(this, getString(R.string.up_new, info), Toast.LENGTH_LONG).show()
                    }
                }
            }.apply { isDaemon = true }.start()
        }
    }

    private fun openOfficialUpdate() {
        try {
            startActivity(
                Intent().setComponent(
                    ComponentName("com.jmgo.update", "com.jmgo.update.HolaUpdateActivity")
                )
            )
        } catch (t: Throwable) {
            Toast.makeText(this, R.string.up_check_fail, Toast.LENGTH_SHORT).show()
        }
    }

    private fun confirmRestore() {
        AlertDialog.Builder(this)
            .setTitle(R.string.up_restore)
            .setMessage(R.string.up_restore_msg)
            .setPositiveButton(R.string.dialog_ok) { _, _ -> doRestore() }
            .setNegativeButton(R.string.dialog_cancel, null)
            .show()
    }

    private fun doRestore() {
        withSetting { api ->
            api?.restoreFactory()
        }
    }

    override fun onDestroy() {
        super.onDestroy()
        conn?.let { runCatching { unbindService(it) } }
    }
}

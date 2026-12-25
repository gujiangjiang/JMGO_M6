package com.gujiangjiang.jmgocontrol.settings.system.update

import android.content.ComponentName
import android.content.Intent
import android.os.Bundle
import android.provider.Settings
import com.gujiangjiang.jmgocontrol.settings.system.*
import android.widget.Toast
import com.google.android.material.dialog.MaterialAlertDialogBuilder
import com.gujiangjiang.jmgocontrol.R
import com.gujiangjiang.jmgocontrol.core.BaseActivity
import com.gujiangjiang.jmgocontrol.databinding.ActivitySettingsSimpleBinding
import com.gujiangjiang.jmgocontrol.systemapi.SettingBinder
import com.gujiangjiang.jmgocontrol.ui.RowBuilder

/**
 * 系统升级（对应官方桌面「版本升级 → 系统升级 / 还原出厂」）。
 * - 检查更新：SettingApi.hasUpdate()（事务码 7）
 * - 在线升级 / 本地升级：打开官方 com.jmgo.update.HolaUpdateActivity（含下载 ROM）
 * - 还原出厂：SettingApi.restoreFactory()（事务码 2）
 */
class UpdateSettingsActivity : BaseActivity() {

    private lateinit var b: ActivitySettingsSimpleBinding
    private val binder = SettingBinder(this)

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        b = ActivitySettingsSimpleBinding.inflate(layoutInflater)
        setContentView(b.root)
        b.title.text = getString(R.string.sys_update)

        val rows = RowBuilder(this, b.container)
        rows.addRow(R.drawable.ic_info_settings, getString(R.string.about_fw), android.os.Build.DISPLAY)
        if (!hasSettingService()) {
            rows.addRow(R.drawable.ic_settings, getString(R.string.platform_settings), getString(R.string.system_only), onClick = {
                openSettings("android.settings.SYSTEM_UPDATE_SETTINGS")
            })
            return
        }
        rows.addRow(R.drawable.ic_sync, getString(R.string.up_check), null, null, onClick = {
            checkUpdate()
        })
        rows.addRow(R.drawable.ic_sync, getString(R.string.up_open_official), getString(R.string.up_open_official_sub), null, onClick = {
            openOfficialUpdate()
        })
        rows.addRow(R.drawable.ic_power_settings, getString(R.string.up_restore), null, null, onClick = {
            confirmRestore()
        })
    }

    private fun checkUpdate() {
        Toast.makeText(this, R.string.up_checking, Toast.LENGTH_SHORT).show()
        binder.use { api ->
            if (api == null) {
                runOnUiThread { Toast.makeText(this, R.string.up_check_fail, Toast.LENGTH_SHORT).show() }
                return@use
            }
            Thread {
                val info = api.hasUpdate()
                runOnUiThread {
                    if (isDestroyed || isFinishing) return@runOnUiThread
                    if (info == null) {
                        Toast.makeText(this, R.string.up_check_fail, Toast.LENGTH_LONG).show()
                    } else if (info.isBlank()) {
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
        MaterialAlertDialogBuilder(this)
            .setTitle(R.string.up_restore)
            .setMessage(R.string.up_restore_msg)
            .setPositiveButton(R.string.dialog_ok) { _, _ -> doRestore() }
            .setNegativeButton(R.string.dialog_cancel, null)
            .show()
    }

    private fun doRestore() {
        binder.use { api -> if (api?.restoreFactory() != true) failed() }
    }

    override fun onDestroy() {
        super.onDestroy()
        binder.close()
    }
}

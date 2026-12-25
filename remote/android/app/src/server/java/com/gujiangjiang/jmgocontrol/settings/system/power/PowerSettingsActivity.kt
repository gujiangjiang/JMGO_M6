package com.gujiangjiang.jmgocontrol.settings.system.power

import android.os.Bundle
import android.provider.Settings
import com.gujiangjiang.jmgocontrol.settings.system.*
import android.widget.Toast
import com.gujiangjiang.jmgocontrol.R
import com.gujiangjiang.jmgocontrol.core.BaseActivity
import com.gujiangjiang.jmgocontrol.databinding.ActivitySettingsSimpleBinding
import com.gujiangjiang.jmgocontrol.holatek.HolatekApi
import com.gujiangjiang.jmgocontrol.holatek.HolatekCmd
import com.gujiangjiang.jmgocontrol.systemapi.SettingBinder
import com.gujiangjiang.jmgocontrol.ui.Dialogs
import com.gujiangjiang.jmgocontrol.ui.RowBuilder

/**
 * 电源管理（对应官方桌面「电源」）。
 * - 仅关闭光源：Holatek setDlpPowerState(false) → set(0,120,0)+set(0,121,0)
 * - 重启 / 关机：SettingApi.reStart()(20) / shutdonw()(12)
 */
class PowerSettingsActivity : BaseActivity() {

    private lateinit var b: ActivitySettingsSimpleBinding
    private var api: HolatekApi? = null
    private val binder = SettingBinder(this)

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        b = ActivitySettingsSimpleBinding.inflate(layoutInflater)
        setContentView(b.root)
        b.title.text = getString(R.string.sys_power)
        api = HolatekApi.create(this)

        val rows = RowBuilder(this, b.container)
        if (!hasSettingService()) {
            rows.addRow(R.drawable.ic_settings, getString(R.string.platform_settings), getString(R.string.system_only), onClick = {
                openSettings(Settings.ACTION_BATTERY_SAVER_SETTINGS)
            })
            return
        }
        if (api != null) rows.addRow(R.drawable.ic_power_settings, getString(R.string.pwr_off_light), null, null, onClick = {
            Dialogs.confirm(this, getString(R.string.pwr_off_light), R.string.pwr_off_light_msg) {
                if (api?.set(HolatekCmd.SVC_DLP, HolatekCmd.POWER_CTRL_DLP, 0) == null ||
                    api?.set(HolatekCmd.SVC_DLP, HolatekCmd.POWER_ON_DLP, 0) == null) failed()
            }
            Unit
        })
        rows.addRow(R.drawable.ic_sync, getString(R.string.pwr_restart), null, null, onClick = {
            Dialogs.confirm(this, getString(R.string.pwr_restart), R.string.pwr_restart_msg) {
                binder.use { api2 -> if (api2?.reStart() != true) failed() }
            }
            Unit
        })
        rows.addRow(R.drawable.ic_power, getString(R.string.pwr_shutdown), null, null, onClick = {
            Dialogs.confirm(this, getString(R.string.pwr_shutdown), R.string.pwr_shutdown_msg) {
                binder.use { api2 -> if (api2?.shutdonw() != true) failed() }
            }
            Unit
        })
    }

    override fun onDestroy() {
        super.onDestroy()
        binder.close()
    }
}

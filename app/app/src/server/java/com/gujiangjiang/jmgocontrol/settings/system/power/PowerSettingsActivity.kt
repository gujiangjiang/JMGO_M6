package com.gujiangjiang.jmgocontrol.settings.system.power

import android.os.Bundle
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
        rows.addRow(R.drawable.ic_power_settings, getString(R.string.pwr_off_light), null, null, onClick = {
            Dialogs.confirm(this, getString(R.string.pwr_off_light), R.string.pwr_off_light_msg) {
                api?.set(HolatekCmd.SVC_DLP, HolatekCmd.POWER_CTRL_DLP, 0)
                api?.set(HolatekCmd.SVC_DLP, HolatekCmd.POWER_ON_DLP, 0)
                Toast.makeText(this, R.string.action_done, Toast.LENGTH_SHORT).show()
            }
            Unit
        })
        rows.addRow(R.drawable.ic_sync, getString(R.string.pwr_restart), null, null, onClick = {
            Dialogs.confirm(this, getString(R.string.pwr_restart), R.string.pwr_restart_msg) {
                binder.use { api2 -> api2?.reStart() }
            }
            Unit
        })
        rows.addRow(R.drawable.ic_power, getString(R.string.pwr_shutdown), null, null, onClick = {
            Dialogs.confirm(this, getString(R.string.pwr_shutdown), R.string.pwr_shutdown_msg) {
                binder.use { api2 -> api2?.shutdonw() }
            }
            Unit
        })
    }

    override fun onDestroy() {
        super.onDestroy()
        binder.close()
    }
}

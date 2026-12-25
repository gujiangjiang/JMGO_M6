package com.gujiangjiang.jmgocontrol.settings.system.fan

import android.os.Bundle
import android.widget.Toast
import com.gujiangjiang.jmgocontrol.R
import com.gujiangjiang.jmgocontrol.core.BaseActivity
import com.gujiangjiang.jmgocontrol.databinding.ActivitySettingsSimpleBinding
import com.gujiangjiang.jmgocontrol.holatek.HolatekApi
import com.gujiangjiang.jmgocontrol.holatek.HolatekCmd
import com.gujiangjiang.jmgocontrol.ui.RowBuilder

/**
 * 风扇管理（对应官方桌面「风扇」：自动档 / 1 档 / 2 档 / 3 档）。
 * Holatek：get/set(0, 112) = DLP_CMD_FAN_SPEED。M6 为三档+自动（fengshan_three_and_auto）。
 */
class FanSettingsActivity : BaseActivity() {

    private lateinit var b: ActivitySettingsSimpleBinding
    private var api: HolatekApi? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        b = ActivitySettingsSimpleBinding.inflate(layoutInflater)
        setContentView(b.root)
        b.title.text = getString(R.string.sys_fan)
        api = HolatekApi.create(this)
    }

    override fun onResume() {
        super.onResume()
        render()
    }

    private fun render() {
        b.container.removeAllViews()
        val rows = RowBuilder(this, b.container)
        val current = api?.get(HolatekCmd.SVC_DLP, HolatekCmd.FAN_SPEED)

        if (current == null || current !in 0..3 || (HolatekApi.isM6 && !HolatekApi.supportsM6Modes)) {
            rows.addRow(R.drawable.ic_fan, getString(R.string.sys_fan), getString(R.string.m6_failed), current?.toString())
            return
        }
        rows.addRow(R.drawable.ic_info_settings, getString(R.string.manager_fan_note), null)
        val levels = listOf(
            0 to getString(R.string.fan_auto),
            1 to getString(R.string.fan_level, 1),
            2 to getString(R.string.fan_level, 2),
            3 to getString(R.string.fan_level, 3)
        )
        for ((v, label) in levels) {
            val value = if (current == v) getString(R.string.on) else null
            rows.addRow(R.drawable.ic_fan, label, null, value, onClick = {
                val ok = api?.set(HolatekCmd.SVC_DLP, HolatekCmd.FAN_SPEED, v) != null &&
                    api?.get(HolatekCmd.SVC_DLP, HolatekCmd.FAN_SPEED) == v
                Toast.makeText(this, if (ok) label else getString(R.string.m6_failed), Toast.LENGTH_SHORT).show()
                render()
                b.container.getChildAt(v + 1)?.requestFocus()
                Unit
            })
        }
    }
}

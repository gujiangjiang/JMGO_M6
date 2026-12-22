package com.gujiangjiang.jmgocontrol

import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.os.StatFs
import com.gujiangjiang.jmgocontrol.core.BaseActivity
import com.gujiangjiang.jmgocontrol.core.HolatekApi
import com.gujiangjiang.jmgocontrol.core.HolatekCmd
import com.gujiangjiang.jmgocontrol.databinding.ActivitySettingsSimpleBinding
import com.gujiangjiang.jmgocontrol.ui.RowBuilder

/**
 * 关于设备（对应官方桌面「关于本机 → 关于设备」）。
 * 型号 / SN / 版本 / 内存(可用/总) / 存储(可用/总) / DLP 版本 / MAC。
 * M6 的 MAC 在官方页面隐藏（setjson_noshowmac），此处仅在有值时显示。
 */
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
        rows.addRow(R.drawable.ic_info_settings, getString(R.string.about_fw), Build.VERSION.RELEASE, null, null, false)
        api?.getString(HolatekCmd.SVC_DLP, HolatekCmd.VERSION_DLP)?.takeIf { it.isNotBlank() }?.let {
            rows.addRow(R.drawable.ic_info_settings, getString(R.string.about_dlp), it, null, null, false)
        }
        api?.getString(HolatekCmd.SVC_DLP, HolatekCmd.VERSION_MCU)?.takeIf { it.isNotBlank() }?.let {
            rows.addRow(R.drawable.ic_info_settings, getString(R.string.about_mcu), it, null, null, false)
        }
        api?.getString(HolatekCmd.SVC_DLP, HolatekCmd.SN)?.takeIf { it.isNotBlank() }?.let {
            rows.addRow(R.drawable.ic_info_settings, getString(R.string.about_sn), it, null, null, false)
        }

        val memInfo = android.app.ActivityManager.MemoryInfo()
        (getSystemService(ACTIVITY_SERVICE) as android.app.ActivityManager).getMemoryInfo(memInfo)
        rows.addRow(
            R.drawable.ic_info_settings, getString(R.string.about_ram),
            fmt(memInfo.availMem) + " / " + fmt(memInfo.totalMem),
            null, null, false
        )

        val stat = StatFs(Environment.getDataDirectory().absolutePath)
        val total = stat.blockCountLong * stat.blockSizeLong
        val avail = stat.availableBlocksLong * stat.blockSizeLong
        rows.addRow(
            R.drawable.ic_info_settings, getString(R.string.about_storage),
            fmt(avail) + " / " + fmt(total),
            null, null, false
        )

        rows.addRow(
            R.drawable.ic_info_settings, getString(R.string.about_mac),
            android.provider.Settings.Secure.getString(contentResolver, "bluetooth_address") ?: "—",
            null, null, false
        )
    }

    private fun fmt(bytes: Long): String {
        val gb = 1024L * 1024 * 1024
        if (bytes >= gb) return String.format("%.1f GB", bytes / gb.toDouble())
        val mb = 1024L * 1024
        if (bytes >= mb) return String.format("%.0f MB", bytes / mb.toDouble())
        return String.format("%.0f KB", bytes / 1024.0)
    }
}

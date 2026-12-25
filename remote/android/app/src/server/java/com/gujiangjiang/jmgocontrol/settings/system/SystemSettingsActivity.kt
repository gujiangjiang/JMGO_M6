package com.gujiangjiang.jmgocontrol.settings.system

import android.content.Intent
import android.content.ComponentName
import android.provider.Settings
import com.gujiangjiang.jmgocontrol.settings.LocalSettingsActivity
import com.google.android.material.dialog.MaterialAlertDialogBuilder
import com.gujiangjiang.jmgocontrol.holatek.HolatekApi
import com.gujiangjiang.jmgocontrol.settings.section
import android.os.Bundle
import com.gujiangjiang.jmgocontrol.R
import com.gujiangjiang.jmgocontrol.core.BaseActivity
import com.gujiangjiang.jmgocontrol.databinding.ActivityLocalSettingsBinding
import com.gujiangjiang.jmgocontrol.settings.system.bluetooth.BluetoothSettingsActivity
import com.gujiangjiang.jmgocontrol.settings.system.clean.CleanSettingsActivity
import com.gujiangjiang.jmgocontrol.settings.system.device.AboutDeviceActivity
import com.gujiangjiang.jmgocontrol.settings.system.fan.FanSettingsActivity
import com.gujiangjiang.jmgocontrol.settings.system.language.LanguageSettingsActivity
import com.gujiangjiang.jmgocontrol.settings.system.power.PowerSettingsActivity
import com.gujiangjiang.jmgocontrol.settings.system.update.UpdateSettingsActivity
import com.gujiangjiang.jmgocontrol.settings.system.wifi.WifiSettingsActivity
import com.gujiangjiang.jmgocontrol.ui.RowBuilder

/**
 * 「系统设置」总入口（对应官方桌面「设置」页的系统设置/通用设置分组）。
 * 每个条目对应一个独立子页：
 * 无线网络 / 蓝牙 / 系统升级 / 一键清理 / 风扇管理 / 语言和输入法 / 电源管理 / 设备详情
 */
class SystemSettingsActivity : BaseActivity() {

    private lateinit var b: ActivityLocalSettingsBinding
    private lateinit var rows: RowBuilder

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        b = ActivityLocalSettingsBinding.inflate(layoutInflater)
        setContentView(b.root)
        b.title.text = getString(R.string.entry_system)
        b.banner.visibility = android.view.View.GONE

        rows = RowBuilder(this, b.container)

        val vendor = hasSettingService()
        b.container.section(R.string.manager_connect)
        addEntry("wifi", R.drawable.ic_wifi_settings, R.string.sys_wifi, R.string.sys_wifi_sub)
        addEntry("bluetooth", R.drawable.ic_bluetooth, R.string.sys_bluetooth, R.string.sys_bluetooth_sub)
        b.container.section(R.string.manager_device)
        val projector = HolatekApi.create(this) != null
        if (projector) {
            rows.addRow(R.drawable.ic_projector, getString(R.string.tb_brightness), getString(R.string.panel_image), onClick = {
                startActivity(Intent(this, LocalSettingsActivity::class.java)
                    .putExtra(LocalSettingsActivity.EXTRA_PAGE, "image").putExtra(LocalSettingsActivity.EXTRA_FOCUS, "luminance"))
            })
            addEntry("fan", R.drawable.ic_fan, R.string.sys_fan, R.string.sys_fan_sub)
        }
        rows.addRow(R.drawable.ic_appearance, getString(R.string.m6_dream), getString(R.string.m6_theme_note), onClick = {
            if (projector && checkSelfPermission("android.permission.WRITE_SECURE_SETTINGS") == android.content.pm.PackageManager.PERMISSION_GRANTED) {
                screenSaver()
            } else runCatching { startActivity(Intent("android.settings.DREAM_SETTINGS")) }
                .onFailure { if (projector) openThemes(true) else openSettings(Settings.ACTION_DISPLAY_SETTINGS) }
        })
        rows.addRow(R.drawable.ic_general, getString(R.string.manage_theme), getString(if (projector) R.string.manage_launcher else R.string.platform_settings), onClick = { openThemes(projector) })
        rows.addRow(R.drawable.ic_sync, getString(R.string.m6_boot), getString(R.string.m6_boot_note), onClick = {
            startActivity(Intent(this, AppsActivity::class.java).putExtra("boot", true))
        })
        addEntry("lang", R.drawable.ic_keyboard, R.string.sys_lang, R.string.sys_lang_sub)
        addEntry("power", R.drawable.ic_power_settings, R.string.sys_power, if (vendor) R.string.sys_power_sub else R.string.manager_power)
        b.container.section(R.string.manager_care)
        addEntry("clean", R.drawable.ic_clean, R.string.sys_clean, R.string.sys_clean_sub)
        addEntry("update", R.drawable.ic_sync, R.string.sys_update, if (vendor) R.string.sys_update_sub else R.string.manager_upgrade)
        addEntry("about", R.drawable.ic_info_settings, R.string.sys_about, R.string.sys_about_sub)
    }

    private fun screenSaver() {
        val fields = listOf("screensaver_enabled", "screensaver_activate_on_sleep", "screensaver_activate_on_dock")
        val labels = listOf(R.string.m6_dream, R.string.m6_sleep, R.string.m6_dock)
        val enabled = BooleanArray(fields.size) { Settings.Secure.getInt(contentResolver, fields[it], 0) == 1 }
        MaterialAlertDialogBuilder(this).setTitle(R.string.m6_dream)
            .setMultiChoiceItems(labels.map { getString(it) }.toTypedArray(), enabled) { dialog, index, value ->
                val ok = runCatching {
                    val setting = if (value) 1 else 0
                    Settings.Secure.putInt(contentResolver, fields[index], setting) &&
                        Settings.Secure.getInt(contentResolver, fields[index], -1) == setting
                }.getOrDefault(false)
                if (!ok) { failed(); dialog.dismiss() }
            }
            .setNeutralButton(R.string.manage_theme) { _, _ -> chooseDream() }
            .setPositiveButton(R.string.dialog_ok, null).show()
    }

    private fun chooseDream() {
        val services = packageManager.queryIntentServices(Intent("android.service.dreams.DreamService"), 0)
            .map { it.serviceInfo }.filter { it.exported && it.permission == "android.permission.BIND_DREAM_SERVICE" }
        val names = services.map { ComponentName(it.packageName, it.name) }
        val key = "screensaver_components"
        val active = Settings.Secure.getString(contentResolver, key)?.substringBefore(',')?.let { ComponentName.unflattenFromString(it) }
        MaterialAlertDialogBuilder(this).setTitle(R.string.m6_dream)
            .setSingleChoiceItems(services.map { it.loadLabel(packageManager).toString() }.toTypedArray(), names.indexOf(active)) { d, i ->
                val value = names[i].flattenToString()
                if (!runCatching { Settings.Secure.putString(contentResolver, key, value) && Settings.Secure.getString(contentResolver, key) == value }.getOrDefault(false)) failed()
                d.dismiss()
            }
            .setNeutralButton(R.string.manage_launcher) { _, _ -> openThemes(true) }
            .setNegativeButton(R.string.dialog_cancel, null).show()
    }

    private fun openThemes(projector: Boolean) {
        if (projector && runCatching {
            startActivity(Intent(android.provider.Settings.ACTION_SETTINGS).setPackage("com.jmgo.launcher"))
        }.isSuccess) return
        openSettings(if (projector) android.provider.Settings.ACTION_SETTINGS else Intent.ACTION_SET_WALLPAPER)
    }

    private fun addEntry(id: String, icon: Int, title: Int, sub: Int) {
        rows.addRow(icon, getString(title), getString(sub), onClick = {
            open(id)
        })
    }

    private fun open(id: String) {
        val cls = when (id) {
            "wifi" -> WifiSettingsActivity::class.java
            "bluetooth" -> BluetoothSettingsActivity::class.java
            "update" -> UpdateSettingsActivity::class.java
            "clean" -> CleanSettingsActivity::class.java
            "fan" -> FanSettingsActivity::class.java
            "lang" -> LanguageSettingsActivity::class.java
            "power" -> PowerSettingsActivity::class.java
            "about" -> AboutDeviceActivity::class.java
            else -> return
        }
        startActivity(Intent(this, cls))
    }
}

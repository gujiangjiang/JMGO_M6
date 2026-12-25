package com.gujiangjiang.jmgocontrol.home

import android.content.Intent
import android.graphics.Color
import android.os.Build
import com.gujiangjiang.jmgocontrol.holatek.HolatekApi
import com.gujiangjiang.jmgocontrol.settings.system.bluetooth.BluetoothSettingsActivity
import android.os.Bundle
import android.os.Environment
import android.view.KeyEvent
import android.widget.LinearLayout
import android.widget.ImageView
import android.widget.ProgressBar
import android.widget.TextView
import androidx.core.splashscreen.SplashScreen.Companion.installSplashScreen
import androidx.recyclerview.widget.GridLayoutManager
import androidx.recyclerview.widget.RecyclerView
import com.gujiangjiang.jmgocontrol.R
import com.gujiangjiang.jmgocontrol.agent.AgentService
import com.gujiangjiang.jmgocontrol.core.AppPrefs
import com.gujiangjiang.jmgocontrol.core.BaseActivity
import com.gujiangjiang.jmgocontrol.core.LabUnlockTracker
import com.gujiangjiang.jmgocontrol.settings.LocalSettingsActivity
import com.gujiangjiang.jmgocontrol.settings.appsettings.AppSettingsActivity
import com.gujiangjiang.jmgocontrol.settings.system.SystemSettingsActivity
import com.gujiangjiang.jmgocontrol.settings.system.clean.CleanSettingsActivity
import com.gujiangjiang.jmgocontrol.settings.system.device.AboutDeviceActivity
import com.gujiangjiang.jmgocontrol.settings.system.fan.FanSettingsActivity
import com.gujiangjiang.jmgocontrol.settings.system.wifi.WifiSettingsActivity
import com.gujiangjiang.jmgocontrol.ui.Formatters

class MainActivity : BaseActivity() {
    private val prefs by lazy { AppPrefs(this) }
    private val tracker = LabUnlockTracker()
    private val grid by lazy { RecyclerView(this) }
    private val projector by lazy { HolatekApi.create(this) != null }
    private val agent by lazy { TextView(this) }
    private val summary by lazy { TextView(this) }
    private val meter by lazy { ProgressBar(this, null, android.R.attr.progressBarStyleHorizontal) }
    private var labVisible: Boolean? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        installSplashScreen()
        super.onCreate(savedInstanceState)
        val gap = (resources.displayMetrics.density * 8).toInt()
        val dashboard = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(getColor(R.color.bg))
            setPadding(2 * gap, gap, 2 * gap, 0)
        }
        val header = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundResource(R.drawable.bg_manager_header)
            setPadding(2 * gap, gap, 2 * gap, gap)
        }
        val top = LinearLayout(this).apply { gravity = android.view.Gravity.CENTER_VERTICAL }
        val wide = resources.configuration.screenWidthDp >= 600
        if (wide) top.addView(ImageView(this).apply {
            setImageResource(R.drawable.ic_projector_mark)
            setColorFilter(Color.WHITE)
            importantForAccessibility = android.view.View.IMPORTANT_FOR_ACCESSIBILITY_NO
        }, LinearLayout.LayoutParams(5 * gap, 5 * gap).apply { marginEnd = gap })
        top.addView(TextView(this).apply {
            text = getString(R.string.app_name)
            textSize = if (wide) 24f else 20f
            typeface = android.graphics.Typeface.DEFAULT_BOLD
            setTextColor(Color.WHITE)
        }, LinearLayout.LayoutParams(0, -2, 1f))
        agent.textSize = if (wide) 15f else 13f
        agent.gravity = android.view.Gravity.CENTER
        agent.background = android.graphics.drawable.GradientDrawable().apply {
            cornerRadius = 2f * gap
            setColor(0x22ffffff)
        }
        agent.setPadding(gap, gap / 2, gap, gap / 2)
        agent.maxWidth = resources.displayMetrics.widthPixels / 3
        top.addView(agent)
        header.addView(top)
        summary.textSize = if (wide) 16f else 14f
        summary.setTextColor(Color.WHITE)
        summary.setPadding(0, gap / 2, 0, gap / 2)
        header.addView(summary)
        meter.progressTintList = android.content.res.ColorStateList.valueOf(0xff70ecdc.toInt())
        meter.progressBackgroundTintList = android.content.res.ColorStateList.valueOf(0x40ffffff)
        header.addView(meter, -1, gap)
        dashboard.addView(header, LinearLayout.LayoutParams(-1, -2).apply { setMargins(gap / 2, gap, gap / 2, 0) })
        grid.setPadding(0, gap, 0, 2 * gap)
        grid.clipToPadding = false
        dashboard.addView(grid, LinearLayout.LayoutParams(-1, 0, 1f))
        setContentView(dashboard)
        if (prefs.agentEnabled) AgentService.start(this)
        if (Build.VERSION.SDK_INT < 30 && checkSelfPermission(android.Manifest.permission.WRITE_EXTERNAL_STORAGE) != android.content.pm.PackageManager.PERMISSION_GRANTED) {
            requestPermissions(arrayOf(android.Manifest.permission.READ_EXTERNAL_STORAGE,
                android.Manifest.permission.WRITE_EXTERNAL_STORAGE), 1001)
        }
    }

    override fun onResume() {
        super.onResume()
        val disk = Environment.getDataDirectory()
        val total = disk.totalSpace
        val free = disk.usableSpace
        meter.visibility = if (total > 0) android.view.View.VISIBLE else android.view.View.GONE
        if (total > 0) meter.progress = (free * 100 / total).toInt()
        summary.text = if (total > 0) Build.MODEL + "   ·   " +
            getString(R.string.manager_avail, Formatters.size(free), Formatters.size(total))
        else Build.MODEL + "   ·   Android " + Build.VERSION.RELEASE
        agent.text = getString(R.string.manager_service) + "  " + getString(if (prefs.agentEnabled) R.string.on else R.string.off)
        agent.setTextColor(if (prefs.agentEnabled) 0xff83fbe0.toInt() else Color.WHITE)
        render()
    }

    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        if (projector && !prefs.labUnlocked && event.action == KeyEvent.ACTION_DOWN && event.repeatCount == 0 && tracker.onKey(event.keyCode)) {
            prefs.labUnlocked = true
            render()
            grid.scrollToPosition((grid.adapter?.itemCount ?: 1) - 1)
            return true
        }
        return super.dispatchKeyEvent(event)
    }

    private fun render() {
        val config = resources.configuration
        val tileWidth = (164 * config.fontScale.coerceAtLeast(1f)).toInt()
        val columns = ((config.screenWidthDp - 32) / tileWidth).coerceIn(1, 5)
        if (labVisible == prefs.labUnlocked && (grid.layoutManager as? GridLayoutManager)?.spanCount == columns) return
        labVisible = prefs.labUnlocked
        grid.layoutManager = GridLayoutManager(this, columns)
        val items = mutableListOf<Entry>()
        val targets = mutableMapOf<String, Intent>()
        fun tile(title: Int, sub: Int, icon: Int, target: Class<*>, page: String? = null) {
            val id = title.toString()
            items += Entry(id, icon, getString(title), getString(sub))
            targets[id] = Intent(this, target).apply {
                if (page != null) putExtra(LocalSettingsActivity.EXTRA_PAGE, page)
            }
        }
        if (projector) {
            tile(R.string.entry_general, R.string.entry_general_sub, R.drawable.ic_general, LocalSettingsActivity::class.java, LocalSettingsActivity.PAGE_GENERAL)
            tile(R.string.entry_advanced, R.string.entry_advanced_sub, R.drawable.ic_wrench, LocalSettingsActivity::class.java, LocalSettingsActivity.PAGE_ADVANCED)
        } else {
            tile(R.string.manager_audio, R.string.manager_audio_sub, R.drawable.ic_speaker, LocalSettingsActivity::class.java)
            tile(R.string.sys_bluetooth, R.string.sys_bluetooth_sub, R.drawable.ic_bluetooth, BluetoothSettingsActivity::class.java)
        }
        tile(R.string.sys_wifi, R.string.sys_wifi_sub, R.drawable.ic_wifi, WifiSettingsActivity::class.java)
        tile(R.string.push_title, R.string.push_sub, R.drawable.ic_push, com.gujiangjiang.jmgocontrol.push.PushActivity::class.java)
        tile(R.string.sys_clean, R.string.sys_clean_sub, R.drawable.ic_clean, CleanSettingsActivity::class.java)
        if (projector) tile(R.string.sys_fan, R.string.sys_fan_sub, R.drawable.ic_fan, FanSettingsActivity::class.java)
        else tile(R.string.sys_lang, R.string.sys_lang_sub, R.drawable.ic_keyboard,
            com.gujiangjiang.jmgocontrol.settings.system.language.LanguageSettingsActivity::class.java)
        tile(R.string.entry_system, R.string.manager_system_sub, R.drawable.ic_settings, SystemSettingsActivity::class.java)
        tile(R.string.sys_about, R.string.sys_about_sub, R.drawable.ic_info, AboutDeviceActivity::class.java)
        tile(R.string.entry_app_settings, R.string.manager_settings_sub, R.drawable.ic_agent, AppSettingsActivity::class.java)
        tile(R.string.manager_about, R.string.manager_about_sub, R.drawable.ic_projector_mark, AboutManagerActivity::class.java)
        if (projector && prefs.labUnlocked) tile(R.string.entry_lab, R.string.entry_lab_sub_unlocked, R.drawable.ic_lab, LocalSettingsActivity::class.java, LocalSettingsActivity.PAGE_LAB)
        grid.adapter = EntryAdapter(items) { startActivity(targets.getValue(it.id)) }
        grid.post { grid.getChildAt(0)?.requestFocus() }
    }
}

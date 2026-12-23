package com.gujiangjiang.jmgocontrol.home

import android.content.Intent
import android.os.Bundle
import android.os.Environment
import android.view.KeyEvent
import android.widget.LinearLayout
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
    private val summary by lazy { TextView(this) }
    private val meter by lazy { ProgressBar(this, null, android.R.attr.progressBarStyleHorizontal) }
    private var labVisible: Boolean? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        installSplashScreen()
        super.onCreate(savedInstanceState)
        val gap = (resources.displayMetrics.density * 10).toInt()
        val dashboard = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(getColor(R.color.bg))
            setPadding(3 * gap, 2 * gap, 3 * gap, gap)
        }
        dashboard.addView(TextView(this).apply {
            text = getString(R.string.app_name) + "   /   " + android.os.Build.MODEL
            textSize = 24f
            setTextColor(getColor(R.color.text_primary))
        })
        summary.textSize = 16f
        summary.setTextColor(getColor(R.color.teal))
        summary.setPadding(0, gap, 0, gap)
        dashboard.addView(summary)
        dashboard.addView(meter, -1, gap)
        grid.setPadding(0, gap * 2, 0, gap)
        grid.clipToPadding = false
        dashboard.addView(grid, LinearLayout.LayoutParams(-1, 0, 1f))
        setContentView(dashboard)
        if (prefs.agentEnabled) AgentService.start(this)
        if (checkSelfPermission(android.Manifest.permission.WRITE_EXTERNAL_STORAGE) != android.content.pm.PackageManager.PERMISSION_GRANTED) {
            requestPermissions(arrayOf(android.Manifest.permission.READ_EXTERNAL_STORAGE,
                android.Manifest.permission.WRITE_EXTERNAL_STORAGE), 1001)
        }
    }

    override fun onResume() {
        super.onResume()
        val disk = Environment.getDataDirectory()
        val total = disk.totalSpace.coerceAtLeast(1L)
        val free = disk.usableSpace
        meter.progress = ((total - free) * 100 / total).toInt()
        summary.text = getString(R.string.about_storage) + "  ${Formatters.size(free)} / ${Formatters.size(total)}     ·     " +
            getString(R.string.as_agent) + "  " + getString(if (prefs.agentEnabled) R.string.on else R.string.off)
        render()
    }

    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        if (!prefs.labUnlocked && event.action == KeyEvent.ACTION_DOWN && event.repeatCount == 0 && tracker.onKey(event.keyCode)) {
            prefs.labUnlocked = true
            render()
            grid.scrollToPosition(8)
            return true
        }
        return super.dispatchKeyEvent(event)
    }

    private fun render() {
        val columns = (resources.configuration.screenWidthDp / 290).coerceIn(1, 4)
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
        tile(R.string.entry_general, R.string.entry_general_sub, R.drawable.ic_general, LocalSettingsActivity::class.java, LocalSettingsActivity.PAGE_GENERAL)
        tile(R.string.entry_advanced, R.string.entry_advanced_sub, R.drawable.ic_wrench, LocalSettingsActivity::class.java, LocalSettingsActivity.PAGE_ADVANCED)
        tile(R.string.sys_clean, R.string.sys_clean_sub, R.drawable.ic_clean, CleanSettingsActivity::class.java)
        tile(R.string.sys_wifi, R.string.sys_wifi_sub, R.drawable.ic_wifi, WifiSettingsActivity::class.java)
        tile(R.string.sys_fan, R.string.sys_fan_sub, R.drawable.ic_fan, FanSettingsActivity::class.java)
        tile(R.string.entry_system, R.string.entry_system_sub, R.drawable.ic_settings, SystemSettingsActivity::class.java)
        tile(R.string.sys_about, R.string.sys_about_sub, R.drawable.ic_info, AboutDeviceActivity::class.java)
        tile(R.string.entry_app_settings, R.string.as_agent, R.drawable.ic_agent, AppSettingsActivity::class.java)
        if (prefs.labUnlocked) tile(R.string.entry_lab, R.string.entry_lab_sub_unlocked, R.drawable.ic_lab, LocalSettingsActivity::class.java, LocalSettingsActivity.PAGE_LAB)
        grid.adapter = EntryAdapter(items) { startActivity(targets.getValue(it.id)) }
        grid.post { grid.getChildAt(0)?.requestFocus() }
    }
}

package com.gujiangjiang.jmgocontrol.home

import android.content.Intent
import com.gujiangjiang.jmgocontrol.remote.connect.RemoteDiscovery
import android.content.res.Configuration
import android.os.Build
import android.os.Bundle
import android.view.KeyEvent
import android.view.View
import android.widget.TextView
import android.widget.Toast
import androidx.appcompat.app.ActionBarDrawerToggle
import androidx.activity.result.contract.ActivityResultContracts
import androidx.core.splashscreen.SplashScreen.Companion.installSplashScreen
import androidx.recyclerview.widget.GridLayoutManager
import com.gujiangjiang.jmgocontrol.agent.AgentService
import com.gujiangjiang.jmgocontrol.R
import com.gujiangjiang.jmgocontrol.core.AppPrefs
import com.gujiangjiang.jmgocontrol.core.BaseActivity
import com.gujiangjiang.jmgocontrol.core.LabUnlockTracker
import com.gujiangjiang.jmgocontrol.databinding.ActivityMainBinding
import com.gujiangjiang.jmgocontrol.remote.connect.RemoteConnectActivity
import com.gujiangjiang.jmgocontrol.remote.pad.RemotePadActivity
import com.gujiangjiang.jmgocontrol.remote.status.StatusActivity
import com.gujiangjiang.jmgocontrol.remote.protocol.AnymoteClient
import com.gujiangjiang.jmgocontrol.remote.toolbox.RemoteToolboxActivity
import com.gujiangjiang.jmgocontrol.settings.LocalSettingsActivity
import com.gujiangjiang.jmgocontrol.settings.appsettings.AppSettingsActivity
import com.gujiangjiang.jmgocontrol.settings.system.SystemSettingsActivity
import com.gujiangjiang.jmgocontrol.ui.About
import com.gujiangjiang.jmgocontrol.ui.Ui

class MainActivity : BaseActivity() {

    private lateinit var b: ActivityMainBinding
    private lateinit var prefs: AppPrefs
    private val labTracker = LabUnlockTracker()
    private var deviceReachable: Boolean? = null
    private var checkId = 0
    private var justConnected = false
    private val picker = registerForActivityResult(ActivityResultContracts.StartActivityForResult()) {
        if (it.resultCode == RESULT_OK) {
            checkId++
            prefs.mode = AppPrefs.MODE_REMOTE
            deviceReachable = true
            justConnected = true
            render()
        }
    }
    private var seenLang = ""
    private var suppressBottomNav = false

    override fun onCreate(savedInstanceState: Bundle?) {
        installSplashScreen()
        super.onCreate(savedInstanceState)
        prefs = AppPrefs(this)
        val config = resources.configuration
        val tv = (config.uiMode and Configuration.UI_MODE_TYPE_MASK) == Configuration.UI_MODE_TYPE_TELEVISION
        if (prefs.mode == AppPrefs.MODE_UNSET && !tv && config.touchscreen == Configuration.TOUCHSCREEN_FINGER &&
            !Build.DEVICE.contains("mt5863", ignoreCase = true) && !Build.MODEL.startsWith("JmGO_M6", ignoreCase = true)) {
            prefs.mode = AppPrefs.MODE_REMOTE
        }
        if (prefs.mode == AppPrefs.MODE_UNSET) {
            startActivity(Intent(this, ModeSelectActivity::class.java))
            finish()
            return
        }
        b = ActivityMainBinding.inflate(layoutInflater)
        setContentView(b.root)

        setSupportActionBar(b.toolbar)
        val toggle = ActionBarDrawerToggle(
            this, b.drawer, b.toolbar,
            R.string.app_name, R.string.app_name
        )
        b.drawer.addDrawerListener(toggle)
        toggle.syncState()

        b.list.layoutManager = GridLayoutManager(this, Ui.span(this))
        b.deviceButton.setOnClickListener { showPicker() }
        b.connectButton.setOnClickListener { showPicker() }

        b.navView.setNavigationItemSelectedListener { item ->
            b.drawer.closeDrawers()
            onNavItem(item.itemId)
            true
        }

        b.bottomNav.setOnItemSelectedListener { item ->
            if (suppressBottomNav) return@setOnItemSelectedListener true
            onBottomItem(item.itemId)
            true
        }

        maybeStartAgent()
    }

    override fun onCreateOptionsMenu(menu: android.view.Menu): Boolean {
        menuInflater.inflate(R.menu.menu_main, menu)
        return true
    }

    override fun onOptionsItemSelected(item: android.view.MenuItem): Boolean {
        when (item.itemId) {
            R.id.action_app_settings ->
                startActivity(Intent(this, AppSettingsActivity::class.java))
            R.id.action_about -> About.show(this)
            else -> return super.onOptionsItemSelected(item)
        }
        return true
    }

    private fun maybeStartAgent() {
        if (prefs.mode == AppPrefs.MODE_LOCAL && prefs.agentEnabled) {
            try {
                AgentService.start(this)
            } catch (t: Throwable) {
            }
        }
    }

    override fun onResume() {
        super.onResume()
        if (!::b.isInitialized) return
        if (seenLang.isEmpty()) {
            seenLang = prefs.lang
        } else if (seenLang != prefs.lang) {
            seenLang = prefs.lang
            recreate()
            return
        }
        render()
        requestStorageIfNeeded()
        if (!justConnected) refreshDeviceStatus()
        justConnected = false
    }

    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        if (event.action == KeyEvent.ACTION_DOWN && event.repeatCount == 0 && !prefs.labUnlocked) {
            if (labTracker.onKey(event.keyCode)) {
                prefs.labUnlocked = true
                render()
                Toast.makeText(this, R.string.lab_unlocked_toast, Toast.LENGTH_SHORT).show()
                return true
            }
        }
        return super.dispatchKeyEvent(event)
    }

    private fun requestStorageIfNeeded() {
        if (prefs.mode != AppPrefs.MODE_LOCAL) return
        val granted = checkSelfPermission(android.Manifest.permission.WRITE_EXTERNAL_STORAGE) ==
            android.content.pm.PackageManager.PERMISSION_GRANTED
        if (!granted) {
            requestPermissions(
                arrayOf(
                    android.Manifest.permission.READ_EXTERNAL_STORAGE,
                    android.Manifest.permission.WRITE_EXTERNAL_STORAGE
                ),
                REQ_STORAGE
            )
        }
    }

    private fun refreshDeviceStatus() {
        val current = ++checkId
        if (prefs.mode != AppPrefs.MODE_REMOTE) return
        val ip = prefs.lastRemoteIp
        if (ip.isEmpty()) {
            deviceReachable = null
            render()
            return
        }
        if (deviceReachable != true) {
            deviceReachable = null
            render()
        }
        Thread {
            val model = AnymoteClient.probe(ip)
            val identity = if (model != null) RemoteDiscovery.identify(ip) else null
            runOnUiThread {
                if (!isFinishing && !isDestroyed && current == checkId && ip == prefs.lastRemoteIp) {
                    deviceReachable = model != null
                    if (model != null) {
                        val name = model.ifBlank { identity?.model ?: prefs.lastRemoteName }
                        prefs.remember(RemoteDiscovery.RemoteDevice(ip, name, "", identity?.sn.orEmpty()))
                    }
                    render()
                }
            }
        }.apply { isDaemon = true }.start()
    }

    private fun render() {
        val local = prefs.mode == AppPrefs.MODE_LOCAL
        val span = Ui.span(this)
        val lm = b.list.layoutManager
        if (lm !is GridLayoutManager || lm.spanCount != span) {
            b.list.layoutManager = GridLayoutManager(this, span)
        }

        val header = b.navView.getHeaderView(0)
        header.findViewById<TextView>(R.id.navHeaderDevice)?.text =
            getString(R.string.device_line, Build.MODEL, Build.VERSION.RELEASE)
        header.findViewById<TextView>(R.id.navHeaderMode)?.text =
            getString(if (local) R.string.mode_local else R.string.mode_remote)

        b.navView.menu.findItem(R.id.drawer_mode_local)?.isChecked = local
        b.navView.menu.findItem(R.id.drawer_mode_remote)?.isChecked = !local
        b.navView.menu.findItem(R.id.drawer_lab)?.isVisible = prefs.labUnlocked

        suppressBottomNav = true
        b.bottomNav.selectedItemId = R.id.bottom_home
        suppressBottomNav = false

        val online = !local && deviceReachable == true
        b.bottomNav.visibility = if (local) View.VISIBLE else View.GONE
        b.deviceButton.visibility = if (online) View.VISIBLE else View.GONE
        b.list.visibility = if (local || online) View.VISIBLE else View.GONE
        b.welcome.visibility = if (local || online) View.GONE else View.VISIBLE
        val name = prefs.lastRemoteName.ifBlank { prefs.lastRemoteIp }
        if (online) {
            b.deviceButton.text = name
            b.deviceButton.contentDescription = getString(R.string.connect_ok, name, prefs.lastRemoteIp)
        } else if (!local) {
            val checking = deviceReachable == null && prefs.lastRemoteIp.isNotEmpty()
            b.connectButton.isEnabled = !checking
            b.connectButton.setText(if (checking) R.string.status_checking else R.string.entry_connect)
            b.connectHint.text = when {
                checking -> getString(R.string.connect_testing, name)
                deviceReachable == false -> name + " · " + getString(R.string.status_offline) + "\n" + getString(R.string.entry_connect_sub)
                else -> getString(R.string.entry_connect_sub)
            }
            return
        }

        val entries = mutableListOf<Entry>()
        if (local) {
            entries += Entry(
                "general",
                R.drawable.ic_general,
                getString(R.string.entry_general),
                getString(R.string.entry_general_sub)
            )
            entries += Entry(
                "advanced",
                R.drawable.ic_wrench,
                getString(R.string.entry_advanced),
                getString(R.string.entry_advanced_sub)
            )
            entries += Entry(
                "system",
                R.drawable.ic_settings,
                getString(R.string.entry_system),
                getString(R.string.entry_system_sub)
            )
            if (prefs.labUnlocked) {
                entries += Entry(
                    "lab",
                    R.drawable.ic_lab,
                    getString(R.string.entry_lab),
                    getString(R.string.entry_lab_sub_unlocked)
                )
            }
        } else {
            val reachable = deviceReachable == true
            if (reachable) {
                entries += Entry(
                    "remote",
                    R.drawable.ic_remote,
                    getString(R.string.entry_remote_pad),
                    getString(R.string.entry_remote_pad_sub)
                )
                entries += Entry(
                    "toolbox",
                    R.drawable.ic_toolbox,
                    getString(R.string.entry_toolbox),
                    getString(R.string.entry_toolbox_sub)
                )
                entries += Entry("preview", R.drawable.ic_cast, getString(R.string.live_title), getString(R.string.live_sub))
                entries += Entry("status", R.drawable.ic_info, getString(R.string.remote_status), getString(R.string.remote_usage))
                if (prefs.labUnlocked) {
                    entries += Entry(
                        "lab",
                        R.drawable.ic_lab,
                        getString(R.string.entry_lab),
                        getString(R.string.entry_lab_sub_remote)
                    )
                }
            }
        }
        entries += Entry(
            "appsettings",
            R.drawable.ic_settings,
            getString(R.string.entry_app_settings),
            null
        )
        b.list.adapter = EntryAdapter(entries) { onEntry(it) }
    }

    private fun onNavItem(id: Int) {
        when (id) {
            R.id.drawer_mode_local -> switchMode(AppPrefs.MODE_LOCAL)
            R.id.drawer_mode_remote -> switchMode(AppPrefs.MODE_REMOTE)
            R.id.drawer_home -> {
            }
            R.id.drawer_connect -> showPicker()
            R.id.drawer_general -> openLocalPage(LocalSettingsActivity.PAGE_GENERAL)
            R.id.drawer_advanced -> openLocalPage(LocalSettingsActivity.PAGE_ADVANCED)
            R.id.drawer_system -> startActivity(Intent(this, SystemSettingsActivity::class.java))
            R.id.drawer_lab -> onEntry(Entry("lab", R.drawable.ic_lab, "", null))
            R.id.drawer_pad -> openPad()
            R.id.drawer_toolbox -> openToolbox()
            R.id.drawer_settings -> startActivity(Intent(this, AppSettingsActivity::class.java))
            R.id.drawer_about -> About.show(this)
        }
    }

    private fun onBottomItem(id: Int) {
        when (id) {
            R.id.bottom_home -> return
            R.id.bottom_general -> openLocalPage(LocalSettingsActivity.PAGE_GENERAL)
            R.id.bottom_advanced -> openLocalPage(LocalSettingsActivity.PAGE_ADVANCED)
            R.id.bottom_system -> startActivity(Intent(this, SystemSettingsActivity::class.java))
            R.id.bottom_pad -> openPad()
            R.id.bottom_toolbox -> openToolbox()
            R.id.bottom_settings -> startActivity(Intent(this, AppSettingsActivity::class.java))
        }
        suppressBottomNav = true
        b.bottomNav.selectedItemId = R.id.bottom_home
        suppressBottomNav = false
    }

    private fun switchMode(mode: String) {
        if (prefs.mode == mode) return
        prefs.mode = mode
        render()
        val name =
            getString(if (mode == AppPrefs.MODE_LOCAL) R.string.mode_local else R.string.mode_remote)
        Toast.makeText(this, getString(R.string.mode_switched, name), Toast.LENGTH_SHORT).show()
        refreshDeviceStatus()
    }

    private fun openPad() {
        if (deviceReachable == true) {
            startActivity(Intent(this, RemotePadActivity::class.java))
        } else {
            showPicker()
        }
    }

    private fun openToolbox() {
        if (deviceReachable == true) {
            startActivity(Intent(this, RemoteToolboxActivity::class.java))
        } else {
            showPicker()
        }
    }

    private fun showPicker() {
        picker.launch(Intent(this, RemoteConnectActivity::class.java))
    }

    private fun showLabRemoteDialog() {
        androidx.appcompat.app.AlertDialog.Builder(this)
            .setTitle(R.string.lab_remote_title)
            .setMessage(R.string.lab_remote_msg)
            .setPositiveButton(R.string.lab_remote_switch) { _, _ ->
                prefs.mode = AppPrefs.MODE_LOCAL
                render()
                openLocalPage(LocalSettingsActivity.PAGE_LAB)
            }
            .setNegativeButton(R.string.dialog_cancel, null)
            .show()
    }

    private fun onEntry(e: Entry) {
        when (e.id) {
            "appsettings" -> startActivity(Intent(this, AppSettingsActivity::class.java))
            "general" -> openLocalPage(LocalSettingsActivity.PAGE_GENERAL)
            "advanced" -> openLocalPage(LocalSettingsActivity.PAGE_ADVANCED)
            "system" -> startActivity(Intent(this, SystemSettingsActivity::class.java))
            "lab" -> {
                if (prefs.mode == AppPrefs.MODE_LOCAL) {
                    openLocalPage(LocalSettingsActivity.PAGE_LAB)
                } else {
                    showLabRemoteDialog()
                }
            }
            "remote" -> openPad()
            "preview" -> startActivity(Intent(this, RemotePadActivity::class.java).putExtra("preview", true))
            "status" -> startActivity(Intent(this, StatusActivity::class.java))
            "toolbox" -> openToolbox()
            else -> Toast.makeText(this, R.string.wip, Toast.LENGTH_SHORT).show()
        }
    }

    private fun openLocalPage(page: String) {
        startActivity(
            Intent(this, LocalSettingsActivity::class.java)
                .putExtra(LocalSettingsActivity.EXTRA_PAGE, page)
        )
    }

    companion object {
        private const val REQ_STORAGE = 1001
    }
}

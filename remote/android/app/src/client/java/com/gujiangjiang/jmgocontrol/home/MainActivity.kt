package com.gujiangjiang.jmgocontrol.home

import android.content.Intent
import com.gujiangjiang.jmgocontrol.remote.connect.RemoteDiscovery
import android.os.Bundle
import androidx.activity.result.contract.ActivityResultContracts
import androidx.core.splashscreen.SplashScreen.Companion.installSplashScreen
import com.gujiangjiang.jmgocontrol.R
import com.gujiangjiang.jmgocontrol.core.AppPrefs
import com.gujiangjiang.jmgocontrol.core.BaseActivity
import com.gujiangjiang.jmgocontrol.databinding.ActivityMainBinding
import com.gujiangjiang.jmgocontrol.remote.connect.RemoteConnectActivity
import com.gujiangjiang.jmgocontrol.remote.pad.RemotePadActivity
import com.gujiangjiang.jmgocontrol.remote.protocol.AnymoteClient
import com.gujiangjiang.jmgocontrol.settings.appsettings.AppSettingsActivity
import com.gujiangjiang.jmgocontrol.ui.About

class MainActivity : BaseActivity() {

    private lateinit var b: ActivityMainBinding
    private lateinit var prefs: AppPrefs
    private var deviceReachable: Boolean? = null
    private var checkId = 0
    private var justConnected = false
    private val picker = registerForActivityResult(ActivityResultContracts.StartActivityForResult()) {
        if (it.resultCode == RESULT_OK) {
            checkId++
            deviceReachable = true
            justConnected = true
        }
    }
    private var seenLang = ""

    override fun onCreate(savedInstanceState: Bundle?) {
        installSplashScreen()
        super.onCreate(savedInstanceState)
        prefs = AppPrefs(this)
        b = ActivityMainBinding.inflate(layoutInflater)
        setContentView(b.root)

        setSupportActionBar(b.toolbar)
        b.connectButton.setOnClickListener { showPicker() }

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
        if (!justConnected && intent.getBooleanExtra("manualConnect", false)) {
            deviceReachable = false
            b.connectButton.isEnabled = true
            b.connectButton.setText(R.string.entry_connect)
            b.connectHint.setText(R.string.entry_connect_sub)
            return
        }
        render()
        if (!justConnected) refreshDeviceStatus()
        justConnected = false
    }

    override fun onPause() {
        checkId++
        super.onPause()
    }

    private fun refreshDeviceStatus() {
        val current = ++checkId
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
                    deviceReachable = if (model != null) {
                        val name = model.ifBlank { identity?.model ?: prefs.lastRemoteName }
                        prefs.remember(RemoteDiscovery.RemoteDevice(ip, name, "", identity?.sn.orEmpty()), restoring = true)
                    } else false
                    render()
                }
            }
        }.apply { isDaemon = true }.start()
    }

    private fun render() {
        val name = prefs.lastRemoteName.ifBlank { prefs.lastRemoteIp }
        if (deviceReachable == true) {
            if (!isFinishing) {
                startActivity(Intent(this, RemotePadActivity::class.java))
                finish()
            }
            return
        } else {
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

    }

    private fun showPicker() {
        picker.launch(Intent(this, RemoteConnectActivity::class.java))
    }

}

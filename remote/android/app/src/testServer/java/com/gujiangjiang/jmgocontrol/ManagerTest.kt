package com.gujiangjiang.jmgocontrol

import android.app.Activity
import android.content.Intent
import android.net.wifi.ScanResult
import android.net.wifi.WifiManager
import android.os.Looper
import android.widget.LinearLayout
import android.view.View
import android.view.ViewGroup
import android.widget.TextView
import com.gujiangjiang.jmgocontrol.home.MainActivity
import com.gujiangjiang.jmgocontrol.home.AboutManagerActivity
import com.gujiangjiang.jmgocontrol.settings.LocalSettingsActivity
import com.gujiangjiang.jmgocontrol.settings.appsettings.AppSettingsActivity
import com.gujiangjiang.jmgocontrol.settings.system.SystemSettingsActivity
import com.gujiangjiang.jmgocontrol.settings.system.bluetooth.BluetoothSettingsActivity
import com.gujiangjiang.jmgocontrol.settings.system.clean.CleanSettingsActivity
import com.gujiangjiang.jmgocontrol.settings.system.device.AboutDeviceActivity
import com.gujiangjiang.jmgocontrol.settings.system.language.LanguageSettingsActivity
import com.gujiangjiang.jmgocontrol.settings.system.power.PowerSettingsActivity
import com.gujiangjiang.jmgocontrol.settings.system.update.UpdateSettingsActivity
import com.gujiangjiang.jmgocontrol.settings.system.wifi.WifiSettingsActivity
import com.gujiangjiang.jmgocontrol.ui.PowerLabelState
import com.gujiangjiang.jmgocontrol.ui.RowBuilder
import com.gujiangjiang.jmgocontrol.ui.powerLabel
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config
import org.robolectric.shadows.ShadowDialog
import org.robolectric.shadows.ShadowToast

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [24, 34])
class ManagerTest {
    @Test fun powerLabelOnlyTogglesWhenReady() {
        val controller = Robolectric.buildActivity(PowerSettingsActivity::class.java).setup()
        val page = controller.get()
        val slot = LinearLayout(page)
        val changes = mutableListOf<Boolean>()
        for (state in PowerLabelState.values()) {
            for (busy in listOf(false, true)) {
                slot.removeAllViews()
                RowBuilder(page, slot).powerLabel(page, state, busy) { changes.add(it) }
                val row = slot.getChildAt(0)
                val ready = !busy && state.selected != null
                assertEquals(ready, row.isFocusable)
                assertEquals(ready, row.performClick())
                assertTrue(page.getString(state.note) in row.labels())
            }
        }
        assertEquals(listOf(true, false), changes)
        controller.pause().stop().destroy()
    }

    @Test fun displayShortcutsReuseRollbackAndExcludeLab() {
        val pages = com.gujiangjiang.jmgocontrol.settings.spec.SettingsPages
        assertEquals(listOf(403, 424), pages.shortcut("signal").map { it.cmd })
        assertTrue(pages.shortcut("signal").first().risky)
        assertEquals(setOf(100, 103, 104, 105, 106, 108), pages.shortcut("image").filter { it.risky }.map { it.cmd }.toSet())
        assertFalse("lab" in pages.shortcuts)
    }

    @Test fun aboutChecksDeviceOnlyAfterEightConsecutiveClicks() {
        val controller = Robolectric.buildActivity(AboutManagerActivity::class.java).setup()
        val page = controller.get()
        val button = page.findViewById<View>(R.id.detail)
        assertTrue(button.isFocusable && button.isClickable)
        repeat(3) { button.performClick() }
        shadowOf(Looper.getMainLooper()).idleFor(2100, java.util.concurrent.TimeUnit.MILLISECONDS)
        repeat(3) { button.performClick() }
        controller.pause().resume()
        repeat(3) { button.performClick() }
        assertEquals(0, ShadowToast.shownToastCount())
        for (remaining in 4 downTo 1) {
            button.performClick()
            assertEquals(page.getString(R.string.lab_remaining, remaining), ShadowToast.getTextOfLatestToast())
        }
        assertNull(shadowOf(page).nextStartedActivity)
        assertNull(ShadowDialog.getLatestDialog())
        button.performClick()
        assertNull(shadowOf(page).nextStartedActivity)
        val dialog = requireNotNull(ShadowDialog.getLatestDialog())
        assertTrue(page.getString(R.string.holatek_required) in dialog.window!!.decorView.labels())
        dialog.dismiss()
        shadowOf(Looper.getMainLooper()).idle()
        assertFalse(page.isFinishing)
        controller.pause().stop().destroy()
    }

    @Test fun advancedSettingsRejectDirectLaunchWithoutHolatek() {
        val intent = Intent(RuntimeEnvironment.getApplication(), LocalSettingsActivity::class.java)
            .putExtra(LocalSettingsActivity.EXTRA_PAGE, LocalSettingsActivity.PAGE_ADVANCED)
        val controller = Robolectric.buildActivity(LocalSettingsActivity::class.java, intent).setup()
        val page = controller.get()
        assertEquals(0, page.findViewById<LinearLayout>(R.id.container).childCount)
        val dialog = requireNotNull(ShadowDialog.getLatestDialog())
        assertTrue(page.getString(R.string.holatek_required) in dialog.window!!.decorView.labels())
        dialog.cancel()
        shadowOf(Looper.getMainLooper()).idle()
        assertTrue(page.isFinishing)
        controller.pause().stop().destroy()
    }

    @Test fun mediaVolumeFollowsSystemWhileResumed() {
        val controller = Robolectric.buildActivity(LocalSettingsActivity::class.java).setup()
        val page = controller.get()
        val audio = page.getSystemService(android.media.AudioManager::class.java)!!
        val slider = page.findViewById<android.widget.SeekBar>(R.id.slider)
        val stream = android.media.AudioManager.STREAM_MUSIC
        val target = if (slider.progress == 1) 2 else 1
        audio.setStreamVolume(stream, target, 0)
        shadowOf(Looper.getMainLooper()).idleFor(300, java.util.concurrent.TimeUnit.MILLISECONDS)
        assertEquals(target, slider.progress)
        controller.pause()
        audio.setStreamVolume(stream, 3, 0)
        shadowOf(Looper.getMainLooper()).idleFor(300, java.util.concurrent.TimeUnit.MILLISECONDS)
        assertEquals(target, slider.progress)
        controller.resume()
        assertEquals(3, slider.progress)
        controller.pause().stop().destroy()
    }

    @Test fun wifiPermissionAndResults() {
        val app = RuntimeEnvironment.getApplication()
        val wifi = app.getSystemService(WifiManager::class.java)!!
        wifi.isWifiEnabled = true
        if (android.os.Build.VERSION.SDK_INT >= 28) {
            shadowOf(app.getSystemService(android.location.LocationManager::class.java)!!).setLocationEnabled(true)
        }
        val controller = Robolectric.buildActivity(WifiSettingsActivity::class.java).setup()
        val page = controller.get()
        val rows = page.findViewById<LinearLayout>(R.id.container)
        assertTrue(page.getString(R.string.wifi_location) in rows.labels())
        shadowOf(app).grantPermissions(android.Manifest.permission.ACCESS_FINE_LOCATION)
        shadowOf(wifi).setScanResults(listOf(-70, -40).map { strength ->
            ScanResult().apply { SSID = "TestNet"; level = strength; capabilities = "[WPA2-PSK]" }
        })
        rows.getChildAt(1).performClick()
        page.sendBroadcast(Intent(WifiManager.SCAN_RESULTS_AVAILABLE_ACTION)
            .putExtra(WifiManager.EXTRA_RESULTS_UPDATED, true))
        shadowOf(Looper.getMainLooper()).idle()
        assertEquals(1, rows.labels().count { it == "TestNet" })
        assertTrue(page.getString(R.string.wifi_nearby) in rows.labels())
        assertTrue("WPA2" in rows.labels())
        assertTrue(rows.labels().any { "-40 dBm" in it })
        page.sendBroadcast(Intent(WifiManager.SCAN_RESULTS_AVAILABLE_ACTION)
            .putExtra(WifiManager.EXTRA_RESULTS_UPDATED, false))
        shadowOf(Looper.getMainLooper()).idle()
        assertTrue(page.getString(R.string.wifi_stale) in rows.labels())
        controller.pause().stop().destroy()
    }

    private fun View.labels(): List<CharSequence> = when {
        visibility != View.VISIBLE -> emptyList()
        this is TextView -> listOf(text)
        this is ViewGroup -> (0 until childCount).flatMap { getChildAt(it).labels() }
        else -> emptyList()
    }

    private fun checkPage(type: Class<out Activity>, title: Int, hidden: Int? = null) {
        val controller = Robolectric.buildActivity(type).setup()
        val page = controller.get()
        val labels = page.window.decorView.labels().map { it.toString() }
        assertFalse(page.isFinishing)
        assertTrue("$type: $labels", page.getString(title) in labels)
        if (hidden != null) assertFalse(page.getString(hidden) in labels)
        controller.pause().stop().destroy()
    }

    @Test fun withoutVendorService() {
        checkPage(CleanSettingsActivity::class.java, R.string.system_storage, R.string.clean_run)
        checkPage(UpdateSettingsActivity::class.java, R.string.about_fw, R.string.up_restore)
        checkPage(LanguageSettingsActivity::class.java, R.string.ime_set)
        checkPage(PowerSettingsActivity::class.java, R.string.sys_power, R.string.pwr_shutdown)
        checkPage(AboutDeviceActivity::class.java, R.string.about_model)
        checkPage(AboutManagerActivity::class.java, R.string.about_title)
        checkPage(BluetoothSettingsActivity::class.java, R.string.sys_bluetooth)
        checkPage(WifiSettingsActivity::class.java, R.string.wifi_scan)
        checkPage(LocalSettingsActivity::class.java, R.string.manager_audio)
        checkPage(SystemSettingsActivity::class.java, R.string.sys_update, R.string.sys_fan)
        checkPage(AppSettingsActivity::class.java, R.string.as_agent, R.string.entry_lab)
        checkPage(MainActivity::class.java, R.string.app_name, R.string.sys_fan)
    }
}

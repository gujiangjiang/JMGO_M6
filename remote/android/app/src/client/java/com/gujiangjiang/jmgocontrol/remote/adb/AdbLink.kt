package com.gujiangjiang.jmgocontrol.remote.adb

import android.app.Activity
import android.app.Application
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.widget.Toast
import com.gujiangjiang.jmgocontrol.R
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

/** One transport for the selected device. Network work never runs under the UI thread's lock. */
internal object AdbLink : Application.ActivityLifecycleCallbacks {
    private val timer = Executors.newSingleThreadScheduledExecutor()
    private val main = Handler(Looper.getMainLooper())
    private val visible = mutableSetOf<Activity>()
    private lateinit var app: Application
    private var target = ""
    private var foreground = true
    private var wire: DirectAdb.Wire? = null
    private var failures = 0
    private var generation = 0L
    private var enabled = false
    private val prefs get() = app.getSharedPreferences("adb_link", 0)

    @Synchronized fun select(application: Application, ip: String) {
        if (!::app.isInitialized) {
            app = application
            app.registerActivityLifecycleCallbacks(this)
        }
        if (target == ip) return
        reset()
        target = ip
        enabled = false
    }

    @Synchronized fun forget(ip: String) {
        if (!::app.isInitialized) return
        if (prefs.getString("approved", null) == ip) prefs.edit().remove("approved").apply()
        if (target == ip) select(app, "")
    }

    // Only warm a connection after this phone has successfully used ADB at this address.
    @Synchronized fun remoteReady(ip: String) {
        if (ip == target && ip.isNotBlank() && prefs.getString("approved", null) == ip) {
            enabled = true
            if (foreground && wire == null && failures == 0) acquire(ip)
        }
    }

    @Synchronized fun acquire(ip: String): DirectAdb.Wire {
        check(ip.isNotBlank() && ip == target && foreground)
        enabled = true
        return wire ?: DirectAdb.Wire(ip).also { wire = it; generation++; it.start() }
    }

    @Synchronized fun connected(connection: DirectAdb.Wire) {
        if (wire !== connection) return
        prefs.edit().putString("approved", target).apply()
        if (failures > 0) notifyUser(R.string.adb_restored)
        failures = 0
        heartbeat(connection)
    }

    private fun heartbeat(connection: DirectAdb.Wire) {
        timer.schedule({
            if (synchronized(this) { wire !== connection }) return@schedule
            if (System.nanoTime() - connection.lastPacket >= TimeUnit.SECONDS.toNanos(15)) {
                // Socket 写入也可能卡住，定时器不能跟着等待写锁。
                val watchdog = timer.schedule({
                    lost(connection, java.net.SocketTimeoutException("ADB heartbeat"))
                    connection.close()
                }, 12, TimeUnit.SECONDS)
                Thread({
                    try { connection.ping() } catch (error: Exception) {
                        lost(connection, error)
                        connection.close()
                    } finally { watchdog.cancel(false) }
                }, "ADB heartbeat").start()
            }
            heartbeat(connection)
        }, 15, TimeUnit.SECONDS)
    }

    @Synchronized fun lost(connection: DirectAdb.Wire, error: Exception) {
        if (wire !== connection) return
        wire = null
        val token = ++generation
        if (error is DirectAdb.Authorization || error is DirectAdb.Identity) {
            enabled = false
            failures = 0
            prefs.edit().remove("approved").apply()
            notifyUser(if (error is DirectAdb.Authorization) R.string.live_denied else R.string.live_identity)
            return
        }
        if (failures++ == 0) notifyUser(R.string.adb_reconnecting)
        val delay = (1L shl (failures - 1).coerceAtMost(5)).coerceAtMost(30)
        timer.schedule({ synchronized(this) {
            if (token == generation && foreground && enabled) acquire(target)
        } }, delay, TimeUnit.SECONDS)
    }

    private fun notifyUser(message: Int) {
        val ip = target
        main.post {
            if (foreground && ip == target) Toast.makeText(visible.lastOrNull() ?: app, message, Toast.LENGTH_SHORT).show()
        }
    }

    private fun reset() {
        generation++
        failures = 0
        val old = wire
        wire = null
        old?.close()
    }

    @Synchronized override fun onActivityStarted(activity: Activity) {
        visible.add(activity)
        foreground = true
        if (enabled && wire == null && failures == 0) acquire(target)
    }
    override fun onActivityStopped(activity: Activity) {
        visible.remove(activity)
        main.postDelayed({ synchronized(this) {
            if (visible.isEmpty()) { foreground = false; reset() }
        } }, 1000)
    }
    override fun onActivityCreated(activity: Activity, state: Bundle?) = Unit
    override fun onActivityResumed(activity: Activity) = Unit
    override fun onActivityPaused(activity: Activity) = Unit
    override fun onActivitySaveInstanceState(activity: Activity, state: Bundle) = Unit
    override fun onActivityDestroyed(activity: Activity) = Unit
}

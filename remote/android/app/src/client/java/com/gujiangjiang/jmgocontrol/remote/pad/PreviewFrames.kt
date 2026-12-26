package com.gujiangjiang.jmgocontrol.remote.pad

import android.graphics.Bitmap
import android.os.Handler
import android.os.Looper
import android.os.SystemClock

/** 仅在主线程从遥控页向工具箱交接一帧，离开页面后不会持续采集。 */
internal object PreviewFrames {
    const val freshnessMs = 3_000L
    private val handler = Handler(Looper.getMainLooper())
    private data class Frame(val ip: String, val bitmap: Bitmap, val at: Long)
    private var pending: Frame? = null
    private val expire = Runnable { pending = null }

    private var generation = 0L

    fun begin(): Long {
        handler.removeCallbacks(expire)
        pending = null
        return ++generation
    }

    fun put(ticket: Long, ip: String, bitmap: Bitmap, at: Long) {
        val age = SystemClock.elapsedRealtime() - at
        if (ticket != generation || age !in 0L..freshnessMs) return
        pending = Frame(ip, bitmap, at)
        handler.postDelayed(expire, freshnessMs - age)
    }

    fun take(ip: String): Bitmap? {
        generation++
        val frame = pending ?: return null
        pending = null
        handler.removeCallbacks(expire)
        val age = SystemClock.elapsedRealtime() - frame.at
        return frame.bitmap.takeIf { frame.ip == ip && age in 0L..freshnessMs }
    }
}

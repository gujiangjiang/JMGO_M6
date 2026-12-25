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

    fun put(ip: String, bitmap: Bitmap?, at: Long) {
        handler.removeCallbacks(expire)
        pending = bitmap?.let { Frame(ip, it, at) }
        if (pending != null) handler.postDelayed(expire, freshnessMs)
    }

    fun take(ip: String): Bitmap? {
        val frame = pending ?: return null
        pending = null
        handler.removeCallbacks(expire)
        val age = SystemClock.elapsedRealtime() - frame.at
        return frame.bitmap.takeIf { frame.ip == ip && age in 0L..freshnessMs }
    }
}

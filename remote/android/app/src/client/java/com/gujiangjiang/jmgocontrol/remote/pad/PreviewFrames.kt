package com.gujiangjiang.jmgocontrol.remote.pad

import android.graphics.Bitmap

/**
 * 全局最新预览帧：遥控页在播放视频流时定期抓取 TextureView 当前帧，
 * 供工具箱等入口在用户仍然对着投影仪画面时秒级截图，避免慢速 ADB screencap。
 * 帧带时间戳，超过 [freshnessMs] 视为过期（会话可能已结束），调用方回退 ADB。
 */
object PreviewFrames {
    @Volatile private var frame: Bitmap? = null
    @Volatile private var at = 0L

    const val freshnessMs = 3_000L

    /** 抓帧并存入；由遥控页播放线程调用。 */
    fun put(bitmap: Bitmap) {
        frame = bitmap
        at = System.currentTimeMillis()
    }

    /** 取走最近一帧；过期返回 null 且清空。 */
    fun take(): Bitmap? {
        val f = frame ?: return null
        if (System.currentTimeMillis() - at > freshnessMs) {
            clear()
            return null
        }
        frame = null
        return f
    }

    fun clear() {
        frame = null
        at = 0L
    }
}

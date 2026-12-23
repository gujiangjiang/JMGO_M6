package com.gujiangjiang.jmgocontrol.agent

import android.app.ActivityManager
import android.content.Context
import android.os.Build
import android.os.Environment
import android.os.StatFs
import com.gujiangjiang.jmgocontrol.holatek.HolatekApi
import com.gujiangjiang.jmgocontrol.holatek.HolatekCmd
import org.json.JSONObject
import java.io.File

/** 仅在 PIN 验证后的 /status 请求中取样；不以当前进程负载代替整机 CPU。 */
internal class ProjectorStats(context: Context, private val api: HolatekApi?) {
    private val manager = context.getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
    private var last: Pair<Long, Long>? = null
    private val dmdTypeCommand by lazy {
        runCatching {
            Class.forName("android.app.HolatekOSConfig\$Command").getField("DLP_CMD_DMD_TYPE").getInt(null)
        }.getOrNull()
    }

    private fun cpu(): Int? = runCatching {
        val ticks = File("/proc/stat").bufferedReader().use { it.readLine() }
            .trim().split(Regex("\\s+"))
        require(ticks.first() == "cpu" && ticks.size >= 6)
        val times = ticks.drop(1).take(8).map { it.toLong() }
        val total = times.sum()
        val idle = times[3] + times[4]
        val previous = last
        last = total to idle
        if (previous == null || total <= previous.first || idle < previous.second) null
        else (100 - 100 * (idle - previous.second) / (total - previous.first)).toInt().coerceIn(0, 100)
    }.getOrNull()

    @Synchronized
    fun snapshot(): JSONObject = JSONObject().apply {
        put("model", Build.MODEL)
        put("android", Build.VERSION.RELEASE)
        put("firmware", Build.DISPLAY)
        val percent = cpu()
        put("cpuPercent", percent ?: JSONObject.NULL)
        put("cpuState", when {
            percent != null -> "ready"
            last != null -> "sampling"
            else -> "unavailable"
        })
        val mem = ActivityManager.MemoryInfo().also { manager.getMemoryInfo(it) }
        put("ramTotal", mem.totalMem)
        put("ramUsed", mem.totalMem - mem.availMem)
        val disk = StatFs(Environment.getDataDirectory().absolutePath)
        put("romTotal", disk.totalBytes)
        put("romUsed", disk.totalBytes - disk.availableBytes)
        fun read(cmd: Int) = api?.getString(HolatekCmd.SVC_DLP, cmd)?.takeIf { it.isNotBlank() }
        put("sn", read(HolatekCmd.SN) ?: JSONObject.NULL)
        put("dlp", read(HolatekCmd.VERSION_DLP) ?: JSONObject.NULL)
        put("mcu", read(HolatekCmd.VERSION_MCU) ?: JSONObject.NULL)
        put("dmdType", dmdTypeCommand?.let { api?.get(HolatekCmd.SVC_DLP, it) }?.takeIf { it >= 0 } ?: JSONObject.NULL)
    }
}

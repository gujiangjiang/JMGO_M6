package com.gujiangjiang.jmgocontrol.remote.adb

import org.json.JSONObject

internal class AdbStats {
    private var last: Pair<Long, Long>? = null

    fun sample(text: String) = JSONObject().apply {
        val lines = text.lines().map { it.trim() }
        listOf("model", "android", "firmware", "sn").zip(lines).forEach { (key, value) ->
            if (value.isNotEmpty()) put(key, value)
        }
        var total: Long? = null
        var available: Long? = null
        fun amount(s: String) = s.toLongOrNull()?.takeIf { it in 0L..1_000_000_000_000L }
        for (line in lines.drop(4)) {
            val fields = line.split(Regex("\\s+"))
            if (fields.size < 2) continue
            when (fields.first()) {
                "cpu" -> {
                    val ticks = fields.drop(1).take(8).mapNotNull(::amount)
                    if (ticks.size < 5) continue
                    val sum = ticks.sum()
                    val idle = ticks[3] + ticks[4]
                    val previous = last
                    if (previous != null && sum > previous.first && idle >= previous.second) {
                        put("cpuPercent", (100 - 100 * (idle - previous.second) / (sum - previous.first)).coerceAtLeast(0))
                    } else put("cpuState", "sampling")
                    last = sum to idle
                }
                "MemTotal:" -> total = amount(fields[1])
                "MemAvailable:" -> available = amount(fields[1])
                else -> if (fields.last() == "/data" && fields.size >= 5) {
                    val size = amount(fields[1]) ?: continue
                    val free = amount(fields[3]) ?: continue
                    if (size >= free) {
                        put("romTotal", size * 1024)
                        put("romUsed", (size - free) * 1024)
                    }
                }
            }
        }
        if (total != null && available != null && total >= available) {
            put("ramTotal", total * 1024)
            put("ramUsed", (total - available) * 1024)
        }
    }
}

package com.gujiangjiang.jmgocontrol.ui

import java.util.Locale

/**
 * 通用展示格式化。
 *
 * 字节数的人性化格式化原先在「远程文件管理」与「关于设备」各写了一份
 * （formatSize / fmt），逻辑一致只是阈值措辞略异。这里收拢为一个实现，供两处共用。
 */
object Formatters {

    /** 将字节数格式化为人类可读大小（B / KB / MB / GB）。 */
    fun size(bytes: Long): String {
        if (bytes < 1024) return "$bytes B"
        val kb = bytes / 1024.0
        if (kb < 1024) return String.format(Locale.US, "%.1f KB", kb)
        val mb = kb / 1024.0
        if (mb < 1024) return String.format(Locale.US, "%.1f MB", mb)
        return String.format(Locale.US, "%.2f GB", mb / 1024.0)
    }

    /** 整数字节数，对 MB 以下取整、GB 保留一位小数的紧凑版（用于「关于设备」）。 */
    fun storage(bytes: Long): String {
        val gb = 1024L * 1024 * 1024
        if (bytes >= gb) return String.format(Locale.US, "%.1f GB", bytes / gb.toDouble())
        val mb = 1024L * 1024
        if (bytes >= mb) return String.format(Locale.US, "%.0f MB", bytes / mb.toDouble())
        return String.format(Locale.US, "%.0f KB", bytes / 1024.0)
    }
}

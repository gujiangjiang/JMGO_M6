package com.gujiangjiang.jmgocontrol.settings.system.power

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.os.Environment
import android.system.ErrnoException
import android.system.Os
import android.system.OsConstants
import com.gujiangjiang.jmgocontrol.holatek.HolatekApi
import com.gujiangjiang.jmgocontrol.ui.PowerLabelState
import java.io.File
import java.io.RandomAccessFile
import java.security.MessageDigest

/** 管家与手机 ADB 使用同一目录，只有开关版桌面才允许写入。由后台线程调用。 */
internal object PowerLabel {
    private fun installed(context: Context): Boolean {
        if (!HolatekApi.supportsM6Modes) return false
        val launcher = context.packageManager.getApplicationInfo("com.jmgo.launcher", 0)
        if (launcher.sourceDir != PowerLabelSpec.APK) return false
        val block = ByteArray(4096)
        RandomAccessFile(PowerLabelSpec.LIBRARY, "r").use { lib ->
            if (lib.length() != PowerLabelSpec.SIZE) return false
            lib.seek(PowerLabelSpec.BLOCK * block.size)
            lib.readFully(block)
        }
        val hash = MessageDigest.getInstance("SHA-256").digest(block).joinToString("") { "%02x".format(it) }
        return hash == PowerLabelSpec.BLOCK_SHA256
    }

    fun hasPermission(context: Context) =
        context.checkSelfPermission(Manifest.permission.WRITE_EXTERNAL_STORAGE) == PackageManager.PERMISSION_GRANTED

    private fun read(): PowerLabelState = try {
        val stat = Os.lstat(PowerLabelSpec.MARKER)
        if (OsConstants.S_ISDIR(stat.st_mode)) PowerLabelState.ON else PowerLabelState.STORAGE
    } catch (error: ErrnoException) {
        if (error.errno == OsConstants.ENOENT) PowerLabelState.OFF else PowerLabelState.STORAGE
    }

    fun checkOrSet(context: Context, requested: Boolean?): PowerLabelState {
        if (!runCatching { installed(context) }.getOrDefault(false)) return PowerLabelState.PATCH_REQUIRED
        if (!hasPermission(context) || Environment.getExternalStorageState() != Environment.MEDIA_MOUNTED) {
            return PowerLabelState.STORAGE
        }
        return runCatching {
            val current = read()
            if (requested == null || current.selected == null || requested == current.selected) return current
            if (requested) {
                check(File(PowerLabelSpec.MARKER).mkdir())
            } else {
                // 保留末尾 /，即使路径在检查后变成普通文件，也不能删除它。
                Os.remove(PowerLabelSpec.MARKER + "/")
            }
            read().takeIf { it.selected == requested } ?: PowerLabelState.UNKNOWN
        }.getOrDefault(PowerLabelState.STORAGE)
    }
}

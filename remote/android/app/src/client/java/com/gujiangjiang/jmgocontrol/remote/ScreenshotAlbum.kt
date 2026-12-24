package com.gujiangjiang.jmgocontrol.remote

import android.Manifest
import android.content.ContentValues
import android.content.pm.PackageManager
import android.media.MediaScannerConnection
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import android.widget.Toast
import androidx.activity.ComponentActivity
import androidx.activity.result.contract.ActivityResultContracts
import com.gujiangjiang.jmgocontrol.R
import java.io.ByteArrayOutputStream
import java.io.File

internal class ScreenshotAlbum(private val host: ComponentActivity, private val capture: () -> Unit) {
    private val permission = host.registerForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
        if (granted) capture() else Toast.makeText(host, R.string.shot_permission, Toast.LENGTH_LONG).show()
    }

    fun requestCapture() {
        val write = Manifest.permission.WRITE_EXTERNAL_STORAGE
        if (Build.VERSION.SDK_INT < 29 && host.checkSelfPermission(write) != PackageManager.PERMISSION_GRANTED) {
            permission.launch(write)
        } else capture()
    }

    /** 在取图线程写入原始 PNG，完成后再让相册可见。 */
    @Suppress("DEPRECATION")
    fun save(bytes: ByteArray): Boolean = try {
        val album = "坚果遥控器"
        val name = "JMGO-${System.currentTimeMillis()}.png"
        val pictures = Environment.DIRECTORY_PICTURES
        if (Build.VERSION.SDK_INT >= 29) {
            val resolver = host.contentResolver
            val values = ContentValues().apply {
                put(MediaStore.Images.Media.DISPLAY_NAME, name)
                put(MediaStore.Images.Media.MIME_TYPE, "image/png")
                put(MediaStore.Images.Media.RELATIVE_PATH, "$pictures/$album")
                put(MediaStore.Images.Media.IS_PENDING, 1)
            }
            val uri = checkNotNull(resolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values))
            try {
                checkNotNull(resolver.openOutputStream(uri)).use { it.write(bytes) }
                values.clear()
                values.put(MediaStore.Images.Media.IS_PENDING, 0)
                check(resolver.update(uri, values, null, null) == 1)
            } catch (e: Exception) {
                resolver.delete(uri, null, null)
                throw e
            }
        } else {
            val dir = File(Environment.getExternalStoragePublicDirectory(pictures), album)
            check(dir.mkdirs() || dir.isDirectory)
            val file = File(dir, name)
            check(file.createNewFile())
            try {
                file.writeBytes(bytes)
            } catch (e: Exception) {
                file.delete()
                throw e
            }
            MediaScannerConnection.scanFile(host.applicationContext, arrayOf(file.path), arrayOf("image/png"), null)
        }
        true
    } catch (_: Exception) { false }

    /** 保存本地位图（把 Bitmap 编码为 PNG 后走 save）。用于预览画面直接取帧截图。 */
    fun saveFrame(bitmap: android.graphics.Bitmap): Boolean = try {
        val bos = ByteArrayOutputStream()
        check(bitmap.compress(android.graphics.Bitmap.CompressFormat.PNG, 100, bos))
        save(bos.toByteArray())
    } catch (_: Exception) { false }
}

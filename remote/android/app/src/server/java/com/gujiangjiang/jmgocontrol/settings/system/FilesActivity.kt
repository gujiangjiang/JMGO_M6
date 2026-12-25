package com.gujiangjiang.jmgocontrol.settings.system

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.provider.Settings
import android.text.format.Formatter
import android.widget.EditText
import android.widget.Toast
import com.google.android.material.dialog.MaterialAlertDialogBuilder
import com.gujiangjiang.jmgocontrol.R
import java.io.File
import java.text.DateFormat
import java.util.Date

class FilesActivity : BrowserActivity() {
    private val files by lazy { LocalFiles(Environment.getExternalStorageDirectory()) }
    private lateinit var dir: File
    private var clip: File? = null
    private var move = false

    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        dir = state?.getString("dir")?.let { File(it) } ?: files.root
        clip = state?.getString("clip")?.let { File(it) }
        move = state?.getBoolean("move") ?: false
        b.title.setText(R.string.local_files)
        b.tools.setOnClickListener { if (allowed()) tools() else grant() }
    }

    override fun onSaveInstanceState(outState: Bundle) {
        outState.putString("dir", dir.path)
        outState.putString("clip", clip?.path)
        outState.putBoolean("move", move)
        super.onSaveInstanceState(outState)
    }

    private fun allowed() = if (Build.VERSION.SDK_INT >= 30) Environment.isExternalStorageManager()
        else checkSelfPermission(Manifest.permission.WRITE_EXTERNAL_STORAGE) == PackageManager.PERMISSION_GRANTED

    private fun grant() {
        if (Build.VERSION.SDK_INT >= 30) {
            runCatching { startActivity(Intent(Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION, Uri.parse("package:$packageName"))) }
                .onFailure { openSettings(Settings.ACTION_MANAGE_ALL_FILES_ACCESS_PERMISSION) }
        } else requestPermissions(arrayOf(Manifest.permission.READ_EXTERNAL_STORAGE, Manifest.permission.WRITE_EXTERNAL_STORAGE), 2)
    }

    override fun onResume() {
        super.onResume()
        if (allowed()) refresh() else {
            b.tools.setText(R.string.local_permission)
            b.status.setText(R.string.local_files_sub)
        }
    }

    private fun header() {
        val path = dir.path.removePrefix(files.root.path).ifEmpty { "/" }
        val pending = clip?.let {
            val task = getString(if (move) R.string.local_cut else R.string.local_copy)
            "  ·  $task: ${it.name} → ${getString(R.string.local_paste)}"
        }.orEmpty()
        b.tools.text = "${getString(R.string.local_tools)}  ·  $path$pending"
    }

    private fun refresh(reset: Boolean = false, operation: (() -> Unit)? = null) {
        header()
        val current = dir
        load(reset) {
            if (operation != null) {
                val ok = runCatching(operation).isSuccess
                runOnUiThread {
                    if (!isDestroyed && !isFinishing) Toast.makeText(this,
                        if (ok) R.string.action_done else R.string.local_error, Toast.LENGTH_LONG).show()
                }
            }
            val format = DateFormat.getDateTimeInstance(DateFormat.SHORT, DateFormat.SHORT)
            files.list(current).map { file ->
                val folder = file.isDirectory
                val size = if (folder) getString(R.string.local_dir) else Formatter.formatShortFileSize(this, file.length())
                val stamp = format.format(Date(file.lastModified()))
                Entry(if (folder) R.drawable.ic_folder else R.drawable.ic_file, file.name, stamp, size) {
                    actions(file, folder, "$file\n$size\n$stamp")
                }
            }
        }
    }

    private fun enter(folder: File) { dir = folder; refresh(true) }

    @Deprecated("TV remote back key")
    override fun onBackPressed() {
        if (dir == files.root || !allowed()) finish() else if (b.tools.isEnabled) enter(requireNotNull(dir.parentFile))
    }

    private fun tools() {
        val current = dir
        val actions = linkedMapOf<Int, () -> Unit>()
        if (current != files.root) actions[R.string.local_up] = { enter(requireNotNull(current.parentFile)) }
        clip?.let { source ->
            val cut = move
            actions[R.string.local_paste] = {
                nameDialog(R.string.local_paste, source.name) { name ->
                    refresh {
                        files.transfer(source, current, name, cut)
                        runOnUiThread { clip = null; header() }
                    }
                }
            }
            actions[R.string.local_clear] = { clip = null; header() }
        }
        for (label in listOf(R.string.local_create_dir, R.string.local_create_file)) {
            actions[label] = { nameDialog(label) { name -> refresh { files.create(current, name, label == R.string.local_create_dir) } } }
        }
        actions[R.string.manage_refresh] = { refresh() }
        menu(current.path, actions)
    }

    private fun actions(file: File, folder: Boolean, info: String) {
        val actions = linkedMapOf<Int, () -> Unit>()
        if (folder) actions[R.string.local_enter] = { enter(file) }
        actions[R.string.local_properties] = {
            MaterialAlertDialogBuilder(this).setTitle(R.string.local_properties).setMessage(info).setPositiveButton(R.string.dialog_ok, null).show()
        }
        actions[R.string.local_copy] = { select(file, false) }
        actions[R.string.local_cut] = { select(file, true) }
        actions[R.string.local_rename] = {
            nameDialog(R.string.local_rename, file.name) { name ->
                refresh { files.transfer(file, requireNotNull(file.parentFile), name, true) }
            }
        }
        actions[R.string.local_delete] = {
            confirm(R.string.local_delete, "$file\n${getString(R.string.local_warning)}") { refresh { files.remove(file) } }
        }
        menu(file.name, actions)
    }

    private fun select(file: File, cut: Boolean) {
        clip = file; move = cut; header(); b.tools.requestFocus()
    }

    private fun nameDialog(title: Int, initial: String = "", save: (String) -> Unit) {
        val input = EditText(this).apply { setSingleLine(); setText(initial); selectAll() }
        MaterialAlertDialogBuilder(this).setTitle(title).setView(input)
            .setNegativeButton(R.string.dialog_cancel, null)
            .setPositiveButton(R.string.dialog_ok) { _, _ -> save(input.text.toString()) }.show()
    }
}

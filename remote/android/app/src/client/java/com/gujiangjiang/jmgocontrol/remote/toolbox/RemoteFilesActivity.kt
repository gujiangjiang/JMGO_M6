package com.gujiangjiang.jmgocontrol.remote.toolbox

import android.os.Bundle
import android.provider.OpenableColumns
import android.view.LayoutInflater
import android.view.ViewGroup
import android.widget.Toast
import androidx.recyclerview.widget.GridLayoutManager
import androidx.recyclerview.widget.RecyclerView
import com.gujiangjiang.jmgocontrol.R
import com.gujiangjiang.jmgocontrol.core.AppPrefs
import com.gujiangjiang.jmgocontrol.core.BaseActivity
import com.gujiangjiang.jmgocontrol.databinding.ActivityRemoteFilesBinding
import com.gujiangjiang.jmgocontrol.databinding.ItemFileBinding
import com.gujiangjiang.jmgocontrol.remote.adb.AdbTool
import com.gujiangjiang.jmgocontrol.remote.adb.DirectAdb
import androidx.activity.result.contract.ActivityResultContracts
import com.gujiangjiang.jmgocontrol.remote.session.RemoteSession
import com.gujiangjiang.jmgocontrol.threading.onUi
import com.gujiangjiang.jmgocontrol.ui.Formatters
import com.gujiangjiang.jmgocontrol.ui.Ui
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

class RemoteFilesActivity : BaseActivity() {

    private lateinit var b: ActivityRemoteFilesBinding
    private lateinit var prefs: AppPrefs
    private lateinit var session: RemoteSession
    private var currentPath = "/sdcard"
    private val items = ArrayList<AdbTool.Item>()
    private lateinit var adapter: FileAdapter
    private var loading = false

    private var pending: AdbTool.Item? = null
    private val export = registerForActivityResult(ActivityResultContracts.CreateDocument("application/octet-stream")) { uri ->
        val item = pending
        pending = null
        if (uri != null && item != null) transfer { adb, folder ->
            checkNotNull(contentResolver.openOutputStream(uri)).use { out ->
                AdbTool.download(adb, "$folder/${item.name}", item.size, out)
            }
        }
    }
    private val upload = registerForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        if (uri == null) return@registerForActivityResult
        val folder = currentPath
        val name = runCatching {
            contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use {
                if (it.moveToFirst()) it.getString(0) else null
            }
        }.getOrNull() ?: "upload.bin"
        androidx.appcompat.app.AlertDialog.Builder(this).setTitle(R.string.fs_upload)
            .setMessage(getString(R.string.adb_upload_confirm, session.ip, "$folder/$name"))
            .setNegativeButton(R.string.dialog_cancel, null)
            .setPositiveButton(R.string.fs_upload) { _, _ ->
                transfer { adb, _ ->
                    val bytes = checkNotNull(contentResolver.openInputStream(uri)).use { AdbTool.readFile(it) }
                    AdbTool.upload(adb, folder, name, bytes)
                }
            }.show()
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        b = ActivityRemoteFilesBinding.inflate(layoutInflater)
        setContentView(b.root)
        prefs = AppPrefs(this)
        session = RemoteSession.fromExtras(
            intent.getStringExtra(EXTRA_IP),
            intent.getStringExtra(EXTRA_NAME),
            prefs
        )

        adapter = FileAdapter(items) { item ->
            if (!loading) when {
                item.dir -> load("$currentPath/${item.name}")
                item.size > AdbTool.LIMIT -> Toast.makeText(this, R.string.adb_size_error, Toast.LENGTH_LONG).show()
                else -> {
                    pending = item
                    runCatching { export.launch(item.name) }.onFailure { error(it) }
                }
            }
        }
        b.fsList.layoutManager = GridLayoutManager(this, Ui.span(this))
        b.fsList.adapter = adapter

        b.fsUp.setOnClickListener { if (currentPath != "/sdcard") load(currentPath.substringBeforeLast('/')) }
        b.fsRefresh.setOnClickListener { load(currentPath) }
        b.fsUpload.setOnClickListener { if (!loading) runCatching { upload.launch(arrayOf("*/*")) }.onFailure { error(it) } }

        load(currentPath)
    }

    private fun error(t: Throwable) {
        Toast.makeText(this, if (t is IllegalArgumentException) R.string.adb_size_error else R.string.adb_error,
            Toast.LENGTH_LONG).show()
    }

    private fun transfer(work: (DirectAdb, String) -> Unit) {
        if (loading) return
        loading = true
        val folder = currentPath
        b.fsPath.setText(R.string.tb_working)
        Thread {
            val result = runCatching { DirectAdb(session.ip).use { work(it, folder) } }
            onUi(this) {
                loading = false
                b.fsPath.text = folder
                result.onFailure { error(it) }.onSuccess {
                    Toast.makeText(this, R.string.adb_done, Toast.LENGTH_SHORT).show()
                    load(folder)
                }
            }
        }.start()
    }

    private fun load(path: String) {
        if (loading) return
        loading = true
        b.fsPath.setText(R.string.reading)
        Thread {
            val result = runCatching { DirectAdb(session.ip).use { AdbTool.files(it, path) } }
            onUi(this) {
                loading = false
                result.onFailure { error(it) }.onSuccess { rows ->
                    currentPath = path
                    items.clear(); items.addAll(rows)
                    adapter.notifyDataSetChanged()
                    if (items.isEmpty()) Toast.makeText(this, R.string.fs_empty, Toast.LENGTH_SHORT).show()
                }
                b.fsPath.text = currentPath
                b.fsUp.isEnabled = currentPath != "/sdcard"
            }
        }.start()
    }

    private class FileAdapter(
        private val items: List<AdbTool.Item>,
        private val onClick: (AdbTool.Item) -> Unit
    ) : RecyclerView.Adapter<FileAdapter.VH>() {

        class VH(val b: ItemFileBinding) : RecyclerView.ViewHolder(b.root)

        override fun onCreateViewHolder(parent: ViewGroup, viewType: Int): VH {
            return VH(ItemFileBinding.inflate(LayoutInflater.from(parent.context), parent, false))
        }

        override fun getItemCount(): Int = items.size

        override fun onBindViewHolder(holder: VH, position: Int) {
            val f = items[position]
            holder.b.fileIcon.setImageResource(
                if (f.dir) R.drawable.ic_folder else R.drawable.ic_file
            )
            holder.b.fileName.text = f.name
            val df = SimpleDateFormat("yyyy-MM-dd HH:mm", Locale.getDefault())
            holder.b.fileSub.text = if (f.dir) {
                holder.b.root.context.getString(R.string.fs_dir)
            } else {
                df.format(Date(f.mtime)) + " · " + Formatters.size(f.size)
            }
            holder.b.root.setOnClickListener { onClick(f) }
        }
    }

    companion object {
        const val EXTRA_IP = "ip"
        const val EXTRA_NAME = "name"
    }
}

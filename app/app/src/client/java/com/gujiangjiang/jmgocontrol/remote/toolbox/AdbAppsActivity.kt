package com.gujiangjiang.jmgocontrol.remote.toolbox

import android.net.Uri
import android.os.Bundle
import android.provider.OpenableColumns
import android.text.format.Formatter
import android.view.View
import android.widget.*
import androidx.activity.result.contract.ActivityResultContracts
import androidx.appcompat.app.AlertDialog
import com.gujiangjiang.jmgocontrol.R
import com.gujiangjiang.jmgocontrol.remote.adb.AdbTool
import com.gujiangjiang.jmgocontrol.remote.adb.DirectAdb
import com.gujiangjiang.jmgocontrol.threading.onUi

class AdbAppsActivity : ToolPage() {
    override val heading = R.string.adb_apps
    private var apps = emptyList<AdbTool.App>()
    private lateinit var list: ListView
    private lateinit var category: Spinner
    private var busy = false
    private val picker = registerForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        if (uri != null) confirmInstall(uri)
    }

    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        val controls = LinearLayout(this)
        val types = listOf(R.string.adb_user, R.string.adb_system, R.string.adb_disabled, R.string.adb_all)
        category = controls.choice(types.map { getString(it) }, R.string.adb_apps)
        controls.addView(Button(this).apply {
            setText(R.string.adb_install)
            setOnClickListener {
                if (!busy) runCatching { picker.launch(arrayOf("application/vnd.android.package-archive", "application/octet-stream")) }
                    .onFailure { status.setText(R.string.tb_pick_fail) }
            }
        })
        controls.addView(Button(this).apply { setText(R.string.fs_refresh); setOnClickListener { load() } })
        page.addView(controls)
        list = ListView(this)
        page.addView(list, LinearLayout.LayoutParams(-1, 0, 1f))
        category.onItemSelectedListener = object : AdapterView.OnItemSelectedListener {
            override fun onItemSelected(parent: AdapterView<*>?, v: View?, index: Int, id: Long) = render()
            override fun onNothingSelected(parent: AdapterView<*>?) {}
        }
        load()
    }

    override fun render() {
        if (!::list.isInitialized) return
        val rows = apps.filter { app -> app.id.contains(filter, true) && when (category.selectedItemPosition) {
            0 -> !app.system
            1 -> app.system
            2 -> app.disabled
            else -> true
        } }
        val labels = rows.map { if (it.disabled) "${it.id} · ${getString(R.string.adb_disabled)}" else it.id }
        list.adapter = ArrayAdapter(this, android.R.layout.simple_list_item_1, labels)
        list.setOnItemClickListener { _, _, position, _ ->
            val app = rows[position]
            request({ AdbTool.details(it, app) }) { show(app, it) }
        }
    }

    private fun <T> request(work: (DirectAdb) -> T, done: (T) -> Unit) {
        if (busy) return
        busy = true
        status.setText(R.string.tb_working)
        val ip = session.ip
        Thread {
            val result = runCatching { DirectAdb(ip).use { work(it) } }
            onUi(this) {
                busy = false
                status.text = ""
                result.onSuccess(done).onFailure {
                    status.setText(if (it is IllegalArgumentException) R.string.adb_size_error else R.string.adb_error)
                }
            }
        }.start()
    }

    private fun load() = request({ AdbTool.packages(it) }) { apps = it; render() }

    private fun show(app: AdbTool.App, report: String) {
        val box = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        val fields = report.lines().map { it.trim() }
        val labels = mapOf("versionName" to R.string.adb_version, "firstInstallTime" to R.string.adb_first,
            "lastUpdateTime" to R.string.adb_updated)
        val size = fields.filter { it.startsWith("bytes=") }.sumOf { it.substringAfter('=').toLongOrNull() ?: 0L }
        box.addView(TextView(this).apply {
            val pad = (resources.displayMetrics.density * 18).toInt()
            setPadding(pad, pad, pad, pad); setTextIsSelectable(true)
            text = buildString {
                appendLine("${getString(R.string.adb_package)}: ${app.id}")
                for ((key, label) in labels) {
                    val value = fields.firstOrNull { it.startsWith("$key=") }?.substringAfter('=') ?: "—"
                    appendLine("${getString(label)}: $value")
                }
                appendLine(getString(R.string.adb_size) + ": " + if (size > 0) Formatter.formatFileSize(this@AdbAppsActivity, size) else "—")
                if (app.protected) append(getString(R.string.adb_protected))
            }
        })
        val dialog = AlertDialog.Builder(this).setTitle(R.string.adb_apps)
            .setView(ScrollView(this).apply { addView(box) }).setNegativeButton(R.string.about_done, null).create()
        fun button(label: Int, action: AdbTool.Action) {
            box.addView(Button(this).apply {
                setText(label)
                setOnClickListener {
                    dialog.dismiss()
                    confirm(label, getString(R.string.adb_confirm, getString(label), app.id, session.ip)) {
                        AdbTool.change(it, app, action)
                    }
                }
            })
        }
        if (!app.protected) {
            if (app.disabled) button(R.string.adb_enable, AdbTool.Action.ENABLE)
            else button(R.string.adb_disable, AdbTool.Action.DISABLE)
            button(R.string.adb_clear, AdbTool.Action.CLEAR)
            button(R.string.adb_uninstall, AdbTool.Action.UNINSTALL)
        }
        dialog.show()
    }

    private fun confirm(label: Int, message: String, operation: (DirectAdb) -> Unit) {
        AlertDialog.Builder(this).setTitle(label).setMessage(message).setNegativeButton(R.string.dialog_cancel, null)
            .setPositiveButton(label) { _, _ ->
                request(operation) { Toast.makeText(this, R.string.adb_done, Toast.LENGTH_SHORT).show(); load() }
            }.show()
    }

    private fun confirmInstall(uri: Uri) {
        val name = runCatching {
            contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use {
                if (it.moveToFirst()) it.getString(0) else null
            }
        }.getOrNull()
        if (name == null || !name.endsWith(".apk", true)) { status.setText(R.string.tb_pick_fail); return }
        confirm(R.string.adb_install, getString(R.string.adb_install_confirm, session.ip, name)) { adb ->
            val data = checkNotNull(contentResolver.openInputStream(uri)).use { AdbTool.readFile(it) }
            AdbTool.install(adb, data)
        }
    }
}

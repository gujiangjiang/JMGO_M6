package com.gujiangjiang.jmgocontrol.remote.toolbox

import com.google.android.material.dialog.MaterialAlertDialogBuilder
import android.graphics.BitmapFactory
import android.net.Uri
import android.os.Bundle
import android.provider.OpenableColumns
import android.text.format.Formatter
import android.util.Base64
import android.view.View
import android.view.ViewGroup
import android.widget.*
import androidx.activity.result.contract.ActivityResultContracts
import com.gujiangjiang.jmgocontrol.R
import com.gujiangjiang.jmgocontrol.core.AppPrefs
import com.gujiangjiang.jmgocontrol.remote.adb.AdbTool
import com.gujiangjiang.jmgocontrol.remote.adb.DirectAdb
import com.gujiangjiang.jmgocontrol.remote.agent.AgentClient
import com.gujiangjiang.jmgocontrol.remote.session.RemoteSession
import com.gujiangjiang.jmgocontrol.threading.onUi
import org.json.JSONArray
import org.json.JSONObject

class AdbAppsActivity : ToolPage() {
    override val heading = R.string.adb_apps
    private var apps = emptyList<AdbTool.App>()
    /** 包名 → (应用名, 图标 base64)，来自投影仪助手；拿不到助手时为空（退回仅显示包名） */
    private var details = emptyMap<String, Pair<String, String?>>()
    private lateinit var list: ListView
    private lateinit var category: Spinner
    private lateinit var loading: android.widget.ProgressBar
    private var busy = false
    private var pendingList = false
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
        loading = android.widget.ProgressBar(this).apply {
            visibility = View.GONE
            layoutParams = LinearLayout.LayoutParams(-1, -2).apply {
                topMargin = (10 * resources.displayMetrics.density).toInt()
            }
        }
        page.addView(loading)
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
        val rows = apps.filter { app ->
            (app.id.contains(filter, true) || details[app.id]?.first?.contains(filter, true) == true) && when (category.selectedItemPosition) {
            0 -> !app.system
            1 -> app.system
            2 -> app.disabled
            else -> true
        } }
        val adp = object : BaseAdapter() {
            override fun getCount() = rows.size
            override fun getItem(pos: Int) = rows[pos]
            override fun getItemId(pos: Int) = rows[pos].id.hashCode().toLong()
            override fun getView(pos: Int, convert: View?, parent: ViewGroup): View {
                val app = rows[pos]
                val row = convert as? LinearLayout ?: LinearLayout(this@AdbAppsActivity).apply {
                    orientation = LinearLayout.HORIZONTAL
                    gravity = android.view.Gravity.CENTER_VERTICAL
                    minimumHeight = (62 * resources.displayMetrics.density).toInt()
                    setPadding((14 * resources.displayMetrics.density).toInt(), 0,
                        (14 * resources.displayMetrics.density).toInt(), 0)
                    setBackgroundResource(R.drawable.bg_entry)
                }
                val icon = row.getChildAt(0) as? ImageView ?: ImageView(this@AdbAppsActivity).apply {
                    layoutParams = LinearLayout.LayoutParams(
                        (40 * resources.displayMetrics.density).toInt(),
                        (40 * resources.displayMetrics.density).toInt()
                    )
                    importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO
                    row.addView(this, 0)
                }
                val meta = row.getChildAt(1) as? LinearLayout ?: LinearLayout(this@AdbAppsActivity).apply {
                    orientation = LinearLayout.VERTICAL
                    layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
                    setPadding((12 * resources.displayMetrics.density).toInt(), 0, 0, 0)
                    row.addView(this)
                }
                val title = if (meta.childCount > 0) meta.getChildAt(0) as TextView else TextView(this@AdbAppsActivity).apply {
                    setTextColor(getColor(R.color.text_primary)); textSize = 15f; meta.addView(this)
                }
                val sub = if (meta.childCount > 1) meta.getChildAt(1) as TextView else TextView(this@AdbAppsActivity).apply {
                    setTextColor(getColor(R.color.text_secondary)); textSize = 12f
                    setPadding(0, (2 * resources.displayMetrics.density).toInt(), 0, 0); meta.addView(this)
                }
                val (label, iconB64) = details[app.id] ?: (app.id to null)
                title.text = label
                sub.text = if (app.disabled) "${app.id} · ${getString(R.string.adb_disabled)}" else app.id
                val bmp = iconB64?.let {
                    runCatching {
                        decodeIcon(it)
                    }.getOrNull()
                }
                icon.setImageBitmap(bmp)
                if (bmp == null) icon.setImageResource(R.drawable.ic_apps)
                return row
            }
        }
        list.adapter = adp
        list.setOnItemClickListener { _, _, position, _ ->
            val app = rows[position]
            request({ AdbTool.details(it, app) }) { show(app, it) }
        }
    }

    private fun <T> request(work: (DirectAdb) -> T, done: (T) -> Unit) {
        if (busy) return
        busy = true
        if (pendingList) {
            // 列表首次加载：显示进度条而非状态文字
            loading.visibility = View.VISIBLE
            pendingList = false
        } else {
            status.setText(R.string.tb_working)
        }
        val ip = session.ip
        Thread {
            val result = runCatching { DirectAdb(ip).use { work(it) } }
            onUi(this) {
                busy = false
                loading.visibility = View.GONE
                status.text = ""
                result.onSuccess(done).onFailure {
                    status.setText(if (it is IllegalArgumentException) R.string.adb_size_error else R.string.adb_error)
                }
            }
        }.start()
    }

    private fun decodeIcon(encoded: String): android.graphics.Bitmap? {
        val bytes = Base64.decode(encoded, Base64.NO_WRAP)
        return BitmapFactory.decodeByteArray(bytes, 0, bytes.size)
    }

    internal fun recovered() { load() }

    private fun load() {
        if (busy) return
        pendingList = true
        request({ AdbTool.packages(it) }) {
            apps = it
            render()
            fetchDetails()
        }
    }

    /** 尝试从投影仪助手取名称与图标（不阻塞列表；无 PIN 或助手不在线时静默退回包名显示）。 */
    private fun fetchDetails() {
        val pin = AppPrefs(this).agentClientPin
        if (pin.isBlank()) return
        Thread {
            val result = runCatching { session.client(pin).get("/apps", 15000) }
            val map = result.getOrNull()?.takeIf { it.ok }?.json()?.optJSONArray("apps")?.let { arr ->
                buildMap {
                    for (i in 0 until arr.length()) {
                        val o = arr.optJSONObject(i) ?: continue
                        val id = o.optString("id")
                        if (id.isNotEmpty()) put(id, o.optString("label", id) to (o.optString("icon").takeIf { it.isNotEmpty() }))
                    }
                }
            } ?: emptyMap()
            onUi(this) {
                details = map
                render()
            }
        }.apply { isDaemon = true }.start()
    }

    private fun show(app: AdbTool.App, report: String) {
        val density = resources.displayMetrics.density
        val box = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        val fields = report.lines().map { it.trim() }
        val labels = mapOf("versionName" to R.string.adb_version, "firstInstallTime" to R.string.adb_first,
            "lastUpdateTime" to R.string.adb_updated)
        val size = fields.filter { it.startsWith("bytes=") }.sumOf { it.substringAfter('=').toLongOrNull() ?: 0L }
        val (label, iconB64) = details[app.id] ?: (app.id to null)

        // 头部：应用图标 + 名称
        val header = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = android.view.Gravity.CENTER_VERTICAL
            setPadding((18 * density).toInt(), (16 * density).toInt(), (18 * density).toInt(), (6 * density).toInt())
        }
        val headerIcon = ImageView(this).apply {
            layoutParams = LinearLayout.LayoutParams((44 * density).toInt(), (44 * density).toInt())
            importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO
            clipToOutline = true
            outlineProvider = android.view.ViewOutlineProvider.BACKGROUND
            setBackgroundResource(R.drawable.bg_icon_circle)
            setPadding((6 * density).toInt(), (6 * density).toInt(), (6 * density).toInt(), (6 * density).toInt())
        }
        val bmp = iconB64?.let {
            runCatching { decodeIcon(it) }.getOrNull()
        }
        headerIcon.setImageBitmap(bmp)
        if (bmp == null) headerIcon.setImageResource(R.drawable.ic_apps)
        header.addView(headerIcon)
        header.addView(LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f).apply {
                marginStart = (14 * density).toInt()
            }
            addView(TextView(this@AdbAppsActivity).apply {
                text = label; setTextColor(getColor(R.color.text_primary))
                textSize = 17f; typeface = android.graphics.Typeface.DEFAULT_BOLD
                maxLines = 1; ellipsize = android.text.TextUtils.TruncateAt.END
            })
            addView(TextView(this@AdbAppsActivity).apply {
                text = app.id; setTextColor(getColor(R.color.text_secondary)); textSize = 12f
                maxLines = 1; ellipsize = android.text.TextUtils.TruncateAt.END
                setPadding(0, (2 * density).toInt(), 0, 0)
            })
        })
        box.addView(header)

        // 信息行
        fun infoRow(title: String, value: String) {
            if (value.isEmpty()) return
            val row = LinearLayout(this).apply {
                gravity = android.view.Gravity.CENTER_VERTICAL
                setPadding((18 * density).toInt(), (7 * density).toInt(), (18 * density).toInt(), (7 * density).toInt())
            }
            row.addView(TextView(this).apply {
                text = title; setTextColor(getColor(R.color.text_secondary)); textSize = 13f
                layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
            })
            row.addView(TextView(this).apply {
                text = value; setTextColor(getColor(R.color.text_primary)); textSize = 13f
                layoutParams = LinearLayout.LayoutParams(0, -2, 2f)
                gravity = android.view.Gravity.END
                setTextIsSelectable(true)
            })
            box.addView(row)
        }
        if (label != app.id) infoRow(getString(R.string.adb_name), label)
        infoRow(getString(R.string.adb_package), app.id)
        for ((key, l) in labels) {
            infoRow(getString(l), fields.firstOrNull { it.startsWith("$key=") }?.substringAfter('=') ?: "—")
        }
        infoRow(getString(R.string.adb_size), if (size > 0) Formatter.formatFileSize(this, size) else "—")
        if (app.protected) {
            box.addView(TextView(this).apply {
                text = getString(R.string.adb_protected)
                setTextColor(getColor(R.color.text_tertiary)); textSize = 12f
                setPadding((18 * density).toInt(), (8 * density).toInt(), (18 * density).toInt(), (4 * density).toInt())
            })
        }

        val dialog = MaterialAlertDialogBuilder(this).setTitle(R.string.adb_apps)
            .setView(ScrollView(this).apply { addView(box) }).setNegativeButton(R.string.about_done, null).create()
        fun button(label: Int, action: AdbTool.Action) {
            box.addView(com.google.android.material.button.MaterialButton(this).apply {
                isAllCaps = false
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
        MaterialAlertDialogBuilder(this).setTitle(label).setMessage(message).setNegativeButton(R.string.dialog_cancel, null)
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

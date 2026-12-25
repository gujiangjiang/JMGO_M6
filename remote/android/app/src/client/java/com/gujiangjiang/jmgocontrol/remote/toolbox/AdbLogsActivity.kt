package com.gujiangjiang.jmgocontrol.remote.toolbox

import android.os.Bundle
import android.view.View
import android.widget.*
import androidx.activity.result.contract.ActivityResultContracts
import com.gujiangjiang.jmgocontrol.R
import com.gujiangjiang.jmgocontrol.remote.adb.AdbTool
import com.gujiangjiang.jmgocontrol.remote.adb.DirectAdb
import com.gujiangjiang.jmgocontrol.threading.onUi
import java.io.ByteArrayOutputStream
import java.util.ArrayDeque

class AdbLogsActivity : ToolPage() {
    override val heading = R.string.adb_logs
    private val lines = ArrayDeque<String>()
    private lateinit var output: TextView
    private lateinit var logScroll: ScrollView
    private lateinit var toggle: Button
    private lateinit var buffer: Spinner
    private lateinit var level: Spinner
    @Volatile private var current: DirectAdb? = null
    private val redraw = Runnable { render() }
    private var snapshot = ""
    private val export = registerForActivityResult(ActivityResultContracts.CreateDocument("text/plain")) { uri ->
        val text = snapshot
        snapshot = ""
        if (uri != null && text.isNotEmpty()) Thread {
            val saved = runCatching {
                checkNotNull(contentResolver.openOutputStream(uri)).bufferedWriter().use { it.write(text) }
            }.isSuccess
            onUi(this) { status.setText(if (saved) R.string.adb_done else R.string.set_error) }
        }.start()
    }

    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        val controls = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = android.view.Gravity.CENTER_VERTICAL
        }
        buffer = controls.choice(AdbTool.buffers, R.string.adb_buffer)
        level = controls.choice(AdbTool.levels, R.string.adb_priority)
        level.setSelection(2)
        toggle = pill(R.string.adb_logs_start) { if (current == null) start() else stop() }
        controls.addView(toggle, 0)
        page.addView(controls)
        val actions = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = android.view.Gravity.CENTER_VERTICAL
            setPadding(0, (8 * resources.displayMetrics.density).toInt(), 0, 0)
        }
        actions.addView(pill(R.string.adb_erase) { synchronized(lines) { lines.clear() }; render() })
        actions.addView(pill(R.string.adb_export) {
            snapshot = output.text.toString()
            if (snapshot.isNotEmpty()) runCatching { export.launch("jmgo-log.txt") }
                .onFailure { snapshot = ""; status.setText(R.string.tb_pick_fail) }
        })
        for (index in 0 until actions.childCount) {
            actions.getChildAt(index).layoutParams = LinearLayout.LayoutParams(0, -2, 1f).apply {
                if (index > 0) marginStart = (8 * resources.displayMetrics.density).toInt()
            }
        }
        page.addView(actions)
        output = TextView(this).apply {
            setTextIsSelectable(true); textSize = 12f; typeface = android.graphics.Typeface.MONOSPACE
            setTextColor(getColor(R.color.text_primary)); isSaveEnabled = false
        }
        logScroll = ScrollView(this)
        logScroll.addView(output)
        page.addView(logScroll, LinearLayout.LayoutParams(-1, 0, 1f))
        status.setText(R.string.adb_logs_notice)
        val restart = object : AdapterView.OnItemSelectedListener {
            override fun onItemSelected(parent: AdapterView<*>?, v: View?, index: Int, id: Long) {
                if (current != null) { stop(); start() }
            }
            override fun onNothingSelected(parent: AdapterView<*>?) {}
        }
        buffer.onItemSelectedListener = restart
        level.onItemSelectedListener = restart
    }

    override fun render() {
        if (!::output.isInitialized) return
        page.removeCallbacks(redraw)
        val follow = current != null && logScroll.isNearBottom()
        output.text = synchronized(lines) { lines.filter { it.contains(filter, true) }.joinToString("\n") }
        // 仅在用户位于底部附近时跟随新日志，避免上滑查看历史被拽回底部。
        if (follow) logScroll.post { logScroll.fullScroll(View.FOCUS_DOWN) }
        if (current != null) page.postDelayed(redraw, 350)
    }

    /** 是否接近底部（容忍一屏高度，避免逐条跳动）。 */
    private fun ScrollView.isNearBottom(): Boolean {
        val child = getChildAt(0) ?: return true
        return scrollY + height >= child.height - height / 2
    }

    private fun start() {
        val adb = DirectAdb(session.ip)
        val operation = AdbTool.logs(buffer.selectedItem.toString(), level.selectedItem.toString())
        val stream = ArrayDeque<String>()
        current = adb
        synchronized(lines) { lines.clear() }
        toggle.setText(R.string.adb_logs_stop)
        status.setText(R.string.adb_logs_notice)
        render()
        Thread {
            val partial = ByteArrayOutputStream()
            runCatching {
                adb.use {
                    adb.tool(operation) { data ->
                        for (byte in data) {
                            if (byte.toInt() == 10) {
                                stream.addLast(partial.toString("UTF-8")); partial.reset()
                            } else if (partial.size() < 4096) partial.write(byte.toInt())
                        }
                        synchronized(lines) {
                            if (current === adb) {
                                lines.addAll(stream)
                                while (lines.size > 400) lines.removeFirst()
                            }
                        }
                        stream.clear()
                    }
                }
            }
            onUi(this) { if (current === adb) { stop(); status.setText(R.string.adb_error) } }
        }.start()
    }

    private fun stop() {
        val previous = current
        current = null
        previous?.close()
        toggle.setText(R.string.adb_logs_start)
        render()
    }

    override fun onStop() { stop(); super.onStop() }
}

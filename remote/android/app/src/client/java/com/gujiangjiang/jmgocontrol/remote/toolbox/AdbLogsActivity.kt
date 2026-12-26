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
    private var live = true
    private var selection = ""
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
        toggle = pill(R.string.adb_logs_start) {
            live = current == null
            if (live) start() else stop()
        }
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
            textSize = 12f; typeface = android.graphics.Typeface.MONOSPACE
            setTextColor(getColor(R.color.text_primary)); isSaveEnabled = false
        }
        logScroll = object : ScrollView(this) {
            override fun onTouchEvent(event: android.view.MotionEvent): Boolean =
                if (current != null) true else super.onTouchEvent(event)

            override fun fling(velocityY: Int) {
                if (current == null) super.fling(velocityY)
            }

            override fun onLayout(changed: Boolean, l: Int, t: Int, r: Int, b: Int) {
                super.onLayout(changed, l, t, r, b)
                // 排版完成、绘制之前定位，避免 fullScroll 触发焦点滚动和动画。
                if (current != null) scrollTo(0, (output.bottom - height).coerceAtLeast(0))
            }
        }
        logScroll.addView(output)
        page.addView(logScroll, LinearLayout.LayoutParams(-1, 0, 1f))
        status.setText(R.string.adb_logs_notice)
        val restart = object : AdapterView.OnItemSelectedListener {
            override fun onItemSelected(parent: AdapterView<*>?, v: View?, index: Int, id: Long) {
                if (current != null && selection != selected()) { stop(); start() }
            }
            override fun onNothingSelected(parent: AdapterView<*>?) {}
        }
        buffer.onItemSelectedListener = restart
        level.onItemSelectedListener = restart
    }

    override fun render() {
        if (!::output.isInitialized) return
        page.removeCallbacks(redraw)
        val text = synchronized(lines) { lines.filter { it.contains(filter, true) }.joinToString("\n") }
        if (!text.contentEquals(output.text)) {
            output.text = text
            logScroll.requestLayout()
        }
        if (current != null) page.postDelayed(redraw, 350)
    }

    private fun selected() = "${buffer.selectedItem}:${level.selectedItem}"

    private fun start() {
        selection = selected()
        output.setTextIsSelectable(false)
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
        output.setTextIsSelectable(true)
        toggle.setText(R.string.adb_logs_start)
        render()
    }

    internal fun recovered() { if (live) { stop(); start() } }
    override fun onStart() { super.onStart(); if (live && current == null) start() }
    override fun onStop() { stop(); super.onStop() }
}

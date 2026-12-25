package com.gujiangjiang.jmgocontrol.settings

import android.content.Context
import android.content.Intent
import android.media.AudioManager
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.text.InputType
import android.view.LayoutInflater
import android.view.KeyEvent
import com.gujiangjiang.jmgocontrol.settings.system.failed
import android.view.View
import android.widget.EditText
import android.widget.LinearLayout
import android.widget.SeekBar
import android.widget.TextView
import android.widget.Toast
import com.google.android.material.dialog.MaterialAlertDialogBuilder
import com.gujiangjiang.jmgocontrol.R
import com.gujiangjiang.jmgocontrol.core.AppPrefs
import com.gujiangjiang.jmgocontrol.core.BaseActivity
import com.gujiangjiang.jmgocontrol.databinding.ActivityLocalSettingsBinding
import com.gujiangjiang.jmgocontrol.databinding.ItemSettingBinding
import com.gujiangjiang.jmgocontrol.holatek.HolatekApi
import com.gujiangjiang.jmgocontrol.holatek.HolatekCmd
import com.gujiangjiang.jmgocontrol.settings.spec.Kind
import com.gujiangjiang.jmgocontrol.settings.spec.SettingSpec
import com.gujiangjiang.jmgocontrol.settings.spec.SettingsPages

class LocalSettingsActivity : BaseActivity() {

    private lateinit var b: ActivityLocalSettingsBinding
    private lateinit var prefs: AppPrefs
    private var api: HolatekApi? = null
    private lateinit var audio: AudioManager
    private val handler = Handler(Looper.getMainLooper())

    private var undo: (() -> Unit)? = null

    private var specs: List<SettingSpec> = emptyList()
    private val rowMap = HashMap<String, ItemSettingBinding>()
    private val sliderListeners = HashMap<String, SeekBar.OnSeekBarChangeListener>()
    private var editingVolume = false
    // 部分固件不发送音量变化通知。前台只读媒体流，避免轮询投影设置服务。
    private val syncAudio = object : Runnable {
        override fun run() {
            for (spec in specs) {
                if (!spec.isAudioMute && !spec.isAudioVolume) continue
                if (spec.isAudioVolume && editingVolume) continue
                val row = rowMap[spec.id] ?: continue
                val value = readInt(spec) ?: continue
                val label = spec.options.firstOrNull { it.value == value }?.label ?: value.toString()
                if (row.value.text.toString() != label || (spec.isAudioVolume &&
                    (row.slider.progress != value || row.slider.max != audio.getStreamMaxVolume(AudioManager.STREAM_MUSIC)))) {
                    refreshRow(spec)
                }
            }
            handler.postDelayed(this, 250)
        }
    }

    private val page: String
        get() = intent.getStringExtra(EXTRA_PAGE) ?: PAGE_GENERAL

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        b = ActivityLocalSettingsBinding.inflate(layoutInflater)
        setContentView(b.root)

        prefs = AppPrefs(this)
        api = HolatekApi.create(this)
        audio = getSystemService(Context.AUDIO_SERVICE) as AudioManager

        if (api == null && page != PAGE_GENERAL) {
            showUnsupportedDevice(this) { finish() }
            return
        }
        b.title.text = when (page) {
            "image" -> getString(R.string.panel_image)
            "signal" -> getString(R.string.panel_signal)
            PAGE_ADVANCED -> getString(R.string.entry_advanced)
            PAGE_LAB -> getString(R.string.entry_lab)
            else -> getString(R.string.entry_general)
        }
        if (api == null && page == PAGE_GENERAL) b.title.setText(R.string.manager_audio)
        build()
        if (savedInstanceState == null && page in SettingsPages.shortcuts) {
            val target = intent.getStringExtra(EXTRA_FOCUS)
            val spec = specs.firstOrNull { it.id == target } ?: return
            val row = rowMap.getValue(spec.id)
            row.root.post {
                if (!isFinishing && !isDestroyed) {
                    val view = if (spec.kind == Kind.SLIDER) row.slider else row.root
                    view.requestFocusFromTouch()
                    if (intent.hasExtra(EXTRA_PROPOSED)) {
                        confirmProposal(spec, intent.getIntExtra(EXTRA_PROPOSED, Int.MIN_VALUE))
                    } else if (spec.kind == Kind.LIST) onRowClick(spec)
                }
            }
        }
    }

    private fun confirmProposal(spec: SettingSpec, value: Int) {
        val allowed = SettingsPages.displayChoices[spec.id] ?: return
        val old = readInt(spec) ?: return failed()
        if (!HolatekApi.supportsM6Modes || old !in allowed || value !in allowed) return failed()
        if (spec.kind == Kind.SLIDER) {
            val (min, max) = sliderRange(spec)
            if (min >= max || value !in min..max || old !in min..max) return failed()
        }
        fun label(v: Int) = spec.options.firstOrNull { it.value == v }?.label ?: v.toString()
        MaterialAlertDialogBuilder(this).setTitle(rowMap.getValue(spec.id).title.text)
            .setMessage("${label(old)} → ${label(value)}")
            .setNegativeButton(R.string.dialog_cancel, null)
            .setPositiveButton(R.string.dialog_ok) { _, _ ->
                if (readInt(spec) != old) failed()
                else if (spec.kind == Kind.SLIDER) applySliderValue(spec, value) else applyValue(spec, value)
            }.show()
    }

    override fun onResume() {
        super.onResume()
        refreshAll()
        if (specs.any { it.isAudioVolume }) {
            volumeControlStream = AudioManager.STREAM_MUSIC
            handler.postDelayed(syncAudio, 250)
        }
    }

    override fun onPause() {
        handler.removeCallbacks(syncAudio)
        editingVolume = false
        super.onPause()
    }

    private fun build() {
        specs = when (page) {
            in SettingsPages.shortcuts -> SettingsPages.shortcut(page)
            PAGE_ADVANCED -> SettingsPages.advanced()
            PAGE_LAB -> SettingsPages.lab()
            else -> SettingsPages.general()
        }.filter { spec ->
            (api != null || spec.isAudioVolume || spec.isAudioMute) &&
                !(HolatekApi.isM6 && spec.id == "focus_auto")
        }.map { spec ->
            when {
                spec.isAudioVolume -> spec.copy(title = getString(R.string.manager_volume), subtitle = null)
                spec.isAudioMute -> spec.copy(title = getString(R.string.manager_mute), options = listOf(
                    com.gujiangjiang.jmgocontrol.settings.spec.Opt(getString(R.string.off), 0),
                    com.gujiangjiang.jmgocontrol.settings.spec.Opt(getString(R.string.on), 1)))
                HolatekApi.isM6 && spec.id == "auto_adjust" -> spec.copy(title = getString(R.string.auto_geometry))
                HolatekApi.isM6 && spec.id in listOf("input_source", "boot_source") -> spec.copy(
                    options = spec.options.filter { it.value in listOf(0, 4, 5) }.map {
                        if (it.value == 0) it.copy(label = getString(R.string.manager_local)) else it
                    })
                spec.id != "luminance" || HolatekApi.supportsM6Modes -> spec
                HolatekApi.isM6 -> spec.copy(kind = Kind.INFO, options = emptyList(), subtitle = null)
                else -> spec.copy(kind = Kind.SLIDER, options = emptyList(), subtitle = null, risky = false)
            }
        }
        if (page in SettingsPages.shortcuts) {
            specs.forEach { spec ->
                if (spec.id == "contrast") b.container.section(R.string.group_picture)
                if (spec.id == "aspect") b.container.section(R.string.group_geometry)
                addSetting(spec.copy(title = when (spec.id) {
                    "aspect" -> getString(R.string.panel_aspect)
                    "trap_auto" -> getString(R.string.panel_auto)
                    "trap_hand" -> getString(R.string.panel_manual)
                    "input_source" -> getString(R.string.panel_current)
                    "boot_source" -> getString(R.string.m6_source)
                    "luminance" -> getString(R.string.tb_brightness)
                    "digital_zoom" -> getString(R.string.panel_zoom)
                    "proj_mode" -> getString(R.string.panel_projection)
                    else -> spec.title
                }))
            }
            return
        }
        val groups = specs.groupBy { spec ->
            when (spec.id) {
                "luminance", "contrast", "video_mode" -> R.string.group_picture
                "trap_auto", "proj_mode", "focus_auto", "auto_adjust", "digital_zoom", "trap_hand", "aspect" -> R.string.group_geometry
                "volume", "mute", "sound_mode", "spdif", "sound_out", "bt_mode" -> R.string.group_audio
                "input_source", "timer_shutdown", "boot_source", "low_power" -> R.string.group_source
                "rgb", "calibration" -> R.string.group_calibration
                "restore", "shutdown", "factory" -> R.string.group_danger
                else -> R.string.group_status
            }
        }
        val order = listOf(R.string.group_picture, R.string.group_geometry, R.string.group_audio,
            R.string.group_source, R.string.group_status, R.string.group_calibration, R.string.group_danger)
        for (label in order) {
            val items = groups[label] ?: continue
            b.container.section(label)
            items.forEach { addSetting(it) }
        }
    }

    private fun addSetting(spec: SettingSpec) {
        val inflater = LayoutInflater.from(this)
        val row = ItemSettingBinding.inflate(inflater, b.container, false)
        row.title.text = spec.title
        if (spec.subtitle.isNullOrEmpty()) {
            row.subtitle.visibility = View.GONE
        } else {
            row.subtitle.visibility = View.VISIBLE
            row.subtitle.text = spec.subtitle
        }
        when (spec.kind) {
            Kind.SLIDER -> {
                row.root.isClickable = false
                row.root.isFocusable = false
                row.slider.isFocusable = true
                row.slider.contentDescription = spec.title
                row.slider.visibility = View.VISIBLE
                setUpSlider(spec, row)
            }
            Kind.INFO -> {
                row.slider.visibility = View.GONE
                row.root.isClickable = false
                row.root.isFocusable = false
            }
            else -> {
                row.slider.visibility = View.GONE
                row.root.setOnClickListener { onRowClick(spec) }
            }
        }
        b.container.addView(row.root)
        rowMap[spec.id] = row
    }

    // ---------- 读取 ----------

    private fun readInt(spec: SettingSpec): Int? = when {
        spec.isAudioVolume -> audio.getStreamVolume(AudioManager.STREAM_MUSIC)
        spec.isAudioMute -> if (audio.isStreamMute(AudioManager.STREAM_MUSIC)) 1 else 0
        else -> api?.get(spec.service, spec.cmd)
    }

    private fun sliderRange(spec: SettingSpec): Pair<Int, Int> {
        if (spec.isAudioVolume) {
            return 0 to audio.getStreamMaxVolume(AudioManager.STREAM_MUSIC)
        }
        if (spec.id == "luminance") {
            val max = api?.max(spec.cmd)?.takeIf { it > 0 } ?: spec.max
            val floor = prefs.brightnessFloor.coerceIn(0, max)
            return floor to max.coerceAtLeast(floor + 1)
        }
        if (spec.id == "digital_zoom" || spec.id == "trap_hand") {
            val low = api?.min(spec.cmd)
            val high = api?.max(spec.cmd)
            if (low == null || high == null || high.toLong() - low !in 1L..Int.MAX_VALUE.toLong()) return 0 to 0
            return low to high
        }
        val mn = api?.min(spec.cmd) ?: spec.min
        var mx = api?.max(spec.cmd) ?: spec.max
        if (mx <= mn) mx = mn + 1
        return mn to mx
    }

    private fun refreshAll() {
        for (spec in specs) refreshRow(spec)
    }

    private fun refreshRow(spec: SettingSpec) {
        val row = rowMap[spec.id] ?: return
        val display: String = when {
            spec.kind == Kind.ACTION || spec.kind == Kind.RGB -> ""
            spec.isStringInfo -> api?.getString(spec.service, spec.cmd) ?: "--"
            else -> {
                val cur = readInt(spec)
                if (cur == null) "--"
                else spec.options.firstOrNull { it.value == cur }?.label ?: cur.toString()
            }
        }
        row.value.text = display

        if (spec.kind == Kind.SLIDER) {
            val (mn, mx) = sliderRange(spec)
            val actual = readInt(spec)
            row.slider.isEnabled = actual != null && mx > mn && actual in mn..mx && (!spec.isAudioVolume || !audio.isVolumeFixed)
            val v = actual ?: mn
            row.slider.max = (mx - mn).coerceAtLeast(1)
            val listener = sliderListeners[spec.id]
            row.slider.setOnSeekBarChangeListener(null)
            row.slider.progress = (v - mn).coerceIn(0, row.slider.max)
            if (listener != null) row.slider.setOnSeekBarChangeListener(listener)
        }
    }

    // ---------- 应用 ----------

    private fun setUpSlider(spec: SettingSpec, row: ItemSettingBinding) {
        val (mn, mx) = sliderRange(spec)
        row.slider.max = (mx - mn).coerceAtLeast(1)
        var dragging = false
        var keyActive = false
        row.slider.setOnFocusChangeListener { _, focused ->
            if (!focused && keyActive) {
                keyActive = false
                if (spec.isAudioVolume) editingVolume = dragging
                refreshRow(spec)
            }
        }
        row.slider.setOnKeyListener { _, key, event ->
            if (key == KeyEvent.KEYCODE_DPAD_LEFT || key == KeyEvent.KEYCODE_DPAD_RIGHT) {
                if (event.action == KeyEvent.ACTION_DOWN) {
                    keyActive = true
                    if (spec.isAudioVolume) editingVolume = true
                }
                if (event.action == KeyEvent.ACTION_UP && keyActive) {
                    keyActive = false
                    if (spec.isAudioVolume) editingVolume = dragging
                    val value = mn + row.slider.progress
                    if (value != readInt(spec)) applySliderValue(spec, value)
                }
            }
            false
        }
        val listener = object : SeekBar.OnSeekBarChangeListener {
            override fun onProgressChanged(seekBar: SeekBar?, progress: Int, fromUser: Boolean) {
                if (!fromUser) return
                row.value.text = (mn + progress).toString()
                if (!dragging && !keyActive) applySliderValue(spec, mn + progress)
            }

            override fun onStartTrackingTouch(seekBar: SeekBar?) {
                dragging = true
                if (spec.isAudioVolume) editingVolume = true
            }

            override fun onStopTrackingTouch(seekBar: SeekBar?) {
                dragging = false
                if (spec.isAudioVolume) editingVolume = keyActive
                applySliderValue(spec, mn + (seekBar?.progress ?: 0))
            }
        }
        sliderListeners[spec.id] = listener
        row.slider.setOnSeekBarChangeListener(listener)
    }

    private fun applySliderValue(spec: SettingSpec, value: Int) {
        if (spec.isAudioVolume) {
            runCatching { audio.setStreamVolume(AudioManager.STREAM_MUSIC, value, 0) }.onFailure { failed() }
            refreshRow(spec)
            return
        }
        var v = value
        if (spec.id == "luminance") {
            val floor = prefs.brightnessFloor
            if (v < floor) {
                v = floor
                Toast.makeText(this, getString(R.string.bri_floor_toast, floor), Toast.LENGTH_SHORT)
                    .show()
            }
            if (v <= 0) v = 1
        }
        if (spec.risky) {
            applyWithRevert(spec, v)
        } else {
            if (api?.set(spec.service, spec.cmd, v) == null) failed()
            refreshRow(spec)
        }
    }

    private fun applyValue(spec: SettingSpec, value: Int) {
        if (spec.isAudioMute) {
            runCatching {
                audio.adjustStreamVolume(AudioManager.STREAM_MUSIC,
                    if (value == 1) AudioManager.ADJUST_MUTE else AudioManager.ADJUST_UNMUTE, 0)
            }.onFailure { failed() }
            refreshRow(spec)
            return
        }
        if (spec.risky) {
            applyWithRevert(spec, value)
        } else {
            if (api?.set(spec.service, spec.cmd, value) == null) failed()
            refreshRow(spec)
        }
    }

    /** 风险设置：应用后弹倒计时确认，超时自动恢复原值 */
    private fun applyWithRevert(spec: SettingSpec, newValue: Int) {
        val old = api?.get(spec.service, spec.cmd)
        if (old == null || undo != null || (spec.options.isNotEmpty() && spec.options.none { it.value == old })) {
            failed()
            refreshRow(spec)
            return
        }
        if (old == newValue) return
        fun restore() {
            val ok = api?.set(spec.service, spec.cmd, old) != null && api?.get(spec.service, spec.cmd) == old
            Toast.makeText(this, if (ok) R.string.cd_reverted else R.string.m6_failed, Toast.LENGTH_LONG).show()
        }
        if (api?.set(spec.service, spec.cmd, newValue) == null) {
            failed()
            refreshRow(spec)
            return
        }
        if (spec.id == "luminance" && api?.get(spec.service, spec.cmd) != newValue) {
            restore()
            refreshRow(spec)
            return
        }
        var remain = REVERT_SECONDS
        val dialog = MaterialAlertDialogBuilder(this)
            .setTitle(getString(R.string.cd_title, spec.title))
            .setMessage(getString(R.string.cd_msg, remain))
            .setCancelable(false)
            .setPositiveButton(R.string.cd_keep) { _, _ -> undo = null }
            .setNegativeButton(R.string.revert_now, null)
            .create()
        val timer = object : Runnable {
            override fun run() {
                if (!dialog.isShowing) return
                if (--remain <= 0) dialog.dismiss() else {
                    dialog.setMessage(getString(R.string.cd_msg, remain))
                    handler.postDelayed(this, 1000)
                }
            }
        }
        undo = {
            undo = null
            restore()
            dialog.dismiss()
        }
        dialog.setOnDismissListener {
            handler.removeCallbacks(timer)
            undo?.invoke()
            if (!isDestroyed) refreshRow(spec)
        }
        dialog.show()
        handler.postDelayed(timer, 1000)
    }

    override fun onStop() {
        undo?.invoke()
        super.onStop()
    }

    // ---------- 交互 ----------

    private fun onRowClick(spec: SettingSpec) {
        when (spec.kind) {
            Kind.LIST -> withLabConfirm(spec) { showListDialog(spec) }
            Kind.SWITCH -> withLabConfirm(spec) {
                val cur = readInt(spec) ?: return@withLabConfirm failed()
                val on = spec.options.firstOrNull { it.value != 0 }?.value ?: 1
                val off = spec.options.firstOrNull { it.value == 0 }?.value ?: 0
                applyValue(spec, if (cur == 0) on else off)
            }
            Kind.ACTION -> withLabConfirm(spec) { runAction(spec) }
            Kind.RGB -> withLabConfirm(spec) { showRgbDialog(spec) }
            else -> {}
        }
    }

    private fun withLabConfirm(spec: SettingSpec, block: () -> Unit) {
        if (!spec.doubleConfirm) {
            block()
            return
        }
        MaterialAlertDialogBuilder(this)
            .setTitle(R.string.lab_warn_title)
            .setMessage(getString(R.string.lab_warn_msg, spec.title))
            .setPositiveButton(R.string.dialog_ok) { _, _ -> block() }
            .setNegativeButton(R.string.dialog_cancel, null)
            .show()
    }

    private fun showListDialog(spec: SettingSpec) {
        val labels = spec.options.map { it.label }.toTypedArray()
        val cur = readInt(spec)
        val checked = spec.options.indexOfFirst { it.value == cur }
        MaterialAlertDialogBuilder(this)
            .setTitle(spec.title)
            .setSingleChoiceItems(labels, checked) { d, which ->
                d.dismiss()
                applyValue(spec, spec.options[which].value)
            }
            .setNegativeButton(R.string.dialog_cancel, null)
            .show()
    }

    private fun runAction(spec: SettingSpec) {
        val action = spec.broadcastAction
        if (action != null) {
            try {
                sendBroadcast(Intent(action))
                Toast.makeText(this, R.string.action_done, Toast.LENGTH_SHORT).show()
            } catch (t: Throwable) {
                failed()
            }
            return
        }
        val wv = spec.writeValue
        if (wv != null) {
            if (api?.set(spec.service, spec.cmd, wv) == null) failed()
            else Toast.makeText(this, R.string.action_done, Toast.LENGTH_SHORT).show()
            refreshAll()
        }
    }

    private fun showRgbDialog(spec: SettingSpec) {
        val maxR = api?.max(HolatekCmd.COLOR_RGB)?.takeIf { it > 0 } ?: 100
        val maxG = api?.max(HolatekCmd.COLOR_G)?.takeIf { it > 0 } ?: maxR
        val maxB = api?.max(HolatekCmd.COLOR_B)?.takeIf { it > 0 } ?: maxR
        val cur = api?.getArray(HolatekCmd.SVC_DLP, HolatekCmd.COLOR_RGB)?.takeIf { it.size >= 3 } ?: return failed()

        val pad = (16 * resources.displayMetrics.density).toInt()
        val box = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(pad, pad / 2, pad, 0)
        }
        val etR = rgbField(box, "R (0-$maxR)", cur.getOrElse(0) { 0 })
        val etG = rgbField(box, "G (0-$maxG)", cur.getOrElse(1) { 0 })
        val etB = rgbField(box, "B (0-$maxB)", cur.getOrElse(2) { 0 })

        val dialog = MaterialAlertDialogBuilder(this)
            .setTitle(spec.title)
            .setView(android.widget.ScrollView(this).apply { addView(box) })
            .setPositiveButton(R.string.dialog_ok, null)
            .setNegativeButton(R.string.dialog_cancel, null)
            .show()
        dialog.getButton(android.content.DialogInterface.BUTTON_POSITIVE).setOnClickListener {
            val values = listOf(etR to maxR, etG to maxG, etB to maxB).map { (field, max) ->
                val value = field.text.toString().toIntOrNull()
                if (value == null || value !in 0..max) {
                    field.error = getString(R.string.rgb_range, max)
                    field.requestFocus()
                    return@setOnClickListener
                }
                value
            }.toIntArray()
            if (api?.setArray(HolatekCmd.SVC_DLP, HolatekCmd.COLOR_RGB, values) == null) failed()
            else dialog.dismiss()
        }
    }

    private fun rgbField(parent: LinearLayout, hint: String, value: Int): EditText {
        parent.addView(TextView(this).apply { text = hint })
        val et = EditText(this).apply {
            inputType = InputType.TYPE_CLASS_NUMBER
            this.hint = hint
            setText(value.toString())
        }
        parent.addView(et)
        return et
    }

    companion object {
        const val EXTRA_PAGE = "page"
        const val PAGE_GENERAL = "general"
        const val EXTRA_FOCUS = "focusSetting"
        const val EXTRA_PROPOSED = "proposedValue"
        const val PAGE_ADVANCED = "advanced"
        private const val PAGE_LAB = "lab"

        internal fun labIntent(context: Context) = Intent(context, LocalSettingsActivity::class.java)
            .putExtra(EXTRA_PAGE, PAGE_LAB)

        internal fun showUnsupportedDevice(context: Context, onDismiss: () -> Unit = {}) {
            MaterialAlertDialogBuilder(context)
                .setTitle(R.string.entry_advanced)
                .setMessage(R.string.holatek_required)
                .setPositiveButton(R.string.dialog_ok, null)
                .setOnDismissListener { onDismiss() }
                .show()
        }
        private const val REVERT_SECONDS = 15
    }
}

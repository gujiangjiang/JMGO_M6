package com.gujiangjiang.jmgocontrol.remote.pad

import androidx.core.widget.doAfterTextChanged
import com.google.android.material.dialog.MaterialAlertDialogBuilder
import com.google.android.material.tabs.TabLayout
import android.content.Intent
import android.app.PictureInPictureParams
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.net.Uri
import android.os.Build
import android.util.Rational
import android.widget.PopupMenu
import android.widget.TextView
import androidx.activity.result.contract.ActivityResultContracts
import com.gujiangjiang.jmgocontrol.home.MainActivity
import com.gujiangjiang.jmgocontrol.remote.connect.RemoteConnectActivity
import com.gujiangjiang.jmgocontrol.remote.status.StatusActivity
import com.gujiangjiang.jmgocontrol.remote.toolbox.RemoteToolboxActivity
import com.gujiangjiang.jmgocontrol.remote.toolbox.AdvancedSettingsActivity
import com.gujiangjiang.jmgocontrol.settings.appsettings.AppSettingsActivity
import android.os.Bundle
import android.view.LayoutInflater
import android.view.MotionEvent
import android.view.HapticFeedbackConstants
import android.view.View
import android.widget.EditText
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.Toast
import androidx.appcompat.app.AlertDialog
import com.gujiangjiang.jmgocontrol.R
import com.gujiangjiang.jmgocontrol.BuildConfig
import com.gujiangjiang.jmgocontrol.core.AppPrefs
import com.gujiangjiang.jmgocontrol.core.BaseActivity
import com.gujiangjiang.jmgocontrol.databinding.ActivityRemotePadBinding
import com.gujiangjiang.jmgocontrol.databinding.ItemKeyBinding
import com.gujiangjiang.jmgocontrol.remote.protocol.AnymoteClient
import com.gujiangjiang.jmgocontrol.remote.adb.AdbLink
import com.gujiangjiang.jmgocontrol.remote.protocol.Anymote
import org.json.JSONObject
import kotlin.math.abs

class RemotePadActivity : BaseActivity() {

    private lateinit var b: ActivityRemotePadBinding
    private lateinit var prefs: AppPrefs
    private var client: AnymoteClient? = null
    private var ip: String = ""
    private var name: String = ""
    private lateinit var connState: TextView
    private lateinit var deviceName: TextView
    private lateinit var preview: ScreenPreview
    private var layoutOrientation = 0

    internal fun floatPreview() {
        if (Build.VERSION.SDK_INT < 26 || !packageManager.hasSystemFeature(PackageManager.FEATURE_PICTURE_IN_PICTURE)) {
            Toast.makeText(this, R.string.live_no_pip, Toast.LENGTH_LONG).show()
            return
        }
        val params = PictureInPictureParams.Builder().setAspectRatio(Rational(16, 9)).build()
        if (runCatching { enterPictureInPictureMode(params) }.getOrDefault(false)) return
        val settings = Intent("android.settings.PICTURE_IN_PICTURE_SETTINGS", Uri.parse("package:$packageName"))
        Toast.makeText(this, R.string.live_allow_pip, Toast.LENGTH_LONG).show()
        runCatching { startActivity(settings) }
    }

    override fun onPictureInPictureModeChanged(inPip: Boolean, config: Configuration) {
        super.onPictureInPictureModeChanged(inPip, config)
        if (::preview.isInitialized) preview.pictureMode(inPip)
    }

    override fun onConfigurationChanged(config: Configuration) {
        super.onConfigurationChanged(config)
        if (::preview.isInitialized && config.orientation != layoutOrientation && !preview.immersive &&
            (Build.VERSION.SDK_INT < 26 || !isInPictureInPictureMode)) recreate()
    }
    private val picker = registerForActivityResult(ActivityResultContracts.StartActivityForResult()) {
        if (it.resultCode == RESULT_OK) {
            startActivity(Intent(this, RemotePadActivity::class.java))
            finish()
        }
    }

    override fun onResume() {
        super.onResume()
        if (prefs.lastRemoteIp.isBlank()) {
            startActivity(Intent(this, MainActivity::class.java))
            finish()
        }
    }

    /** 是否支持电子调焦（由 sysconfig.device 等判定，见 RemoteCapabilities） */
    private var focusSupported = true
    private val focusKeyViews = ArrayList<ItemKeyBinding>()

    private var downX = 0f
    private var downY = 0f
    private var moved = false
    private var mouse = false
    private var lastMove = 0L
    private var generation = 0
    private var repeatAction: (() -> Unit)? = null
    private val repeatTick = object : Runnable {
        override fun run() {
            val action = repeatAction ?: return
            if (client?.connected != true) return stopRepeat()
            action()
            b.root.postDelayed(this, if (heldCode == null) 145L else 4700L)
        }
    }

    private var heldView: View? = null
    private var heldCode: Int? = null

    internal fun stopRepeat() {
        heldView?.isPressed = false
        heldView = null
        heldCode?.let { client?.sendKeyUp(it) }
        heldCode = null
        repeatAction = null
        b.root.removeCallbacks(repeatTick)
    }

    override fun onPause() {
        stopRepeat()
        super.onPause()
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        b = ActivityRemotePadBinding.inflate(layoutInflater)
        layoutOrientation = resources.configuration.orientation
        setContentView(b.root)
        prefs = AppPrefs(this)

        ip = intent.getStringExtra(EXTRA_IP) ?: prefs.lastRemoteIp
        AdbLink.select(application, ip)
        name = intent.getStringExtra(EXTRA_NAME) ?: prefs.lastRemoteName
        if (name.isEmpty()) name = ip

        deviceName = TextView(this).apply { text = name }
        connState = TextView(this)
        b.header.deviceButton.setOnClickListener { picker.launch(Intent(this, RemoteConnectActivity::class.java)) }
        b.header.settings.setOnClickListener { startActivity(Intent(this, AppSettingsActivity::class.java)) }
        b.header.more.setOnClickListener { anchor ->
            PopupMenu(this, anchor).apply {
                menu.add(R.string.entry_toolbox).setOnMenuItemClickListener {
                    preview.prepareToolbox()
                    startActivity(Intent(this@RemotePadActivity, RemoteToolboxActivity::class.java)
                        .putExtra(EXTRA_IP, ip).putExtra(EXTRA_NAME, name)); true
                }
                menu.add(R.string.advanced_settings).setOnMenuItemClickListener {
                    startActivity(Intent(this@RemotePadActivity, AdvancedSettingsActivity::class.java)
                        .putExtra(EXTRA_IP, ip).putExtra(EXTRA_NAME, name)); true
                }
                menu.add(R.string.remote_status).setOnMenuItemClickListener {
                    startActivity(Intent(this@RemotePadActivity, StatusActivity::class.java)); true
                }
                menu.add(R.string.fs_refresh).setOnMenuItemClickListener { connect(); true }
            }.show()
        }
        preview = ScreenPreview(this, ip, deviceName, connState)
        val column = b.modes.root.parent as LinearLayout
        column.addView(preview, column.indexOfChild(b.modes.root), LinearLayout.LayoutParams(-1, -2))

        // 页脚：应用名 + 版本 + 作者（滑动到底部可见）
        val footer = b.padFooter
        if (footer != null) {
            footer.text = getString(R.string.pad_footer, getString(R.string.app_name), BuildConfig.VERSION_NAME)
        }

        focusSupported = RemoteCapabilities.isFocusSupported(name, null)
        bindDpad()
        val modes = b.modes.root
        val store = getPreferences(MODE_PRIVATE)
        fun selectMode(index: Int) {
            mouse = index == 2
            val arrows = index == 0
            b.dpad.visibility = if (arrows) View.VISIBLE else View.GONE
            b.touchpad.visibility = if (arrows) View.GONE else View.VISIBLE
            b.gestureHint.apply {
                gravity = android.view.Gravity.CENTER
                compoundDrawablePadding = (10 * resources.displayMetrics.density).toInt()
                setCompoundDrawablesWithIntrinsicBounds(0, if (mouse) R.drawable.pad_mouse else R.drawable.pad_touch, 0, 0)
                setText(if (mouse) R.string.pad_mouse_hint else R.string.pad_touchpad_hint)
            }
            store.edit().putInt("mode", index).apply()
        }
        modes.addOnTabSelectedListener(object : TabLayout.OnTabSelectedListener {
            override fun onTabSelected(tab: TabLayout.Tab) = selectMode(tab.position)
            override fun onTabUnselected(tab: TabLayout.Tab) = Unit
            override fun onTabReselected(tab: TabLayout.Tab) = Unit
        })
        for (label in listOf(R.string.pad_directions, R.string.pad_touch, R.string.pad_mouse)) {
            modes.addTab(modes.newTab().setText(label), false)
        }
        modes.getTabAt(store.getInt("mode", 0).coerceIn(0, 2))?.select()
        bindTouchpad()
        buildKeyRows()
        updateFocusButtons()
        connect()
    }

    override fun onDestroy() {
        generation++
        super.onDestroy()
        client?.disconnect()
        client = null
    }

    internal fun recovered() {
        preview.recovered()
        if (client?.connected != true) connect()
    }

    private fun connect() {
        val current = ++generation
        stopRepeat()
        if (ip.isEmpty()) {
            connState.text = getString(R.string.pad_closed, getString(R.string.no_device))
            return
        }
        client?.disconnect()
        connState.text = getString(R.string.pad_connecting, ip)
        b.header.deviceButton.text = connState.text
        b.header.deviceButton.contentDescription = connState.text
        client = AnymoteClient(
            message = { getString(it) },
            onReady = {
                runOnUiThread {
                    if (current == generation) {
                        connState.setText(R.string.pad_ready)
                        AdbLink.remoteReady(ip)
                        b.header.deviceButton.text = name
                        b.header.deviceButton.contentDescription = getString(R.string.connect_ok, name, ip)
                    }
                }
            },
            onData = { type, data ->
                if (type == "volume") {
                    runOnUiThread {
                        if (current == generation) connState.text = getString(R.string.pad_volume, data)
                    }
                } else if (type == "sysconfig") {
                    runOnUiThread {
                        if (current == generation) applySysConfig(data)
                    }
                }
            },
            onClosed = { reason ->
                runOnUiThread {
                    if (current == generation) {
                        stopRepeat()
                        connState.text = reason
                        b.header.deviceButton.setText(R.string.status_offline)
                        b.header.deviceButton.contentDescription = connState.text
                    }
                }
            }
        ).also { it.connect(ip) }
    }

    private fun applySysConfig(json: String) {
        try {
            val o = JSONObject(json)
            val model = o.optString("product_model", "")
            val device = o.optString("device", "")
            if (model.isNotBlank()) deviceName.text = model
            val supported = RemoteCapabilities.isFocusSupported(model.ifBlank { name }, device)
            if (supported != focusSupported) {
                focusSupported = supported
                updateFocusButtons()
            }
        } catch (t: Throwable) {
            // 推送格式异常时保持现有判定
        }
    }

    private fun updateFocusButtons() {
        for (v in focusKeyViews) {
            v.root.visibility = if (focusSupported) View.VISIBLE else View.GONE
        }
    }

    private fun sendKey(keycode: Int) {
        if ((keycode == KEYCODE_FOCUS_LEFT || keycode == KEYCODE_FOCUS_RIGHT) && !focusSupported) {
            Toast.makeText(this, R.string.focus_unsupported, Toast.LENGTH_SHORT).show()
            return
        }
        if (client?.connected == true) {
            if (heldCode != null) stopRepeat()
            b.root.performHapticFeedback(HapticFeedbackConstants.VIRTUAL_KEY)
            client?.sendKey(keycode)
        }
    }

    private fun bindHold(button: View, code: Int? = null) {
        button.setOnTouchListener { view, event ->
            when (event.actionMasked) {
                MotionEvent.ACTION_DOWN -> {
                    stopRepeat()
                    val connection = client?.takeIf { it.connected } ?: return@setOnTouchListener true
                    heldView = view
                    view.isPressed = true
                    if (code != null) {
                        view.performHapticFeedback(HapticFeedbackConstants.VIRTUAL_KEY)
                        heldCode = code
                        connection.sendKeyDown(code)
                        // GoogleRemote 自行连发，并在 5 秒释放按键。仅方向键需要跨周期续按。
                        if (code in KEYCODE_DPAD_UP..KEYCODE_DPAD_RIGHT) {
                            repeatAction = {
                                connection.sendKeyUp(code)
                                connection.sendKeyDown(code)
                            }
                            b.root.postDelayed(repeatTick, 4700)
                        }
                    } else {
                        view.performClick()
                        repeatAction = { view.performClick() }
                        b.root.postDelayed(repeatTick, 400)
                    }
                }
                MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL, MotionEvent.ACTION_POINTER_DOWN ->
                    if (heldView === view) stopRepeat()
                MotionEvent.ACTION_MOVE -> if (heldView === view &&
                    (event.x !in 0f..view.width.toFloat() || event.y !in 0f..view.height.toFloat())) stopRepeat()
            }
            true
        }
    }

    private fun bindDpad() {
        for ((button, code) in listOf(b.keyUp to KEYCODE_DPAD_UP, b.keyDown to KEYCODE_DPAD_DOWN,
            b.keyLeft to KEYCODE_DPAD_LEFT, b.keyRight to KEYCODE_DPAD_RIGHT)) {
            button.setOnClickListener { sendKey(code) }
            bindHold(button, code)
        }
        bindPreviewKey(b.keyOk, KEYCODE_DPAD_CENTER)
    }

    internal fun bindPreviewKey(view: View, code: Int) {
        view.setOnClickListener { sendKey(code) }
        when (code) {
            KEYCODE_HOME, KEYCODE_MENU, in KEYCODE_DPAD_UP..KEYCODE_DPAD_CENTER -> bindHold(view, code)
            KEYCODE_VOLUME_UP, KEYCODE_VOLUME_DOWN -> bindHold(view)
        }
    }

    private fun bindTouchpad() {
        val density = resources.displayMetrics.density
        val threshold = android.view.ViewConfiguration.get(this).scaledTouchSlop
        b.touchpad.setOnClickListener { sendKey(if (mouse) Anymote.BTN_MOUSE else KEYCODE_DPAD_CENTER) }
        b.touchpad.setOnTouchListener { view, ev ->
            when (ev.actionMasked) {
                MotionEvent.ACTION_DOWN -> {
                    view.parent.requestDisallowInterceptTouchEvent(true)
                    lastMove = 0L
                    downX = ev.x
                    downY = ev.y
                    moved = false
                }
                MotionEvent.ACTION_MOVE, MotionEvent.ACTION_UP -> {
                    val end = ev.actionMasked == MotionEvent.ACTION_UP
                    val dx = ev.x - downX
                    val dy = ev.y - downY
                    moved = moved || abs(dx) > threshold || abs(dy) > threshold
                    if (mouse && moved && (end || ev.eventTime - lastMove >= 32)) {
                        val x = (dx * 2 / density).toInt()
                        val y = (dy * 2 / density).toInt()
                        if (x != 0 || y != 0) client?.send(Anymote.mouseMessage(x, y))
                        downX = ev.x; downY = ev.y; lastMove = ev.eventTime
                    }
                    if (!end) return@setOnTouchListener true
                    if (!moved) view.performClick()
                    else if (mouse) return@setOnTouchListener true
                    else if (abs(dx) > abs(dy)) {
                        sendKey(if (dx > 0) KEYCODE_DPAD_RIGHT else KEYCODE_DPAD_LEFT)
                    } else {
                        sendKey(if (dy > 0) KEYCODE_DPAD_DOWN else KEYCODE_DPAD_UP)
                    }
                }
            }
            true
        }
    }

    private class KeyDef(
        val icon: Int,
        val label: String,
        val rotation: Float = 0f,
        val isFocusKey: Boolean = false,
        val action: () -> Unit
    )

    private fun buildKeyRows() {
        val rows = listOf(
            listOf(
                KeyDef(R.drawable.pad_back, getString(R.string.key_back)) { sendKey(4) },
                KeyDef(R.drawable.pad_home, getString(R.string.key_home)) { sendKey(3) },
                KeyDef(R.drawable.pad_menu, getString(R.string.key_menu)) { sendKey(82) }
            ),
            listOf(
                KeyDef(R.drawable.pad_vol_down, getString(R.string.key_vol_down)) { sendKey(25) },
                KeyDef(R.drawable.pad_mute, getString(R.string.key_mute)) { sendKey(KEYCODE_VOLUME_MUTE) },
                KeyDef(R.drawable.pad_vol_up, getString(R.string.key_vol_up)) { sendKey(24) }
            ),
            listOf(
                KeyDef(R.drawable.pad_keyboard, getString(R.string.key_keyboard)) { showTextDialog() },
                KeyDef(R.drawable.pad_display, getString(R.string.key_jmgo)) { sendKey(KEYCODE_JIANGUO) },
                KeyDef(R.drawable.pad_cube, getString(R.string.key_onekey3d)) { sendKey(KEYCODE_ONEKEY3D) }
            ),
            listOf(
                KeyDef(R.drawable.pad_focus_minus, getString(R.string.key_focus_minus), isFocusKey = true) {
                    sendKey(KEYCODE_FOCUS_LEFT)
                },
                KeyDef(R.drawable.pad_focus_plus, getString(R.string.key_focus_plus), isFocusKey = true) {
                    sendKey(KEYCODE_FOCUS_RIGHT)
                },
                KeyDef(R.drawable.pad_general, getString(R.string.key_settings)) { sendKey(KEYCODE_SETTINGS) },
                KeyDef(R.drawable.pad_power, getString(R.string.key_power)) { sendKey(26) }
            )
        )
        val margin = (3 * resources.displayMetrics.density).toInt()
        for (rowDef in listOf(rows[2], rows[3], rows[0], rows[1])) {
            val row = LinearLayout(this).apply {
                orientation = LinearLayout.HORIZONTAL
                layoutParams = LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.MATCH_PARENT,
                    LinearLayout.LayoutParams.WRAP_CONTENT
                ).apply { topMargin = margin * 2 }
            }
            for (def in rowDef) {
                val item = ItemKeyBinding.inflate(LayoutInflater.from(this), row, false)
                item.keyIcon.setImageResource(def.icon)
                item.keyIcon.rotation = def.rotation
                item.keyLabel.text = def.label
                val lp = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
                lp.marginStart = margin
                lp.marginEnd = margin
                item.root.layoutParams = lp
                if (def.isFocusKey) focusKeyViews.add(item)
                item.root.setOnClickListener { def.action() }
                when (def.icon) {
                    R.drawable.pad_vol_up, R.drawable.pad_vol_down -> bindHold(item.root)
                    R.drawable.pad_home -> bindHold(item.root, KEYCODE_HOME)
                    R.drawable.pad_menu -> bindHold(item.root, KEYCODE_MENU)
                }
                row.addView(item.root)
            }
            b.keyRows.addView(row)
        }
    }

    private fun showTextDialog() {
        val pad = (24 * resources.displayMetrics.density).toInt()
        val wrapper = FrameLayout(this).apply {
            setPadding(pad, pad / 2, pad, 0)
        }
        val et = EditText(this).apply {
            hint = getString(R.string.pad_text_hint)
            minLines = 2
            maxLines = 4
            gravity = android.view.Gravity.TOP or android.view.Gravity.START
        }
        wrapper.addView(et)
        val dialog = MaterialAlertDialogBuilder(this)
            .setTitle(R.string.pad_text_title)
            .setMessage(R.string.pad_focus_hint)
            .setView(wrapper)
            .setPositiveButton(R.string.dialog_ok, null)
            .setNegativeButton(R.string.dialog_cancel, null)
            .show()
        et.requestFocus()
        dialog.window?.setSoftInputMode(android.view.WindowManager.LayoutParams.SOFT_INPUT_STATE_ALWAYS_VISIBLE)
        val send = dialog.getButton(AlertDialog.BUTTON_POSITIVE)
        send.isEnabled = false
        et.doAfterTextChanged { send.isEnabled = !it.isNullOrEmpty() }
        send.setOnClickListener {
            val text = et.text.toString()
            if (text.isEmpty()) return@setOnClickListener
            if (client?.sendText(text) == true) {
                Toast.makeText(this, R.string.pad_queued, Toast.LENGTH_SHORT).show()
                dialog.dismiss()
            } else et.error = getString(R.string.pad_text_fail)
        }
    }

    companion object {
        const val EXTRA_IP = "ip"
        const val EXTRA_NAME = "name"

        private const val KEYCODE_HOME = 3
        private const val KEYCODE_BACK = 4
        private const val KEYCODE_DPAD_UP = 19
        private const val KEYCODE_DPAD_DOWN = 20
        private const val KEYCODE_DPAD_LEFT = 21
        private const val KEYCODE_DPAD_RIGHT = 22
        private const val KEYCODE_DPAD_CENTER = 23
        private const val KEYCODE_VOLUME_UP = 24
        private const val KEYCODE_VOLUME_DOWN = 25
        private const val KEYCODE_POWER = 26
        private const val KEYCODE_MENU = 82

        // 以下为设备端 Anymote Key.Code 枚举值（与 Android KeyEvent 的常量并不完全一致：
        // Android 的 VOLUME_MUTE=164 在 Anymote 枚举里是 KEYCODE_F6，不生效；
        // 设置键在 Anymote 枚举里是 145（KEYCODE_SETTINGS），发 Android 的 176 会被解析成 KEYCODE_NUMPAD_4）。
        // 见 docs/remote-control.md「Key.Code 枚举值」表。
        private const val KEYCODE_SETTINGS = 145     // Anymote KEYCODE_SETTINGS（服务端映射到 Android 176）
        private const val KEYCODE_VOLUME_MUTE = 2009 // Anymote KEYCODE_VOLUME_MUTE
        private const val KEYCODE_JIANGUO = 605      // Anymote KEYCODE_JIANGUO（坚果键）
        private const val KEYCODE_ONEKEY3D = 606     // Anymote KEYCODE_ONEKEY3D（一键3D/投屏）
        private const val KEYCODE_FOCUS_LEFT = 601   // Anymote KEYCODE_FOCUS_LEFT（仅 isSupportFocus()=true 的机型生效）
        private const val KEYCODE_FOCUS_RIGHT = 602  // Anymote KEYCODE_FOCUS_RIGHT（同上）
    }
}

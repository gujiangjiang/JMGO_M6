package com.gujiangjiang.jmgocontrol.remote.pad

import android.view.View
import android.view.ViewGroup
import android.content.pm.ActivityInfo
import androidx.activity.OnBackPressedCallback
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import android.graphics.BitmapFactory
import android.graphics.SurfaceTexture
import android.view.Surface
import android.view.TextureView
import android.view.Gravity
import android.widget.*
import com.gujiangjiang.jmgocontrol.remote.ScreenshotAlbum
import androidx.lifecycle.DefaultLifecycleObserver
import androidx.lifecycle.LifecycleOwner
import androidx.lifecycle.ViewModel
import androidx.lifecycle.ViewModelProvider
import com.gujiangjiang.jmgocontrol.R
import com.gujiangjiang.jmgocontrol.remote.adb.DirectAdb
import com.gujiangjiang.jmgocontrol.remote.adb.LiveDecoder
import java.util.concurrent.Executors

class PreviewState : ViewModel() {
    var direct = false
    enum class Mode(val label: Int) {
        COMPATIBLE(R.string.quality_compatible), STANDARD(R.string.quality_standard), HD(R.string.quality_hd)
    }
    var mode = Mode.COMPATIBLE
    var playing = false
}

/** 每个面板只用一个取帧线程；暂停或更换来源后丢弃迟到的帧。 */
internal class ScreenPreview(private val host: RemotePadActivity, private val ip: String,
                             model: TextView, status: TextView) : FrameLayout(host), DefaultLifecycleObserver {
    private val worker = Executors.newSingleThreadExecutor()
    private val image = ImageView(host)
    private val card = ProjectorCard(host, model, status) { choose() }
    private val controls = FrameLayout(host)
    private val arrows = LinearLayout(host).apply { orientation = LinearLayout.VERTICAL }
    private val shortcuts = LinearLayout(host).apply { orientation = LinearLayout.VERTICAL }
    private var frameAt = 0L
    private var still: android.graphics.Bitmap? = null
    private var texture: TextureView? = null
    private var videoSurface: Surface? = null
    private val note = TextView(host).apply {
        gravity = Gravity.CENTER; setTextColor(-1); setBackgroundColor(0x99000000.toInt())
        textSize = 12f; setPadding(12, 6, 12, 6)
    }
    private var expanded = false
    private val originalOrientation = host.requestedOrientation
    private var floating = false
    val immersive get() = expanded || floating
    private var locked = false
    private var showing = true
    private lateinit var column: LinearLayout
    private val placeholder = Space(host)
    private var slot = 0
    private val back = object : OnBackPressedCallback(false) {
        override fun handleOnBackPressed() { if (!locked && !busy()) resize(false, false) }
    }
    private val state = ViewModelProvider(host)[PreviewState::class.java]
    private var direct by state::direct
    private var adb: DirectAdb? = null
    private var active = false
    private var playing by state::playing
    @Volatile private var revision = 0
    private val captures = Executors.newSingleThreadExecutor()
    private var capture: DirectAdb? = null
    private val album = ScreenshotAlbum(host) { screenshot() }

    private fun dp(value: Int) = (value * resources.displayMetrics.density).toInt()
    private fun key(label: Int, action: () -> Unit) = TextView(host).apply {
        setText(label); setTextColor(-1); textSize = 13f; gravity = Gravity.CENTER
        setPadding(dp(10), 0, dp(10), 0); minWidth = dp(48); minHeight = dp(48)
        background = android.graphics.drawable.GradientDrawable().apply {
            cornerRadius = dp(24).toFloat(); setColor(0xb018202c.toInt())
        }
        isFocusable = true
        setOnClickListener { if (!locked && !floating) action() }
    }
    private val quality = key(R.string.quality_standard) {
        if (busy()) return@key
        val modes = PreviewState.Mode.values()
        state.mode = modes[(state.mode.ordinal + 1) % modes.size]
        qualityLabel()
        if (playing && !busy()) restartStream()
    }
    private val pause = key(R.string.live_pause) { if (!busy()) play(!playing) }
    private fun TextView.icon(drawable: Int, label: Int) {
        contentDescription = host.getString(label)
        text = null
        setPadding(dp(12), 0, dp(12), 0)
        setCompoundDrawablesWithIntrinsicBounds(drawable, 0, 0, 0)
    }
    private val shot = key(R.string.live_shot) { album.requestCapture() }.apply { icon(R.drawable.ic_capture, R.string.live_shot) }
    private val full = key(R.string.live_full) { if (!busy()) resize(!expanded, false) }
    private val close = key(R.string.live_close) { if (!busy()) choose() }.apply { icon(R.drawable.ic_close_preview, R.string.live_close) }
    private val pip = key(R.string.live_pip) { if (playing && !busy()) host.floatPreview() }.apply { icon(R.drawable.ic_pip, R.string.live_pip) }
    private val lock = key(R.string.live_lock) {}
    private fun busy() = !shot.isEnabled
    private fun at(gravity: Int) = LayoutParams(-2, -2, gravity).apply {
        val margin = dp(8); setMargins(margin, margin, margin, margin)
    }

    init {
        outlineProvider = object : android.view.ViewOutlineProvider() {
            override fun getOutline(view: View, outline: android.graphics.Outline) {
                outline.setRoundRect(0, 0, view.width, view.height, dp(18).toFloat())
            }
        }
        clipToOutline = true
        addView(card, LayoutParams(-1, -1))
        image.setBackgroundColor(android.graphics.Color.BLACK)
        image.contentDescription = host.getString(R.string.live_title)
        image.setOnClickListener {
            if (!locked && !floating) { showing = !showing; updateControls() }
        }
        addView(image, LayoutParams(-1, -1))
        addView(controls, LayoutParams(-1, -1))
        val top = LinearLayout(host)
        for (v in listOf(quality, pause, pip)) top.addView(v, LinearLayout.LayoutParams(-2, -2).apply { marginEnd = dp(4) })
        controls.addView(top, at(Gravity.TOP or Gravity.START))
        controls.addView(close, at(Gravity.TOP or Gravity.END))
        controls.addView(note, at(Gravity.CENTER))
        controls.addView(full)
        controls.addView(shot)
        addRemoteKeys()
        lock.setOnClickListener { locked = !locked; updateControls() }
        addView(lock, at(Gravity.CENTER_VERTICAL or Gravity.START))
        host.onBackPressedDispatcher.addCallback(host, back)
        qualityLabel()
        play(playing)
        host.lifecycle.addObserver(this)
    }

    private fun addRemoteKeys() {
        fun row(parent: LinearLayout) = LinearLayout(host).also { parent.addView(it) }
        fun button(row: LinearLayout, code: Int, icon: Int, label: Int, angle: Float = 0f) {
            val view = ImageButton(host).apply {
                setImageResource(icon)
                setColorFilter(android.graphics.Color.WHITE)
                rotation = angle
                contentDescription = host.getString(label)
                background = android.graphics.drawable.GradientDrawable().apply {
                    shape = android.graphics.drawable.GradientDrawable.OVAL
                    setColor(0xb018202c.toInt())
                }
                setPadding(dp(8), dp(8), dp(8), dp(8))
                scaleType = ImageView.ScaleType.FIT_CENTER
            }
            host.bindPreviewKey(view, code)
            row.addView(view, LinearLayout.LayoutParams(dp(44), dp(44)).apply { setMargins(2, 2, 2, 2) })
        }
        arrows.gravity = Gravity.CENTER_HORIZONTAL
        button(row(arrows), 19, R.drawable.pad_arrow, R.string.arrow_up, -90f)
        val middle = row(arrows)
        button(middle, 21, R.drawable.pad_arrow, R.string.arrow_left, 180f)
        button(middle, 23, R.drawable.pad_ok, R.string.dialog_ok)
        button(middle, 22, R.drawable.pad_arrow, R.string.arrow_right)
        button(row(arrows), 20, R.drawable.pad_arrow, R.string.arrow_down, 90f)
        val navigation = row(shortcuts)
        button(navigation, 4, R.drawable.pad_back, R.string.key_back)
        button(navigation, 3, R.drawable.pad_home, R.string.key_home)
        button(navigation, 82, R.drawable.pad_menu, R.string.key_menu)
        val volume = row(shortcuts)
        button(volume, 25, R.drawable.pad_vol_down, R.string.key_vol_down)
        button(volume, 2009, R.drawable.pad_mute, R.string.key_mute)
        button(volume, 24, R.drawable.pad_vol_up, R.string.key_vol_up)
        controls.addView(arrows, at(Gravity.BOTTOM or Gravity.START))
        controls.addView(shortcuts, at(Gravity.BOTTOM or Gravity.END))
    }

    override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
        val height = MeasureSpec.getSize(widthMeasureSpec) * 9 / 16
        super.onMeasure(widthMeasureSpec, if (expanded || floating) heightMeasureSpec else MeasureSpec.makeMeasureSpec(height, MeasureSpec.EXACTLY))
    }

    private fun qualityLabel() {
        quality.setText(state.mode.label)
    }

    private fun updateControls() {
        host.stopRepeat()
        arrows.visibility = if (expanded) VISIBLE else GONE
        shortcuts.visibility = if (expanded) VISIBLE else GONE
        card.visibility = if (direct) GONE else VISIBLE
        image.visibility = if (direct) VISIBLE else GONE
        controls.visibility = if (direct && showing && !locked && !floating) VISIBLE else GONE
        lock.visibility = if (expanded && !floating && (showing || locked)) VISIBLE else GONE
        if (locked) lock.icon(R.drawable.ic_locked, R.string.live_unlock)
        else lock.icon(R.drawable.ic_unlocked, R.string.live_lock)
        close.visibility = if (expanded) GONE else VISIBLE
        if (expanded) full.icon(R.drawable.ic_collapse, R.string.live_exit)
        else full.icon(R.drawable.ic_expand, R.string.live_full)
        full.layoutParams = at((if (expanded) Gravity.TOP else Gravity.BOTTOM) or Gravity.END)
        shot.layoutParams = at(if (expanded) Gravity.CENTER_VERTICAL or Gravity.END else Gravity.BOTTOM or Gravity.START)
        pip.visibility = if (playing) VISIBLE else GONE
    }

    private fun choose() {
        disconnect()
        direct = !direct
        if (direct) { state.mode = PreviewState.Mode.COMPATIBLE; qualityLabel() }
        pause.isEnabled = true
        shot.isEnabled = true
        image.setImageDrawable(null)
        play(direct)
    }

    private fun disconnect() {
        adb?.close(); adb = null
        texture?.let { view ->
            view.surfaceTextureListener = null
            (view.parent as? FrameLayout)?.removeView(view)
        }
        texture = null
        videoSurface = null
        still = null
        frameAt = 0L
    }

    private fun play(start: Boolean) {
        playing = start
        showing = true
        updateControls()
        revision++
        pause.setText(if (start) R.string.live_pause else R.string.live_resume)
        if (!start) {
            texture?.bitmap?.let { image.setImageBitmap(it) }
            disconnect()
        }
        note.visibility = GONE
        if (active && start) restartStream()
    }

    // 每张图显示后再计时，慢速设备不会积压截图，也不启动录屏虚拟显示。
    private fun captureFrame(id: Int, connection: DirectAdb) {
        if (id != revision || adb !== connection || !active || !playing) return
        worker.execute {
            val result = runCatching {
                val bytes = connection.screenshot()
                val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
                BitmapFactory.decodeByteArray(bytes, 0, bytes.size, bounds)
                check(bounds.outWidth in 1..4096 && bounds.outHeight in 1..4096)
                checkNotNull(BitmapFactory.decodeByteArray(bytes, 0, bytes.size))
            }
            host.runOnUiThread {
                if (id != revision || adb !== connection) return@runOnUiThread
                val frame = result.getOrNull()
                if (frame == null) {
                    disconnect()
                    if (!com.gujiangjiang.jmgocontrol.remote.adb.AdbLink.blocked()) fail(R.string.live_error)
                    return@runOnUiThread
                }
                still = frame
                frameAt = android.os.SystemClock.elapsedRealtime()
                image.setImageBitmap(frame)
                note.visibility = GONE
                postDelayed({ captureFrame(id, connection) }, 1000L)
            }
        }
    }

    private fun stream() {
        val id = ++revision
        note.setText(R.string.live_wait)
        note.visibility = VISIBLE
        if (state.mode == PreviewState.Mode.COMPATIBLE) {
            val connection = DirectAdb(ip)
            adb = connection
            captureFrame(id, connection)
            return
        }
        val hd = state.mode == PreviewState.Mode.HD
        val target = image
        val container = this
        val view = TextureView(host)
        texture = view
        view.setOnClickListener { target.performClick() }
        view.surfaceTextureListener = object : TextureView.SurfaceTextureListener {
            override fun onSurfaceTextureAvailable(value: SurfaceTexture, width: Int, height: Int) {
                if (id != revision || !active) return
                val surface = Surface(value)
                videoSurface = surface
                val connection = DirectAdb(ip)
                adb = connection
                worker.execute {
                    try {
                        while (id == revision) {
                            LiveDecoder(surface, hd) {
                                host.runOnUiThread { if (id == revision) note.visibility = GONE }
                            }.use { decoder ->
                                connection.video(hd, decoder::append)
                                decoder.finish()
                            }
                        }
                    } catch (e: Exception) {
                        host.runOnUiThread {
                            if (id != revision) return@runOnUiThread
                            disconnect()
                            if (com.gujiangjiang.jmgocontrol.remote.adb.AdbLink.blocked()) return@runOnUiThread
                            fail(when (e) {
                                is DirectAdb.Authorization -> R.string.live_denied
                                is DirectAdb.Identity -> R.string.live_identity
                                else -> R.string.live_connect_error
                            })
                        }
                    } finally { surface.release(); connection.close() }
                }
            }
            override fun onSurfaceTextureDestroyed(value: SurfaceTexture): Boolean {
                if (id == revision) adb?.close()
                return true
            }
            override fun onSurfaceTextureUpdated(value: SurfaceTexture) {
                if (id == revision) frameAt = android.os.SystemClock.elapsedRealtime()
            }
            override fun onSurfaceTextureSizeChanged(value: SurfaceTexture, width: Int, height: Int) = Unit
        }
        container.addView(view, indexOfChild(controls), LayoutParams(-1, -1))
        fit()
    }

    private fun fit() {
        val w = minOf(width, height * 16 / 9)
        if (w > 0) texture?.layoutParams = LayoutParams(w, w * 9 / 16, Gravity.CENTER)
    }

    override fun onSizeChanged(w: Int, h: Int, oldw: Int, oldh: Int) {
        super.onSizeChanged(w, h, oldw, oldh)
        val size = minOf(dp(48), (h - dp(76)) / 6, (w - dp(40)) / 6).coerceAtLeast(dp(24))
        for (panel in listOf(arrows, shortcuts)) {
            for (i in 0 until panel.childCount) {
                val row = panel.getChildAt(i) as LinearLayout
                for (j in 0 until row.childCount) {
                    val button = row.getChildAt(j)
                    button.layoutParams = button.layoutParams.apply { width = size - 4; height = size - 4 }
                }
            }
        }
        post { fit() }
    }

    private fun fail(message: Int) {
        play(false)
        locked = false
        updateControls()
        note.setText(message)
        note.visibility = VISIBLE
    }

    internal fun recovered() { if (playing) restartStream() }

    private fun restartStream() {
        if (!direct || !active) return
        revision++
        disconnect()
        stream()
    }

    private fun currentFrame(): android.graphics.Bitmap? {
        val age = android.os.SystemClock.elapsedRealtime() - frameAt
        if (!playing || frameAt == 0L || age !in 0L..PreviewFrames.freshnessMs) return null
        still?.let { return it }
        return runCatching { texture?.takeIf { it.isAvailable }?.bitmap }.getOrNull()
    }

    fun prepareToolbox() {
        val ticket = PreviewFrames.begin()
        val at = frameAt
        still?.let { PreviewFrames.put(ticket, ip, it, at); return }
        if (!playing || at == 0L || android.os.Build.VERSION.SDK_INT < 24) return
        val surface = videoSurface ?: return
        val view = texture ?: return
        val w = view.width
        val h = view.height
        if (w <= 0 || h <= 0) return
        // 只在后台复制视频帧，工具箱导航不等待 GPU；取不到时由截图按钮走 ADB。
        captures.execute {
            runCatching {
                val bitmap = android.graphics.Bitmap.createBitmap(w, h, android.graphics.Bitmap.Config.ARGB_8888)
                android.view.PixelCopy.request(surface, bitmap, { result ->
                    if (result == android.view.PixelCopy.SUCCESS) PreviewFrames.put(ticket, ip, bitmap, at)
                }, android.os.Handler(android.os.Looper.getMainLooper()))
            }
        }
    }

    private fun screenshot() {
        if (!direct || !active || busy()) return
        val frame = currentFrame()
        val connection = DirectAdb(ip)
        capture = connection
        shot.isEnabled = false
        shot.alpha = 0.45f
        captures.execute {
            val result = runCatching {
                if (frame != null) {
                    connection.close()
                    return@runCatching if (album.saveFrame(frame)) R.string.live_saved else R.string.live_failed
                }
                val bytes = connection.use { it.screenshot() }
                val options = BitmapFactory.Options().apply { inJustDecodeBounds = true }
                BitmapFactory.decodeByteArray(bytes, 0, bytes.size, options)
                check(options.outWidth in 1..4096 && options.outHeight in 1..4096)
                if (album.save(bytes)) R.string.live_saved else R.string.live_failed
            }.getOrElse {
                when (it) {
                    is DirectAdb.Authorization -> R.string.live_denied
                    is DirectAdb.Identity -> R.string.live_identity
                    else -> R.string.live_error
                }
            }
            host.runOnUiThread {
                if (capture !== connection) return@runOnUiThread
                capture = null
                shot.isEnabled = true
                shot.alpha = 1f
                Toast.makeText(host, result, Toast.LENGTH_SHORT).show()
            }
        }
    }

    fun pictureMode(enabled: Boolean) = resize(expanded, enabled)

    private fun resize(fullscreen: Boolean, pipMode: Boolean) {
        val wasDetached = expanded || floating
        val rotate = fullscreen != expanded
        expanded = fullscreen
        floating = pipMode
        clipToOutline = !immersive
        back.isEnabled = expanded && !floating
        showing = true
        updateControls()
        val bars = WindowCompat.getInsetsController(host.window, host.window.decorView)
        bars.systemBarsBehavior = WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
        if (expanded || floating) bars.hide(WindowInsetsCompat.Type.systemBars()) else bars.show(WindowInsetsCompat.Type.systemBars())
        if (wasDetached == (expanded || floating)) return
        if (rotate) {
            host.requestedOrientation = if (fullscreen) ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE else originalOrientation
        }
        // 脱离滚动容器只展示画面，返回时插回原位置。
        val content = checkNotNull(host.findViewById<ViewGroup>(android.R.id.content))
        revision++; disconnect()
        if (!wasDetached) {
            column = parent as LinearLayout
            slot = column.indexOfChild(this)
            column.removeView(this)
            column.addView(placeholder, slot, LinearLayout.LayoutParams(-1, height))
            content.addView(this, ViewGroup.LayoutParams(-1, -1))
            column.importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO_HIDE_DESCENDANTS
            column.descendantFocusability = ViewGroup.FOCUS_BLOCK_DESCENDANTS
        } else {
            content.removeView(this)
            column.importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_AUTO
            column.descendantFocusability = ViewGroup.FOCUS_BEFORE_DESCENDANTS
            column.removeView(placeholder)
            column.addView(this, slot, LinearLayout.LayoutParams(-1, -2))
        }
        if (playing && active) restartStream()
    }

    override fun onStart(owner: LifecycleOwner) {
        active = true
        if (playing) restartStream()
    }
    override fun onStop(owner: LifecycleOwner) {
        active = false
        capture?.close()
        capture = null
        shot.alpha = 1f
        disconnect()
        revision++
        pause.isEnabled = true
        shot.isEnabled = true
    }
    override fun onDestroy(owner: LifecycleOwner) {
        captures.shutdown()
        worker.shutdown()
    }
}

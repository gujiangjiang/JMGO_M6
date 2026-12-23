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
    var original = false
    var playing = false
}

/** 每个面板只用一个取帧线程；暂停或更换来源后丢弃迟到的帧。 */
internal class ScreenPreview(private val host: RemotePadActivity, private val ip: String,
                             model: TextView, status: TextView) : FrameLayout(host), DefaultLifecycleObserver {
    private val worker = Executors.newSingleThreadExecutor()
    private val image = ImageView(host)
    private val card = ProjectorCard(host, model, status) { choose() }
    private val controls = FrameLayout(host)
    private var texture: TextureView? = null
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
    private val tick = Runnable { fetch(false) }
    private val album = ScreenshotAlbum(host) { fetch(true) }

    private fun dp(value: Int) = (value * resources.displayMetrics.density).toInt()
    private fun key(label: Int, action: () -> Unit) = TextView(host).apply {
        setText(label); setTextColor(-1); textSize = 13f; gravity = Gravity.CENTER
        setPadding(dp(10), 0, dp(10), 0); minWidth = dp(46); minHeight = dp(42)
        background = android.graphics.drawable.GradientDrawable().apply {
            cornerRadius = dp(21).toFloat(); setColor(0xb018202c.toInt())
        }
        isFocusable = true
        setOnClickListener { if (!locked && !floating) action() }
    }
    private val quality = key(R.string.quality_standard) {
        state.original = !state.original
        qualityLabel()
        if (playing && !busy()) fetch(false)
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
        lock.setOnClickListener { locked = !locked; updateControls() }
        addView(lock, at(Gravity.CENTER_VERTICAL or Gravity.START))
        host.onBackPressedDispatcher.addCallback(host, back)
        qualityLabel()
        play(playing)
        host.lifecycle.addObserver(this)
    }

    override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
        val height = MeasureSpec.getSize(widthMeasureSpec) * 9 / 16
        super.onMeasure(widthMeasureSpec, if (expanded || floating) heightMeasureSpec else MeasureSpec.makeMeasureSpec(height, MeasureSpec.EXACTLY))
    }

    private fun qualityLabel() {
        quality.setText(if (state.original) R.string.quality_hd else R.string.quality_standard)
    }

    private fun updateControls() {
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
    }

    private fun play(start: Boolean) {
        playing = start
        showing = true
        updateControls()
        revision++
        removeCallbacks(tick)
        pause.setText(if (start) R.string.live_pause else R.string.live_resume)
        if (!start) {
            texture?.bitmap?.let { image.setImageBitmap(it) }
            disconnect()
        }
        note.visibility = GONE
        if (active && start) fetch(false)
    }

    private fun stream() {
        val id = ++revision
        val hd = state.original
        val target = image
        val container = this
        val view = TextureView(host)
        texture = view
        view.setOnClickListener { target.performClick() }
        note.setText(R.string.live_wait)
        note.visibility = VISIBLE
        view.surfaceTextureListener = object : TextureView.SurfaceTextureListener {
            override fun onSurfaceTextureAvailable(value: SurfaceTexture, width: Int, height: Int) {
                if (id != revision || !active) return
                val surface = Surface(value)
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
            override fun onSurfaceTextureUpdated(value: SurfaceTexture) = Unit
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
        post { fit() }
    }

    private fun fail(message: Int) {
        play(false)
        locked = false
        updateControls()
        note.setText(message)
        note.visibility = VISIBLE
    }

    private fun fetch(full: Boolean) {
        if (!direct || !active) return
        if (texture != null) { revision++; disconnect() }
        if (!full) {
            disconnect()
            stream()
            return
        }
        if (adb == null) {
            note.setText(R.string.live_wait)
            adb = DirectAdb(ip)
        }
        val connection = adb
        removeCallbacks(tick)
        val id = ++revision
        if (full) { shot.isEnabled = false; pause.isEnabled = false }
        worker.execute {
            if (id != revision) return@execute
            var error = R.string.live_error
            val bytes = try {
                checkNotNull(connection).screenshot()
            } catch (e: Exception) {
                error = when (e) {
                    is DirectAdb.Authorization -> R.string.live_denied
                    is DirectAdb.Identity -> R.string.live_identity
                    else -> R.string.live_connect_error
                }
                null
            }
            val bitmap = bytes?.let {
                val options = BitmapFactory.Options().apply { inJustDecodeBounds = true }
                BitmapFactory.decodeByteArray(it, 0, it.size, options)
                if (options.outWidth !in 1..4096 || options.outHeight !in 1..4096) return@let null
                options.inJustDecodeBounds = false
                options.inSampleSize = 1
                BitmapFactory.decodeByteArray(it, 0, it.size, options)
            }
            if (id != revision) return@execute
            val saved = bitmap != null && bytes != null && album.save(bytes)
            host.runOnUiThread {
                if (id != revision) return@runOnUiThread
                pause.isEnabled = true
                shot.isEnabled = true
                if (bitmap == null) {
                    fail(error)
                } else {
                    note.setText(R.string.live_adb)
                    image.setImageBitmap(bitmap)
                    Toast.makeText(host, if (saved) R.string.live_saved else R.string.live_failed, Toast.LENGTH_SHORT).show()
                    if (playing) postDelayed(tick, 200L) else disconnect()
                }
            }
        }
    }

    fun pictureMode(enabled: Boolean) = resize(expanded, enabled)

    private fun resize(fullscreen: Boolean, pipMode: Boolean) {
        val wasDetached = expanded || floating
        val rotate = fullscreen != expanded
        expanded = fullscreen
        floating = pipMode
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
        revision++; disconnect(); removeCallbacks(tick)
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
        if (playing && active) fetch(false)
    }

    override fun onStart(owner: LifecycleOwner) {
        active = true
        if (playing) fetch(false)
    }
    override fun onStop(owner: LifecycleOwner) {
        active = false
        disconnect()
        revision++
        removeCallbacks(tick)
        pause.isEnabled = true
        shot.isEnabled = true
    }
    override fun onDestroy(owner: LifecycleOwner) {
        worker.shutdown()
    }
}

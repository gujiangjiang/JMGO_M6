package com.gujiangjiang.jmgocontrol.remote.pad

import android.app.Dialog
import android.content.Intent
import android.graphics.BitmapFactory
import android.text.InputType
import android.widget.*
import androidx.activity.result.contract.ActivityResultContracts
import androidx.appcompat.app.AlertDialog
import androidx.lifecycle.DefaultLifecycleObserver
import androidx.lifecycle.LifecycleOwner
import androidx.lifecycle.ViewModel
import androidx.lifecycle.ViewModelProvider
import com.gujiangjiang.jmgocontrol.R
import com.gujiangjiang.jmgocontrol.core.AppPrefs
import com.gujiangjiang.jmgocontrol.remote.agent.AgentClient
import com.gujiangjiang.jmgocontrol.remote.adb.DirectAdb
import com.gujiangjiang.jmgocontrol.remote.status.StatusActivity
import java.util.concurrent.Executors

class PreviewState : ViewModel() {
    var source: AgentClient? = null
    var direct = false
    var original = false
    var playing = false
    var png: ByteArray? = null
}

/** 每个面板只用一个取帧线程；暂停或更换来源后丢弃迟到的帧。 */
internal class ScreenPreview(private val host: RemotePadActivity, private val ip: String,
                             private val prefs: AppPrefs) : LinearLayout(host), DefaultLifecycleObserver {
    private val worker = Executors.newSingleThreadExecutor()
    private val image = ImageView(host)
    private val note = TextView(host).apply { gravity = android.view.Gravity.CENTER }
    private val buttons = LinearLayout(host)
    private val pause: Button
    private lateinit var shot: Button
    private var expanded: ImageView? = null
    private var dialog: Dialog? = null
    private val state = ViewModelProvider(host)[PreviewState::class.java]
    private var source by state::source
    private var direct by state::direct
    private var adb: DirectAdb? = null
    private var active = false
    private var playing by state::playing
    @Volatile private var revision = 0
    private val tick = Runnable { fetch(false) }
    private var png by state::png
    private val save = host.registerForActivityResult(ActivityResultContracts.CreateDocument("image/png")) { uri ->
        val bytes = png
        png = null
        shot.isEnabled = true
        if (uri != null && bytes == null) Toast.makeText(host, R.string.live_failed, Toast.LENGTH_SHORT).show()
        if (uri != null && bytes != null) worker.execute {
            val success = runCatching {
                checkNotNull(host.contentResolver.openOutputStream(uri)).use { it.write(bytes) }
            }.isSuccess
            host.runOnUiThread {
                Toast.makeText(host, if (success) R.string.live_saved else R.string.live_failed, Toast.LENGTH_SHORT).show()
            }
        }
    }

    init {
        orientation = VERTICAL
        fun LinearLayout.key(label: Int, action: () -> Unit): Button = Button(host).also { button ->
            button.setText(label)
            button.isAllCaps = false
            button.textSize = 13f
            button.setOnClickListener { action() }
            addView(button, LayoutParams(0, LayoutParams.WRAP_CONTENT, 1f))
        }
        val links = LinearLayout(host)
        links.key(R.string.live_title) { choose() }
        links.key(R.string.remote_status) { host.startActivity(Intent(host, StatusActivity::class.java)) }
        addView(links)
        image.setBackgroundColor(android.graphics.Color.BLACK)
        image.contentDescription = host.getString(R.string.live_title)
        image.setOnClickListener { expand() }
        addView(image, LayoutParams(LayoutParams.MATCH_PARENT, (164 * resources.displayMetrics.density).toInt()))
        addView(note)
        pause = buttons.key(R.string.live_pause) { play(!playing) }
        shot = buttons.key(R.string.live_shot) { fetch(true) }
        buttons.key(R.string.live_full) { expand() }
        addView(buttons)
        if (source == null && !direct) select(null, false) else play(playing)
        host.lifecycle.addObserver(this)
    }

    fun choose() {
        AlertDialog.Builder(host).setTitle(R.string.live_title)
            .setItems(arrayOf(host.getString(R.string.live_adb), host.getString(R.string.live_agent), host.getString(R.string.live_close))) { _, index ->
                when (index) {
                    0 -> configure(true)
                    1 -> configure(false)
                    else -> select(null, false)
                }
            }.show()
    }

    private fun configure(adb: Boolean) {
        val fields = LinearLayout(host).apply { orientation = VERTICAL }
        val quality = CheckBox(host).apply { setText(R.string.live_original); isChecked = state.original }
        fields.addView(quality)
        val code = EditText(host).apply {
            setHint(R.string.tb_pin_hint)
            inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_PASSWORD
            if (!adb) setText(prefs.agentClientPin)
        }
        if (!adb) fields.addView(code)
        val prompt = AlertDialog.Builder(host).setTitle(R.string.live_title)
            .setMessage(if (adb) R.string.live_tip else R.string.tb_pin_msg).setView(fields)
            .setPositiveButton(R.string.dialog_ok, null).setNegativeButton(R.string.dialog_cancel, null).show()
        prompt.getButton(AlertDialog.BUTTON_POSITIVE).setOnClickListener {
            val token = code.text.toString().trim()
            if (!adb && token.isEmpty()) code.error = code.hint
            else {
                state.original = quality.isChecked
                if (!adb) prefs.agentClientPin = token
                select(if (adb) null else AgentClient(ip, pin = token), adb)
                prompt.dismiss()
            }
        }
    }

    private fun select(client: AgentClient?, adb: Boolean) {
        disconnect()
        source = client
        pause.isEnabled = true
        shot.isEnabled = true
        direct = adb
        image.setImageDrawable(null)
        for (v in listOf(image, note, buttons)) v.visibility = if (client == null && !adb) GONE else VISIBLE
        play(client != null || adb)
    }

    private fun disconnect() { adb?.close(); adb = null }

    private fun play(start: Boolean) {
        playing = start
        revision++
        removeCallbacks(tick)
        pause.setText(if (start) R.string.live_pause else R.string.live_resume)
        if (!start) disconnect()
        note.setText(if (direct) R.string.live_adb else R.string.live_agent)
        if (active && start) fetch(false)
    }

    private fun fetch(full: Boolean) {
        val client = source
        if (client == null && !direct) return
        if (direct && adb == null) {
            note.setText(R.string.live_wait)
            adb = DirectAdb(ip)
        }
        val connection = adb
        val original = full || state.original
        removeCallbacks(tick)
        val id = ++revision
        if (full) { shot.isEnabled = false; pause.isEnabled = false }
        worker.execute {
            if (id != revision) return@execute
            var error = R.string.live_error
            val bytes = try {
                if (connection != null) connection.screenshot() else {
                    val r = checkNotNull(client).get(if (original) "/screenshot" else "/screenshot?preview=1", 8000)
                    if (r.code == 403) error = R.string.live_auth
                    if (r.ok) r.body else null
                }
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
                while (!original && options.outWidth / options.inSampleSize > 800) options.inSampleSize *= 2
                BitmapFactory.decodeByteArray(it, 0, it.size, options)
            }
            host.runOnUiThread {
                if (id != revision) return@runOnUiThread
                pause.isEnabled = true
                shot.isEnabled = true
                if (bitmap == null) {
                    play(false)
                    note.setText(error)
                    dialog?.dismiss()
                } else {
                    note.setText(if (direct) R.string.live_adb else R.string.live_agent)
                    image.setImageBitmap(bitmap)
                    expanded?.setImageBitmap(bitmap)
                    if (full) {
                        png = bytes
                        shot.isEnabled = false
                        save.launch("JMGO-${System.currentTimeMillis()}.png")
                    }
                    if (playing) postDelayed(tick, 200L) else disconnect()
                }
            }
        }
    }

    private fun expand() {
        val screen = Dialog(host, android.R.style.Theme_Black_NoTitleBar_Fullscreen)
        val large = ImageView(host).apply {
            setImageDrawable(image.drawable)
            setOnClickListener { screen.dismiss() }
        }
        expanded = large
        dialog = screen
        screen.setContentView(large)
        screen.setOnDismissListener { expanded = null; dialog = null }
        screen.show()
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
        shot.isEnabled = png == null
    }
    override fun onDestroy(owner: LifecycleOwner) {
        dialog?.dismiss()
        worker.shutdown()
    }
}

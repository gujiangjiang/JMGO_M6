package com.gujiangjiang.jmgocontrol.remote.toolbox

import android.os.Bundle
import android.widget.*
import androidx.core.widget.doAfterTextChanged
import com.gujiangjiang.jmgocontrol.R
import com.gujiangjiang.jmgocontrol.core.AppPrefs
import com.gujiangjiang.jmgocontrol.core.BaseActivity
import com.gujiangjiang.jmgocontrol.remote.session.RemoteSession

abstract class ToolPage : BaseActivity() {
    protected val session by lazy {
        RemoteSession.fromExtras(intent.getStringExtra("ip"), intent.getStringExtra("name"), AppPrefs(this))
    }
    protected val page by lazy { LinearLayout(this).apply { orientation = LinearLayout.VERTICAL } }
    protected val status by lazy { TextView(this).apply { setTextColor(getColor(R.color.teal)) } }
    protected var filter = ""
    protected abstract val heading: Int
    protected abstract fun render()

    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        val pad = (resources.displayMetrics.density * 14).toInt()
        page.setPadding(pad, pad, pad, pad)

        // 标题 + 设备（对齐 AppSettings 页风格）
        page.addView(TextView(this).apply {
            setText(heading); textSize = 22f; setTextColor(getColor(R.color.text_primary))
            typeface = android.graphics.Typeface.DEFAULT_BOLD
            setPadding(0, 0, 0, (3 * resources.displayMetrics.density).toInt())
        })
        page.addView(TextView(this).apply {
            text = session.displayName; setTextColor(getColor(R.color.text_secondary)); textSize = 12f
            setPadding(0, 0, 0, (12 * resources.displayMetrics.density).toInt())
        })

        // 筛选输入框：圆角卡片样式
        page.addView(EditText(this).apply {
            setHint(R.string.adb_filter); setSingleLine()
            setPadding((14 * resources.displayMetrics.density).toInt(), 0,
                (14 * resources.displayMetrics.density).toInt(), 0)
            setTextColor(getColor(R.color.text_primary))
            setHintTextColor(getColor(R.color.text_tertiary))
            background = getDrawable(R.drawable.bg_entry)
            doAfterTextChanged { filter = it.toString().trim(); render() }
        }, LinearLayout.LayoutParams(-1, LinearLayout.LayoutParams.WRAP_CONTENT).apply {
            bottomMargin = (10 * resources.displayMetrics.density).toInt()
        })
        page.addView(status)
        setContentView(page)
    }

    protected fun LinearLayout.choice(labels: List<String>, label: Int) = Spinner(this@ToolPage).also {
        it.contentDescription = getString(label)
        it.adapter = ArrayAdapter(this@ToolPage, android.R.layout.simple_spinner_dropdown_item, labels)
        addView(it, LinearLayout.LayoutParams(0, -1, 1f))
    }

    /** 胶囊按钮：统一工具箱页按钮外观（bg_chip 圆角 + 主色文字）。 */
    protected fun pill(label: Int, click: () -> Unit) = Button(this@ToolPage).apply {
        setText(label)
        isAllCaps = false
        setTextColor(getColor(R.color.on_accent))
        background = getDrawable(R.drawable.bg_chip)
        setPadding((14 * resources.displayMetrics.density).toInt(), 0,
            (14 * resources.displayMetrics.density).toInt(), 0)
        minHeight = 0
        setOnClickListener { click() }
    }
}

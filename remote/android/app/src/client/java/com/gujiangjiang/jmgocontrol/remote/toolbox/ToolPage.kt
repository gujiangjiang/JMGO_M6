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
        page.addView(TextView(this).apply {
            setText(heading); textSize = 21f; setTextColor(getColor(R.color.text_primary))
        })
        page.addView(TextView(this).apply {
            text = session.displayName; setTextColor(getColor(R.color.text_secondary))
        })
        page.addView(EditText(this).apply {
            setHint(R.string.adb_filter); setSingleLine()
            doAfterTextChanged { filter = it.toString().trim(); render() }
        })
        page.addView(status)
        setContentView(page)
    }

    protected fun LinearLayout.choice(labels: List<String>, label: Int) = Spinner(this@ToolPage).also {
        it.contentDescription = getString(label)
        it.adapter = ArrayAdapter(this@ToolPage, android.R.layout.simple_spinner_dropdown_item, labels)
        addView(it, LinearLayout.LayoutParams(0, -1, 1f))
    }
}

package com.gujiangjiang.jmgocontrol.settings.system

import android.os.Bundle
import android.view.View
import android.view.ViewGroup
import android.widget.BaseAdapter
import com.google.android.material.dialog.MaterialAlertDialogBuilder
import com.gujiangjiang.jmgocontrol.R
import com.gujiangjiang.jmgocontrol.core.BaseActivity
import com.gujiangjiang.jmgocontrol.databinding.ActivityBrowserBinding
import com.gujiangjiang.jmgocontrol.databinding.ItemBrowserBinding
import java.util.concurrent.Executors

abstract class BrowserActivity : BaseActivity() {
    protected lateinit var b: ActivityBrowserBinding
    protected data class Entry(val icon: Int, val label: String, val detail: String, val badge: String, val click: () -> Unit)
    private var data = emptyList<Entry>()
    private val worker = Executors.newSingleThreadExecutor()
    private var generation = 0
    private val adapter = object : BaseAdapter() {
        override fun getCount() = data.size
        override fun getItem(position: Int) = data[position]
        override fun getItemId(position: Int) = position.toLong()
        override fun getView(position: Int, convertView: View?, parent: ViewGroup): View {
            val row = if (convertView == null) ItemBrowserBinding.inflate(layoutInflater, parent, false)
                else ItemBrowserBinding.bind(convertView)
            val item = getItem(position)
            row.icon.setImageResource(item.icon)
            row.label.text = item.label
            row.detail.text = item.detail
            row.badge.text = item.badge
            return row.root
        }
    }

    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        b = ActivityBrowserBinding.inflate(layoutInflater)
        setContentView(b.root)
        b.items.adapter = adapter
        b.items.setOnItemClickListener { _, _, pos, _ -> data.getOrNull(pos)?.click?.invoke() }
    }

    protected fun load(reset: Boolean = false, block: () -> List<Entry>) {
        val ticket = ++generation
        val pos = if (reset) 0 else maxOf(b.items.selectedItemPosition, b.items.firstVisiblePosition)
        b.items.isEnabled = false
        b.tools.isEnabled = false
        b.status.text = "…"
        worker.execute {
            val result = runCatching(block)
            runOnUiThread {
                if (ticket != generation || isDestroyed || isFinishing) return@runOnUiThread
                data = result.getOrDefault(emptyList())
                adapter.notifyDataSetChanged()
                b.items.isEnabled = true
                b.tools.isEnabled = true
                b.status.text = if (result.isFailure) getString(R.string.m6_failed) else getString(R.string.manage_count, data.size)
                if (data.isNotEmpty()) b.items.setSelection(pos.coerceIn(data.indices))
            }
        }
    }

    protected fun menu(title: String, actions: Map<Int, () -> Unit>) {
        MaterialAlertDialogBuilder(this).setTitle(title)
            .setItems(actions.keys.map { getString(it) }.toTypedArray()) { _, i -> actions.values.elementAt(i)() }
            .setNegativeButton(R.string.dialog_cancel, null).show()
    }

    protected fun confirm(title: Int, text: String, action: () -> Unit) {
        MaterialAlertDialogBuilder(this).setTitle(title).setMessage(text)
            .setNegativeButton(R.string.dialog_cancel, null)
            .setPositiveButton(R.string.dialog_ok) { _, _ -> action() }.show()
    }

    override fun onDestroy() {
        worker.shutdown()
        super.onDestroy()
    }
}

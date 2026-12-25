package com.gujiangjiang.jmgocontrol.home

import android.view.LayoutInflater
import android.view.View
import android.view.ViewGroup
import androidx.recyclerview.widget.RecyclerView
import com.gujiangjiang.jmgocontrol.databinding.ItemEntryBinding

data class Entry(
    val id: String,
    val iconRes: Int,
    val title: String,
    val subtitle: String?
)

class EntryAdapter(
    private val items: List<Entry>,
    private val onClick: (Entry) -> Unit
) : RecyclerView.Adapter<EntryAdapter.VH>() {

    private val palette = intArrayOf(0xff087c7d.toInt(), 0xff475bb4.toInt(), 0xffa64c30.toInt(), 0xff2568a0.toInt())

    class VH(val b: ItemEntryBinding) : RecyclerView.ViewHolder(b.root)

    override fun onCreateViewHolder(parent: ViewGroup, viewType: Int): VH {
        val b = ItemEntryBinding.inflate(LayoutInflater.from(parent.context), parent, false)
        return VH(b)
    }

    override fun getItemCount(): Int = items.size

    override fun onBindViewHolder(holder: VH, position: Int) {
        val e = items[position]
        val icon = holder.b.icon
        icon.setImageResource(e.iconRes)
        icon.setColorFilter(android.graphics.Color.WHITE)
        icon.background = android.graphics.drawable.GradientDrawable().apply {
            cornerRadius = 13 * icon.resources.displayMetrics.density
            setColor(palette[position % palette.size])
        }
        holder.b.title.text = e.title
        if (e.subtitle.isNullOrEmpty()) {
            holder.b.subtitle.visibility = View.GONE
        } else {
            holder.b.subtitle.visibility = View.VISIBLE
            holder.b.subtitle.text = e.subtitle
        }
        holder.b.root.setOnClickListener { onClick(e) }
        holder.b.root.setOnFocusChangeListener { view, focused ->
            val scale = if (focused) 1.035f else 1f
            view.animate().scaleX(scale).scaleY(scale).setDuration(120).start()
        }
    }

    override fun onViewRecycled(holder: VH) {
        holder.itemView.apply {
            animate().cancel()
            scaleX = 1f
            scaleY = 1f
        }
        super.onViewRecycled(holder)
    }
}

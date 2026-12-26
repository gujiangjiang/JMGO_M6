package com.gujiangjiang.jmgocontrol.remote

import android.view.Gravity
import android.view.View
import android.widget.ImageButton
import android.widget.LinearLayout
import com.gujiangjiang.jmgocontrol.R

internal fun LinearLayout.refreshHeader(title: View, action: () -> Unit): ImageButton {
    val header = LinearLayout(context).apply { gravity = Gravity.CENTER_VERTICAL }
    val size = (56 * resources.displayMetrics.density).toInt()
    val button = ImageButton(context).apply {
        setImageResource(R.drawable.pad_refresh)
        setBackgroundResource(R.drawable.bg_key)
        contentDescription = context.getString(R.string.fs_refresh)
        setOnClickListener { action() }
    }
    removeView(title)
    header.addView(title, LinearLayout.LayoutParams(0, -2, 1f))
    header.addView(button, LinearLayout.LayoutParams(size, size).apply {
        if (this@refreshHeader.paddingEnd == 0) marginEnd = size / 4
    })
    addView(header, 0)
    return button
}

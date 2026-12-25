package com.gujiangjiang.jmgocontrol.settings

import android.widget.LinearLayout
import android.widget.TextView
import com.gujiangjiang.jmgocontrol.R

internal fun LinearLayout.section(label: Int) {
    val gap = (8 * resources.displayMetrics.density).toInt()
    addView(TextView(context).apply {
        setText(label)
        setTextColor(context.getColor(R.color.accent))
        textSize = 15f
        typeface = android.graphics.Typeface.DEFAULT_BOLD
        setPadding(gap, if (childCount == 0) 0 else gap * 2, gap, 0)
        if (android.os.Build.VERSION.SDK_INT >= 28) isAccessibilityHeading = true
    })
}

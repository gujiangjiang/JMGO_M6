package com.gujiangjiang.jmgocontrol.ui

import android.content.Context
import android.graphics.Typeface
import android.view.View
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.TextView
import com.gujiangjiang.jmgocontrol.R

/**
 * 在 ScrollView 的 LinearLayout 容器内构建设置行（标题 + 副标题 + 右侧值 + 点击）。
 * 样式与 AppSettingsActivity 的行保持一致（style/SettingRow 系列）。
 */
class RowBuilder(
    private val context: Context,
    private val container: LinearLayout
) {

    fun addRow(
        iconRes: Int,
        title: String,
        subtitle: String?,
        value: String? = null,
        onClick: (() -> Unit)? = null,
        enabled: Boolean = true
    ) {
        val pad = (14 * context.resources.displayMetrics.density).toInt()
        val row = LinearLayout(context).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = android.view.Gravity.CENTER_VERTICAL
            minimumHeight = (64 * context.resources.displayMetrics.density).toInt()
            setPadding(pad, (10 * context.resources.displayMetrics.density).toInt(), pad, (10 * context.resources.displayMetrics.density).toInt())
            isClickable = onClick != null && enabled
            isFocusable = onClick != null && enabled
            isEnabled = enabled
            setBackgroundResource(R.drawable.bg_entry)
            if (onClick != null && enabled) {
                val tv = android.util.TypedValue()
                context.theme.resolveAttribute(
                    android.R.attr.selectableItemBackground, tv, true
                )
                foreground = context.getDrawable(tv.resourceId)
                setOnClickListener { onClick() }
            }
            if (!enabled && onClick != null) alpha = 0.55f
        }
        val texts = LinearLayout(context).apply {
            orientation = LinearLayout.VERTICAL
            layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f).apply {
                marginStart = pad
            }
        }
        row.addView(texts)

        val icon = ImageView(context).apply {
            setImageResource(iconRes)
            layoutParams = LinearLayout.LayoutParams(
                (30 * context.resources.displayMetrics.density).toInt(),
                (30 * context.resources.displayMetrics.density).toInt()
            )
            importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO
        }
        row.addView(icon, 0)

        texts.addView(TextView(context).apply {
            text = title
            setTextColor(context.getColor(R.color.text_primary))
            textSize = 16f
            typeface = Typeface.DEFAULT_BOLD
        })
        if (!subtitle.isNullOrEmpty()) {
            texts.addView(TextView(context).apply {
                text = subtitle
                setTextColor(context.getColor(R.color.text_secondary))
                textSize = 14f
                setPadding(0, (3 * context.resources.displayMetrics.density).toInt(), 0, 0)
            })
        }

        if (!value.isNullOrEmpty()) {
            texts.addView(TextView(context).apply {
                text = value
                setTextColor(context.getColor(R.color.accent))
                textSize = 15f
            })
        }
        if (enabled && onClick != null && value.isNullOrEmpty()) {
            row.addView(ImageView(context).apply {
                setImageResource(R.drawable.ic_chevron)
                importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO
            }, pad * 3 / 2, pad * 3 / 2)
        }
        container.addView(row, LinearLayout.LayoutParams(-1, -2).apply {
            if (container.childCount > 0) topMargin = (8 * context.resources.displayMetrics.density).toInt()
        })
    }
}

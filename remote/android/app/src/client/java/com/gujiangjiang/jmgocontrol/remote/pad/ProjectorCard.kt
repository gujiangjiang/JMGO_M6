package com.gujiangjiang.jmgocontrol.remote.pad

import android.content.Context
import android.graphics.*
import android.view.Gravity
import android.view.View
import android.widget.*
import com.gujiangjiang.jmgocontrol.R

internal class ProjectorCard(context: Context, model: TextView, status: TextView, start: () -> Unit) : LinearLayout(context) {
    init {
        setBackgroundResource(R.drawable.bg_entry)
        addView(ProjectorArt(context), LayoutParams(0, -1, 2f))
        val side = LinearLayout(context).apply { orientation = VERTICAL }
        val info = LinearLayout(context).apply { orientation = VERTICAL; gravity = Gravity.CENTER }
        model.apply { textSize = 17f; setTypeface(typeface, Typeface.BOLD); setTextColor(context.getColor(R.color.text_primary)) }
        status.apply { textSize = 12f; setTextColor(context.getColor(R.color.text_secondary)) }
        for (label in listOf(model, status)) {
            label.gravity = Gravity.CENTER
            label.maxLines = 2
            label.ellipsize = android.text.TextUtils.TruncateAt.END
            info.addView(label)
        }
        side.addView(info, LayoutParams(-1, 0, 2f))
        val density = resources.displayMetrics.density
        val button = com.google.android.material.button.MaterialButton(context).apply {
            cornerRadius = (24 * density).toInt()
            insetTop = 0; insetBottom = 0
            setIconResource(R.drawable.pad_live)
            iconSize = (18 * density).toInt()
            iconPadding = (4 * density).toInt()
            iconGravity = com.google.android.material.button.MaterialButton.ICON_GRAVITY_TEXT_START
            iconTint = android.content.res.ColorStateList.valueOf(context.getColor(R.color.teal))
            setTextColor(context.getColor(R.color.teal))
            backgroundTintList = android.content.res.ColorStateList.valueOf(context.getColor(R.color.teal_container))
            maxLines = 1
            androidx.core.widget.TextViewCompat.setAutoSizeTextTypeUniformWithConfiguration(this, 10, 14, 1, android.util.TypedValue.COMPLEX_UNIT_SP)
            setText(R.string.live_title)
            textSize = 14f
            isAllCaps = false
            setPadding(0, 0, 0, 0)
            setOnClickListener { start() }
        }
        val inset = (6 * resources.displayMetrics.density).toInt()
        side.addView(button, LayoutParams(-1, (48 * density).toInt()).apply { setMargins(0, 0, inset * 2, inset * 2) })
        addView(side, LayoutParams(0, -1, 1.3f))
    }
}

private class ProjectorArt(context: Context) : View(context) {
    private val paint = Paint(Paint.ANTI_ALIAS_FLAG)

    override fun onDraw(canvas: Canvas) = with(canvas) {
        val factor = minOf(width / 240f, height / 180f)
        translate((width - factor * 240) / 2, (height - factor * 180) / 2)
        scale(factor, factor)
        val clamp = Shader.TileMode.CLAMP
        fun fill(color: Int, shader: Shader? = null): Paint = paint.apply {
            this.color = color; this.shader = shader; style = Paint.Style.FILL
        }
        drawOval(60f, 131f, 226f, 155f, fill(0x66000000))
        val shell = Path().apply {
            moveTo(62f, 64f); lineTo(62f, 116f)
            cubicTo(62f, 153f, 218f, 153f, 218f, 116f); lineTo(218f, 64f); close()
        }
        drawPath(shell, fill(Color.WHITE, LinearGradient(62f, 0f, 218f, 0f,
            intArrayOf(Color.GRAY, Color.BLACK, Color.DKGRAY, Color.BLACK), null, clamp)))
        drawOval(62f, 36f, 218f, 92f, fill(Color.WHITE, LinearGradient(72f, 36f, 199f, 92f, Color.WHITE, Color.DKGRAY, clamp)))
        fill(0x99ffffff.toInt()).apply { style = Paint.Style.STROKE; strokeWidth = 1f }
        drawOval(62f, 36f, 218f, 92f, paint)
        drawOval(128f, 59f, 152f, 68f, paint)
        for (i in 0..11) for (j in 0..4) drawCircle(144f + i*5, 101f + j*6 - i*i/13f, 1.3f, fill(Color.BLACK))
        drawCircle(105f, 110f, 21f, paint)
        val cyan = Color.rgb(64, 209, 255)
        drawCircle(105f, 110f, 17f, fill(Color.WHITE, RadialGradient(105f, 110f, 17f,
            intArrayOf(Color.WHITE, cyan, Color.BLUE, Color.BLACK), null, clamp)))
        val beam = Path().apply {
            moveTo(105f, 101f); lineTo(0f, 41f); lineTo(0f, 174f); lineTo(105f, 119f); close()
        }
        drawPath(beam, fill(Color.WHITE, LinearGradient(105f, 110f, 0f, 110f,
            intArrayOf(Color.WHITE, 0x7340d1ff, 0x0040d1ff), null, clamp)))
        drawCircle(105f, 110f, 52f, fill(Color.WHITE, RadialGradient(105f, 110f, 52f,
            intArrayOf(Color.WHITE, 0x6640d1ff, 0x0040d1ff), null, clamp)))
    }
}

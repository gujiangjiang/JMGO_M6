package com.gujiangjiang.jmgocontrol.remote.toolbox

import com.google.android.material.dialog.MaterialAlertDialogBuilder
import androidx.appcompat.app.AppCompatActivity
import com.gujiangjiang.jmgocontrol.R

internal fun AppCompatActivity.showPinPad(onDismiss: () -> Unit = {}, onPin: (String) -> Unit) {
    val dp = resources.displayMetrics.density
    val layout = android.widget.LinearLayout(this).apply {
        orientation = android.widget.LinearLayout.VERTICAL
        gravity = android.view.Gravity.CENTER
    }
    val dots = android.widget.TextView(this).apply {
        textSize = 24f
        gravity = android.view.Gravity.CENTER
        setTextColor(getColor(R.color.text_primary))
    }
    layout.addView(dots, -1, (60 * dp).toInt())
    var pin = ""
    fun render() {
        dots.text = (0 until 6).joinToString("  ") { if (it < pin.length) "●" else "○" }
        dots.contentDescription = getString(R.string.pin_count, pin.length)
    }
    render()
    val dialog = MaterialAlertDialogBuilder(this).setTitle(R.string.tb_pin_title).setMessage(R.string.tb_pin_msg)
        .setView(android.widget.ScrollView(this).apply { isFillViewport = true; addView(layout, -1, -2) })
        .setOnDismissListener { onDismiss() }.create()
    for (group in listOf(1,2,3,4,5,6,7,8,9,-1,0,-2).chunked(3)) {
        val row = android.widget.LinearLayout(this).apply { gravity = android.view.Gravity.CENTER }
        layout.addView(row, -1, -2)
        for (key in group) {
            val button = com.google.android.material.button.MaterialButton(this).apply {
                cornerRadius = (36 * dp).toInt()
                insetTop = 0; insetBottom = 0
                setPadding(0, 0, 0, 0)
                gravity = android.view.Gravity.CENTER
                minWidth = 0; minHeight = (48 * dp).toInt()
                setTextColor(getColor(if (key < 0) R.color.accent else R.color.text_primary))
                backgroundTintList = android.content.res.ColorStateList.valueOf(
                    getColor(if (key < 0) R.color.accent_container else R.color.surface)
                )
                includeFontPadding = false
                isAllCaps = false
                textSize = if (key < 0) 13f else 25f
                text = when (key) {
                    -1 -> getString(R.string.dialog_cancel)
                    -2 -> getString(R.string.pin_back)
                    else -> key.toString()
                }
                setOnClickListener {
                    when (key) {
                        -1 -> dialog.dismiss()
                        -2 -> pin = pin.dropLast(1)
                        else -> pin += key.toString()
                    }
                    render()
                    if (pin.length == 6) {
                        dialog.dismiss()
                        onPin(pin)
                    }
                }
            }
            val size = minOf(68, (resources.displayMetrics.widthPixels / dp / 4.5).toInt())
            row.addView(button, android.widget.LinearLayout.LayoutParams((size * dp).toInt(), (size * dp).toInt()).apply {
                val margin = (5 * dp).toInt()
                setMargins(margin, margin, margin, margin)
            })
        }
    }
    layout.setPadding(0, 0, 0, (16 * dp).toInt())
    dialog.show()
    dialog.window?.setGravity(android.view.Gravity.CENTER)
}
